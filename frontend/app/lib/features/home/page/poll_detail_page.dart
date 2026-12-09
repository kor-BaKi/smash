import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import 'poll_widgets.dart';

/// 갤러리와 테스트가 상세 안의 상태(투표를 보내는 중인 선택지)를 서버 없이 보이려고 미리 넣는 값
class PollDetailPreset {
  const PollDetailPreset({this.pendingOptionId, this.openCloseConfirm = false});

  final int? pendingOptionId;

  /// 열자마자 임원의 "투표 종료" 확인 대화상자를 연다
  final bool openCloseConfirm;
}

/// 투표 상세 (쌓이는 화면).
///
/// | 상태 | 보이는 것 |
/// |---|---|
/// | 진행 중, 투표 전 | "하나만 고를 수 있어요" 안내와 선택 줄. 누르면 바로 투표한다 (결과 숫자는 숨김) |
/// | 진행 중, 투표 후 | 선택지마다 비율과 득표 수, 내 선택은 체크와 굵은 글씨 (투표를 바꾸려면 홈의 투표 카드에서 "다시 투표"를 한다) |
/// | 마감 (마감 시각이 지남) | 결과만 보이고 선택은 못 한다. 주황 안내와 모래시계 아이콘 |
/// | 종료 (임원이 종료) | 결과만 보이고 선택은 못 한다. 중립 안내와 자물쇠 아이콘 |
///
/// - 마감과 종료는 서버가 응답 시점에 계산한 값(`isExpired`, `isClosed`)으로만 정한다
/// - 기명 투표는 선택지 아래에 투표한 사람 이름이 보인다 (예전 상세와 같은 공개 범위: 투표 전에도 보인다). 익명이면 이름이 없다
/// - 임원에게는 맨 아래에 따로 "투표 종료하기"가 있고, 확인 대화상자를 거친다 (진행 중인 투표에만). 부원에게는 보이지 않는다
/// - 불러오기 실패는 안내와 "다시 시도"다
class PollDetailPage extends ConsumerStatefulWidget {
  const PollDetailPage({super.key, required this.pollId, this.preset});

  final int pollId;
  final PollDetailPreset? preset;

  @override
  ConsumerState<PollDetailPage> createState() => _PollDetailPageState();
}

class _PollDetailPageState extends ConsumerState<PollDetailPage> {
  bool _requested = false;

  /// 처리 중인 선택지 (투표하는 중이면 진행 표시가 보인다)
  late int? _pendingOptionId = widget.preset?.pendingOptionId;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
    if (widget.preset?.openCloseConfirm ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _confirmClose();
      });
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _requested = true);
    await ref.read(pollProvider.notifier).loadDetail(widget.pollId);
  }

  Future<void> _vote(PollInfo poll, int optionId) async {
    setState(() => _pendingOptionId = optionId);
    await ref.read(pollProvider.notifier).vote(poll.id, optionId);
    if (!mounted) return;
    final failed = ref.read(pollProvider).errorMessage != null;
    setState(() => _pendingOptionId = null);
    if (failed) {
      showSmashSnackBar(
        context,
        '투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
    }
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pollProvider);
    final selected = state.selectedPoll;
    // 다른 투표를 보다 온 값이 남아 있을 수 있다: 이 화면의 투표일 때만 쓴다
    final poll = selected != null && selected.id == widget.pollId
        ? selected
        : null;
    final isAdmin =
        ref.watch(authProvider.select((s) => s.user?.isAdmin)) ?? false;
    final barInset = MediaQuery.paddingOf(context).bottom;

    Widget body;
    if (poll == null) {
      final loading = !_requested || state.isLoading;
      body = ListView(
        padding: const EdgeInsets.all(SmashSpacing.md),
        children: [
          if (loading)
            const _DetailSkeleton()
          else
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.error_outline,
                title: '투표를 불러오지 못했어요',
                message: '잠시 후 다시 시도해 주세요.',
                actionLabel: '다시 시도',
                onAction: _load,
                liveRegion: true,
              ),
            ),
        ],
      );
    } else {
      body = _content(poll, state, isAdmin, barInset);
    }

    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '투표',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: body,
      ),
    );
  }

  Widget _content(
    PollInfo poll,
    PollState state,
    bool isAdmin,
    double barInset,
  ) {
    final phase = pollPhaseOf(poll);
    final hasVoted = poll.myVotedOptionId != null;
    final showResults = hasVoted || phase != PollPhase.open;
    final busy = state.isSubmitting || _pendingOptionId != null;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        SmashSpacing.md,
        SmashSpacing.md,
        SmashSpacing.md,
        SmashSpacing.lg + barInset,
      ),
      children: [
        PollBadges(poll: poll),
        const SizedBox(height: SmashSpacing.sm),
        Semantics(
          header: true,
          child: SmashLabel(poll.title, style: SmashText.title),
        ),
        if (poll.description != null && poll.description!.isNotEmpty) ...[
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(poll.description!, style: SmashText.body),
        ],
        const SizedBox(height: SmashSpacing.sm),
        SmashLabel(pollDeadlineText(poll), style: SmashText.caption),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel('총 ${poll.totalVotes}명 참여', style: SmashText.caption),
        const SizedBox(height: SmashSpacing.md),
        if (phase != PollPhase.open) ...[
          SmashInlineNotice(
            tone: phase == PollPhase.deadlinePassed
                ? SmashNoticeTone.warning
                : SmashNoticeTone.info,
            message: pollPhaseNotice(phase),
          ),
          const SizedBox(height: SmashSpacing.md),
        ] else if (!hasVoted) ...[
          Row(
            children: [
              const ExcludeSemantics(
                child: Icon(
                  Icons.touch_app_outlined,
                  size: 18,
                  color: SmashColors.textSecondary,
                ),
              ),
              const SizedBox(width: SmashSpacing.xs),
              Expanded(
                child: SmashLabel('하나만 고를 수 있어요', style: SmashText.caption),
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
        ],
        for (final option in poll.options) ...[
          if (showResults)
            SmashPollOptionRow(
              label: option.content,
              isMine: option.id == poll.myVotedOptionId,
              result: SmashPollResult(
                votes: option.voteCount,
                totalVotes: poll.totalVotes,
              ),
            )
          else
            SmashPollOptionRow(
              label: option.content,
              isLoading: _pendingOptionId == option.id,
              onSelect: busy ? null : () => _vote(poll, option.id),
            ),
          const SizedBox(height: SmashSpacing.sm),
        ],
        // 기명 투표만: 이름은 선택지 줄이 아니라 이 단추가 여는 투표자 시트에서 본다
        PollVotersEntry(poll: poll),
        if (isAdmin && phase == PollPhase.open) ...[
          const SizedBox(height: SmashSpacing.md),
          const Padding(
            padding: EdgeInsets.only(bottom: SmashSpacing.xs),
            child: SmashLabel('임원 기능', style: SmashText.heading),
          ),
          PollCloseButton(onPressed: _confirmClose),
        ],
      ],
    );
  }
}

/// 투표를 불러오는 동안의 자리 표시
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '투표를 불러오고 있어요',
      child: const ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SmashSkeleton(width: 160, height: 24),
              ),
              SizedBox(height: SmashSpacing.sm),
              SmashSkeleton(height: 28),
              SizedBox(height: SmashSpacing.lg),
              SmashSkeleton(height: 48),
              SizedBox(height: SmashSpacing.sm),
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
