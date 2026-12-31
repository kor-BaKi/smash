import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/error/error_messages.dart';
import '../model/poll_model.dart';
import '../../push/push_state.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import 'poll_widgets.dart';

/// 갤러리와 테스트가 상세 안의 상태(투표를 보내는 중인 선택지)를 서버 없이 보이려고 미리 넣는 값
class PollDetailPreset {
  const PollDetailPreset({
    this.pendingOptionId,
    this.openCloseConfirm = false,
    this.revoting = false,
    this.choiceOptionId,
    this.changing = false,
    this.deleteFailedNotice = false,
    this.lostVoteNotice,
  });

  final int? pendingOptionId;

  /// 열자마자 "다시 투표"를 눌러 선택지를 다시 고르는 상태이다 ([choiceOptionId]가 처음 고른 것, 없으면 내 투표)
  final bool revoting;
  final int? choiceOptionId;

  /// 투표를 바꾸는 중(진행 표시)인 모습이다 ([revoting]과 [choiceOptionId]가 함께 필요하다)
  final bool changing;

  /// 내 투표를 지우지 못했다는 안내가 보이는 모습이다
  final bool deleteFailedNotice;

  /// 바꾸다 실패해 투표가 없는 상태가 되었다는 안내가 보이는 모습이다 (마감 때문이면 true를 넘겨 구분한다)
  final bool? lostVoteNotice;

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
/// - 기명 투표는 선택지 아래에 투표한 사람 이름이 보인다 (투표 전에도 보인다). 익명이면 이름이 없다
/// - 임원에게는 맨 아래에 따로 "투표 종료하기"가 있고, 확인 대화상자를 거친다 (진행 중인 투표에만). 부원에게는 보이지 않는다
/// - 불러오기 실패는 안내와 "다시 시도"다
/// - **다시 투표**: 투표했고 투표가 열려 있을 때만(서버 값 기준) 선택지 아래에 "다시 투표"가 있다. 누르면 선택지를 다시 고르는
///   상태가 되고(처음에는 내 현재 선택지가 골라진 상태, 내 투표는 체크로 구분) 다른 선택지를 골라야 "투표 바꾸기"가 켜진다.
///   "취소"로 그대로 닫는다. 바꾸기는 내 투표를 지운 뒤 새로 투표하는 두 호출이고, 둘 다 끝나기 전에는 화면의 내 투표가 바뀌지 않는다
///   (투표 안 한 상태가 깜박이지 않는다). 지우기가 실패하면 "내 투표는 그대로예요", 지운 뒤 새 투표가 실패하면 서버에서 다시 받아
///   투표하지 않은 상태로 보이고 다시 투표하라고 안내한다. 진행 중에는 모든 버튼이 잠긴다. 마감, 종료, 투표 전에는 버튼이 없다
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

  /// 선택지를 다시 고르는 중인가, 그때 새로 고른 선택지
  late bool _revoting = widget.preset?.revoting ?? false;
  late int? _choice = widget.preset?.choiceOptionId;

  /// 투표를 바꾸는 중(두 호출 진행 중)인가
  late bool _changing = widget.preset?.changing ?? false;

  /// 내 투표를 지우지 못했다는 안내 (다시 고르는 상태 안에 보인다)
  late bool _deleteFailed = widget.preset?.deleteFailedNotice ?? false;

  /// 바꾸지 못한 이유가 다른 요청과 겹친 것인가 (위의 안내와 아래 안내의 글이 달라진다)
  bool _concurrent = false;

  /// 바꾸다 투표가 없는 상태가 되었다는 안내: null이면 없음, true이면 마감 때문, false이면 실패 때문
  late bool? _lostVote = widget.preset?.lostVoteNotice;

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
    setState(() {
      _pendingOptionId = optionId;
      _lostVote = null;
    });
    await ref.read(pollProvider.notifier).vote(poll.id, optionId);
    if (!mounted) return;
    final after = ref.read(pollProvider);
    final failed = after.errorMessage != null;
    setState(() => _pendingOptionId = null);
    if (failed) {
      showSmashSnackBar(
        context,
        after.failureText('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'),
        tone: SmashSnackTone.error,
      );
    }
  }

  void _startRevote(PollInfo poll) {
    setState(() {
      _revoting = true;
      _choice = poll.myVotedOptionId;
      _deleteFailed = false;
    });
  }

  void _cancelRevote() {
    setState(() {
      _revoting = false;
      _choice = null;
      _deleteFailed = false;
    });
  }

  /// 투표 바꾸기: 같은 선택지면 아무 호출도 만들지 않고 닫는다. 아니면 지운 뒤 새로 투표한다 (결과별 처리는 아래)
  Future<void> _changeVote(PollInfo poll) async {
    final choice = _choice;
    if (_changing || choice == null) return;
    if (choice == poll.myVotedOptionId) {
      _cancelRevote();
      return;
    }
    setState(() {
      _changing = true;
      _deleteFailed = false;
    });
    final result = await ref
        .read(pollProvider.notifier)
        .changeVote(poll.id, choice);
    if (!mounted) return;
    switch (result) {
      case PollChangeResult.busy:
        setState(() => _changing = false);
      case PollChangeResult.success:
        setState(() {
          _changing = false;
          _revoting = false;
          _choice = null;
        });
        showSmashSnackBar(context, '투표를 바꿨어요.', tone: SmashSnackTone.success);
      case PollChangeResult.deleteFailed:
      case PollChangeResult.deleteConcurrent:
        // 아무것도 바뀌지 않았다: 내 투표는 그대로이고 다시 고르는 상태에 남는다
        setState(() {
          _changing = false;
          _deleteFailed = true;
          _concurrent = result == PollChangeResult.deleteConcurrent;
        });
      case PollChangeResult.closed:
        setState(() {
          _changing = false;
          _revoting = false;
          _choice = null;
        });
        showSmashSnackBar(
          context,
          '투표가 마감되어 바꿀 수 없어요. 내 투표는 그대로예요.',
          tone: SmashSnackTone.error,
        );
      case PollChangeResult.voteFailed:
      case PollChangeResult.voteConcurrent:
      case PollChangeResult.voteFailedClosed:
        // 서버에는 내 투표가 없다: 서버에서 받은 투표하지 않은 상태를 보이고 안내한다
        setState(() {
          _changing = false;
          _revoting = false;
          _choice = null;
          _lostVote = result == PollChangeResult.voteFailedClosed;
          _concurrent = result == PollChangeResult.voteConcurrent;
        });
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
    final after = ref.read(pollProvider);
    if (after.errorMessage != null) {
      showSmashSnackBar(
        context,
        after.failureText('투표를 종료하지 못했어요. 잠시 후 다시 시도해 주세요.'),
        tone: SmashSnackTone.error,
      );
    }
  }

  /// 서버가 "없는 투표"라고 답했다 (삭제됨, 잘못된 알림): 오류 화면 대신 안내를 남기고 닫는다
  void _closeBecauseMissing() {
    ref.read(pushNoticeProvider.notifier).state = PushNotice(
      PushMessages.pollNotFound,
      DateTime.now().microsecondsSinceEpoch,
    );
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(pollProvider.select((s) => s.detailNotFound), (
      previous,
      next,
    ) {
      if (next && mounted) _closeBecauseMissing();
    });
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

    return SmashScaffold(
      appBar: SmashAppBar(
        title: '투표',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: body,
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
    final busy = state.isSubmitting || _pendingOptionId != null || _changing;
    // 다시 고르는 상태는 내가 투표했고 투표가 열려 있을 때만 이어진다 (서버 값이 바뀌면 자동으로 풀린다)
    final canRevote = hasVoted && phase == PollPhase.open;
    final revoting = _revoting && canRevote;
    final changed =
        revoting && _choice != null && _choice != poll.myVotedOptionId;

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
        ] else if (_lostVote != null && !hasVoted) ...[
          SmashInlineNotice(
            tone: SmashNoticeTone.danger,
            message: _concurrent
                ? '다른 요청과 겹쳐서 투표를 바꾸지 못했어요. 지금은 투표하지 않은 상태예요. 잠시 후 다시 투표해 주세요.'
                : '투표를 바꾸지 못했어요. 지금은 투표하지 않은 상태예요. 다시 투표해 주세요.',
          ),
          const SizedBox(height: SmashSpacing.md),
        ],
        if (phase != PollPhase.open && _lostVote == true && !hasVoted) ...[
          const SmashInlineNotice(
            tone: SmashNoticeTone.danger,
            message: '투표가 마감되어 바꾸지 못했어요. 바꾸는 중에 마감되어 지금은 투표하지 않은 상태예요.',
          ),
          const SizedBox(height: SmashSpacing.md),
        ],
        if (phase == PollPhase.open && !hasVoted) ...[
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
        if (revoting) ...[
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
                child: SmashLabel(
                  '다른 선택지를 고르면 투표를 바꿀 수 있어요',
                  style: SmashText.caption,
                ),
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
        ],
        for (final (i, option) in poll.options.indexed) ...[
          if (i > 0) const SizedBox(height: SmashSpacing.sm),
          if (revoting)
            SmashPollOptionRow(
              label: option.content,
              isMine: option.id == poll.myVotedOptionId,
              isChosen: option.id == _choice,
              isLoading: _changing && option.id == _choice,
              result: SmashPollResult(
                votes: option.voteCount,
                totalVotes: poll.totalVotes,
              ),
              onSelect: busy ? null : () => setState(() => _choice = option.id),
            )
          else if (showResults)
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
        ],
        // 아래의 각 묶음은 자기 위의 간격을 스스로 둔다: 없는 묶음 때문에 간격이 겹치거나 사라지지 않게
        if (revoting) ...[
          if (_deleteFailed) ...[
            const SizedBox(height: SmashSpacing.sm),
            SmashInlineNotice(
              tone: SmashNoticeTone.danger,
              message: _concurrent
                  ? ErrorMessages.concurrent
                  : '투표를 바꾸지 못했어요. 내 투표는 그대로예요. 잠시 후 다시 시도해 주세요.',
            ),
          ],
          const SizedBox(height: SmashSpacing.sm + SmashSpacing.xs),
          SmashButton(
            label: '투표 바꾸기',
            isLoading: _changing,
            onPressed: changed && !busy ? () => _changeVote(poll) : null,
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '취소',
            variant: SmashButtonVariant.secondary,
            onPressed: busy ? null : _cancelRevote,
          ),
        ] else if (canRevote) ...[
          const SizedBox(height: SmashSpacing.sm + SmashSpacing.xs),
          SmashButton(
            label: '다시 투표',
            icon: Icons.how_to_vote_outlined,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: busy ? null : () => _startRevote(poll),
          ),
        ],
        // 기명 투표만: 이름은 선택지 줄이 아니라 이 단추가 여는 투표자 시트에서 본다
        if (!poll.isAnonymous) ...[
          const SizedBox(height: SmashSpacing.sm),
          PollVotersEntry(poll: poll),
        ],
        // 되돌릴 수 없는 일이라 다른 단추와 떨어뜨려 둔다. 투표를 바꾸는 동안에는 보이지 않는다
        if (isAdmin && phase == PollPhase.open && !revoting && !_changing) ...[
          const SizedBox(height: SmashSpacing.xl),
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
