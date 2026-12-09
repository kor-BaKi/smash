import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import 'poll_widgets.dart';

/// 투표 결과 시트를 연다 (홈 투표 카드의 "결과 보기"). 예전의 어두운 결과 대화상자를 대신한다.
///
/// - 결과(선택지마다 비율과 득표 수, 내 선택은 체크)는 투표 전에도 보인다 (예전 결과 대화상자와 같다)
/// - 기명 투표는 선택지 아래에 투표한 사람 이름이 보인다 (예전과 같은 공개 범위). 이름이 길거나 많아도 잘리지 않고 줄바꿈된다.
///   익명 투표는 이름이 없다
/// - 임원에게는 진행 중인 투표에 한해 맨 아래에 "투표 종료하기"가 따로 있고 확인 대화상자를 거친다.
///   종료하면 시트가 닫힌다 (예전과 같다). 부원에게는 보이지 않는다
/// - 불러오는 중은 자리 표시, 실패는 안내와 "다시 시도"다
Future<void> showPollResultSheet(BuildContext context, {required int pollId}) {
  return showSmashSheet<void>(
    context: context,
    title: '투표 결과',
    builder: (_) => _PollResultSheet(pollId: pollId),
  );
}

class _PollResultSheet extends ConsumerStatefulWidget {
  const _PollResultSheet({required this.pollId});

  final int pollId;

  @override
  ConsumerState<_PollResultSheet> createState() => _PollResultSheetState();
}

class _PollResultSheetState extends ConsumerState<_PollResultSheet> {
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _requested = true);
    await ref.read(pollProvider.notifier).loadDetail(widget.pollId);
  }

  Future<void> _confirmClose() async {
    final confirmed = await showSmashConfirm(
      context: context,
      title: '투표 종료',
      message: '투표를 종료할까요?\n종료한 뒤에는 되돌릴 수 없어요.',
      confirmLabel: '종료',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(pollProvider.notifier).close(widget.pollId);
    if (!mounted) return;
    if (ref.read(pollProvider).errorMessage != null) {
      showSmashSnackBar(
        context,
        '투표를 종료하지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pollProvider);
    final selected = state.selectedPoll;
    final poll = selected != null && selected.id == widget.pollId
        ? selected
        : null;
    final isAdmin =
        ref.watch(authProvider.select((s) => s.user?.isAdmin)) ?? false;

    if (poll == null) {
      final loading = !_requested || state.isLoading;
      if (loading) return const _ResultSkeleton();
      return SmashStateMessage(
        icon: Icons.error_outline,
        title: '결과를 불러오지 못했어요',
        message: '잠시 후 다시 시도해 주세요.',
        actionLabel: '다시 시도',
        onAction: _load,
        liveRegion: true,
      );
    }

    final phase = pollPhaseOf(poll);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PollBadges(poll: poll),
        const SizedBox(height: SmashSpacing.sm),
        Semantics(
          header: true,
          child: SmashLabel(poll.title, style: SmashText.heading),
        ),
        if (poll.description != null && poll.description!.isNotEmpty) ...[
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(poll.description!, style: SmashText.body),
        ],
        const SizedBox(height: SmashSpacing.sm),
        SmashLabel(pollDeadlineText(poll), style: SmashText.caption),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel('총 ${poll.totalVotes}명 참여', style: SmashText.caption),
        if (phase != PollPhase.open) ...[
          const SizedBox(height: SmashSpacing.md),
          SmashInlineNotice(
            tone: phase == PollPhase.deadlinePassed
                ? SmashNoticeTone.warning
                : SmashNoticeTone.info,
            message: pollPhaseNotice(phase),
          ),
        ],
        const SizedBox(height: SmashSpacing.md),
        for (final option in poll.options) ...[
          SmashPollOptionRow(
            label: option.content,
            isMine: option.id == poll.myVotedOptionId,
            result: SmashPollResult(
              votes: option.voteCount,
              totalVotes: poll.totalVotes,
            ),
          ),
          const SizedBox(height: SmashSpacing.sm),
        ],
        // 기명 투표만: 이름은 투표자 시트에서 본다 (결과 시트 위에 한 겹 더 열린다)
        PollVotersEntry(poll: poll),
        if (isAdmin && phase == PollPhase.open) ...[
          const SizedBox(height: SmashSpacing.md),
          PollCloseButton(onPressed: _confirmClose),
        ],
      ],
    );
  }
}

/// 결과를 불러오는 동안의 자리 표시
class _ResultSkeleton extends StatelessWidget {
  const _ResultSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '결과를 불러오고 있어요',
      child: const ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SmashSkeleton(width: 140, height: 24),
              ),
              SizedBox(height: SmashSpacing.sm),
              SmashSkeleton(height: 24),
              SizedBox(height: SmashSpacing.md),
              SmashSkeleton(height: 48),
              SizedBox(height: SmashSpacing.sm),
              SmashSkeleton(height: 48),
            ],
          ),
        ),
      ),
    );
  }
}
