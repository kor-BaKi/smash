import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';
import '../page/poll_list_page.dart';
import '../page/poll_result_dialog.dart';
import '../provider/poll_provider.dart';

/// 홈에 카드로 보이는 투표의 최대 개수. 더 있으면 "더 보기"가 투표 목록으로 간다.
const int homePollCardLimit = 2;

/// 진행 중인 투표를 최신순(만든 때가 늦은 것부터)으로 고른다. 마감 여부는 서버가 응답 시점에 계산한 값(`isExpired`)을 따른다
/// (앱 시계로 판단하지 않는다).
List<PollInfo> openPollsNewestFirst(List<PollInfo> polls) {
  final open = [
    for (final p in polls)
      if (!p.isExpired) p,
  ];
  open.sort((a, b) {
    final byCreated = b.createdAt.compareTo(a.createdAt);
    return byCreated != 0 ? byCreated : b.id.compareTo(a.id);
  });
  return open;
}

/// "12월 12일 14:00 마감". 마감 시각이 없거나 읽을 수 없으면 null
String? pollDeadlineLabel(String? closedAt) {
  final at = closedAt == null ? null : DateTime.tryParse(closedAt);
  if (at == null) return null;
  final hh = at.hour.toString().padLeft(2, '0');
  final mm = at.minute.toString().padLeft(2, '0');
  return '${at.month}월 ${at.day}일 $hh:$mm 마감';
}

/// 홈의 "진행 중인 투표" 구역: 진행 중인 투표가 없으면 아무것도 그리지 않는다.
///
/// 지금 앱은 투표 목록 전체(`GET /polls`, 최신순)를 받아서 마감되지 않은 것만 거른다. 새 호출을 만들지 않는다.
/// (열린 투표만 주는 API는 S3b-3에서 연결한다)
/// 투표하기와 다시 투표(응답 삭제)는 기존 동작 그대로 [pollProvider]가 한다.
class HomePollSection extends ConsumerStatefulWidget {
  const HomePollSection({super.key});

  @override
  ConsumerState<HomePollSection> createState() => _HomePollSectionState();
}

class _HomePollSectionState extends ConsumerState<HomePollSection> {
  /// 처리 중인 투표 (pollId)와, 투표하는 중이면 고른 선택지
  int? _busyPollId;
  int? _pendingOptionId;

  Future<void> _run(
    int pollId,
    int? optionId,
    Future<void> Function() job,
  ) async {
    setState(() {
      _busyPollId = pollId;
      _pendingOptionId = optionId;
    });
    await job();
    if (!mounted) return;
    final failed = ref.read(pollProvider).errorMessage != null;
    setState(() {
      _busyPollId = null;
      _pendingOptionId = null;
    });
    if (failed) {
      showSmashSnackBar(
        context,
        '투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = openPollsNewestFirst(ref.watch(pollProvider).polls);
    if (open.isEmpty) return const SizedBox.shrink();
    final shown = open.take(homePollCardLimit).toList();
    final more = open.length - shown.length;
    const side = EdgeInsets.fromLTRB(
      SmashSpacing.md,
      0,
      SmashSpacing.md,
      SmashSpacing.md,
    );
    final notifier = ref.read(pollProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SmashSectionHeader(title: '진행 중인 투표'),
        for (final poll in shown)
          Padding(
            padding: side,
            child: HomePollCard(
              key: ValueKey(poll.id),
              poll: poll,
              busy: _busyPollId == poll.id,
              pendingOptionId: _busyPollId == poll.id ? _pendingOptionId : null,
              onVote: (optionId) => _run(
                poll.id,
                optionId,
                () => notifier.vote(poll.id, optionId),
              ),
              onCancelVote: () =>
                  _run(poll.id, null, () => notifier.cancelVote(poll.id)),
              onShowResult: () => showDialog<void>(
                context: context,
                builder: (_) => PollResultDialog(pollId: poll.id),
              ),
            ),
          ),
        if (more > 0)
          Padding(
            padding: side,
            child: SmashButton(
              label: '더 보기',
              semanticLabel: '투표 더 보기, 진행 중인 투표가 $more개 더 있어요',
              variant: SmashButtonVariant.secondary,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PollListPage()),
              ),
            ),
          ),
      ],
    );
  }
}

/// 홈의 투표 카드 한 장. 투표는 청록(보조색)이고, 선택지는 단일 선택 줄([SmashPollOptionRow])이다.
///
/// - 투표 전: 선택지를 누르면 바로 투표한다. 투표한 뒤에는 선택지마다 결과(비율과 득표 수)가 보이고 내 선택은 체크로 구분된다
/// - "다시 투표"는 내 응답을 삭제한다 (바꾸려면 삭제한 뒤 다시 투표한다. 기존 동작 그대로)
/// - 익명인지 기명인지 배지로 알린다. 색만으로 구분하지 않도록 투표 배지에는 아이콘이 있다
///
/// 카드는 서버와 통신하지 않는다 (눌림은 콜백으로 나간다).
class HomePollCard extends StatelessWidget {
  const HomePollCard({
    super.key,
    required this.poll,
    required this.onVote,
    required this.onCancelVote,
    required this.onShowResult,
    this.busy = false,
    this.pendingOptionId,
  });

  final PollInfo poll;
  final ValueChanged<int> onVote;
  final VoidCallback onCancelVote;
  final VoidCallback onShowResult;

  /// 이 투표의 투표, 다시 투표가 진행 중이다 (누르는 것이 모두 잠긴다)
  final bool busy;

  /// 투표하는 중인 선택지 (진행 표시가 보인다)
  final int? pendingOptionId;

  @override
  Widget build(BuildContext context) {
    final votedId = poll.myVotedOptionId;
    final hasVoted = votedId != null;
    final deadline = pollDeadlineLabel(poll.closedAt);

    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            children: [
              const SmashBadge(label: '투표', tone: SmashBadgeTone.poll),
              SmashBadge(
                label: poll.isAnonymous ? '익명 투표' : '기명 투표',
                tone: SmashBadgeTone.neutral,
                showIcon: false,
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashLabel(poll.title, style: SmashText.heading),
          if (deadline != null)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.xs),
              child: SmashLabel(deadline, style: SmashText.caption),
            ),
          const SizedBox(height: SmashSpacing.md),
          for (final option in poll.options) ...[
            if (hasVoted)
              SmashPollOptionRow(
                label: option.content,
                isMine: option.id == votedId,
                result: SmashPollResult(
                  votes: option.voteCount,
                  totalVotes: poll.totalVotes,
                ),
              )
            else
              SmashPollOptionRow(
                label: option.content,
                isLoading: pendingOptionId == option.id,
                onSelect: busy ? null : () => onVote(option.id),
              ),
            const SizedBox(height: SmashSpacing.sm),
          ],
          Wrap(
            spacing: SmashSpacing.sm,
            children: [
              if (hasVoted)
                SmashButton(
                  label: '다시 투표',
                  variant: SmashButtonVariant.text,
                  size: SmashButtonSize.medium,
                  expanded: false,
                  isLoading: busy,
                  onPressed: busy ? null : onCancelVote,
                ),
              SmashButton(
                label: '결과 보기',
                variant: SmashButtonVariant.text,
                size: SmashButtonSize.medium,
                expanded: false,
                onPressed: onShowResult,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
