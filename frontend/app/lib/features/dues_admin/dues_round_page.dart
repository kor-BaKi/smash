import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_remote.dart';
import 'dues_admin_widgets.dart';
import 'dues_check_page.dart';
import 'dues_round_form_page.dart';

/// 회차 상세: 활동 기간과 납부 기간, 전체 예상 회비, 조별 현황, 요일별 금액, 수정과 삭제.
///
/// 전체 예상 회비를 가장 크게 보인다 (총무가 계좌 총액과 비교한다). 조를 누르면 그 조의 납부 확인 화면이 열린다.
class DuesRoundPage extends ConsumerStatefulWidget {
  const DuesRoundPage({
    super.key,
    required this.roundId,
    this.openDelete = false,
  });

  final int roundId;

  /// 갤러리가 삭제 확인 시트를 바로 보이려는 값 (앱에서는 쓰지 않는다)
  final bool openDelete;

  @override
  ConsumerState<DuesRoundPage> createState() => _DuesRoundPageState();
}

class _DuesRoundPageState extends ConsumerState<DuesRoundPage> {
  @override
  void initState() {
    super.initState();
    if (widget.openDelete) {
      ref.read(duesRoundDetailProvider(widget.roundId).future).then((r) {
        if (mounted) _delete(r.detail);
      });
    }
  }

  void _reload() => ref.invalidate(duesRoundDetailProvider(widget.roundId));

  Future<void> _refresh() async {
    try {
      final _ = await ref.refresh(
        duesRoundDetailProvider(widget.roundId).future,
      );
    } catch (_) {
      // 화면이 실패 상태를 보인다
    }
  }

  Future<void> _edit(DuesRound round, DateTime today) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DuesRoundFormPage(today: today, original: round),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _delete(DuesRoundDetail detail) async {
    final notifier = ref.read(duesAdminProvider.notifier);
    final result = await showDuesConfirmSheet(
      context,
      title: DuesAdminMessages.deleteTitle,
      confirmLabel: DuesAdminMessages.deleteConfirm,
      cancelLabel: DuesAdminMessages.deleteCancel,
      busyMessage: DuesAdminMessages.deleting,
      danger: true,
      closeOn: const {DuesErrorKind.started, DuesErrorKind.notFound},
      errorText: (k) => DuesAdminMessages.forError(k, DuesOp.delete),
      onConfirm: () => notifier.delete(widget.roundId),
      children: [
        SmashLabel(detail.round.name, style: SmashText.bodyStrong),
        const SizedBox(height: SmashSpacing.sm),
        SmashLabel(DuesAdminMessages.deleteEffect, style: SmashText.body),
        if (detail.checkedCount > 0) ...[
          const SizedBox(height: SmashSpacing.md),
          SmashInlineNotice(
            message: DuesAdminMessages.deletePayments(detail.checkedCount),
            tone: SmashNoticeTone.warning,
          ),
        ],
      ],
    );
    if (!mounted || result == null) return;
    if (result.ok) {
      showSmashSnackBar(
        context,
        DuesAdminMessages.deleted,
        tone: SmashSnackTone.success,
      );
      Navigator.of(context).pop();
      return;
    }
    showSmashSnackBar(
      context,
      DuesAdminMessages.forError(result.error!, DuesOp.delete),
      tone: SmashSnackTone.error,
    );
    _reload();
  }

  /// 납부 확인 화면에 다녀오면 조별 현황이 바뀌었을 수 있다
  Future<void> _check(DateTime today, [int? groupId]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DuesCheckPage(
          roundId: widget.roundId,
          today: today,
          groupId: groupId,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Widget _groupRow(DuesGroupStatus g, DateTime today) => SmashPressable(
    onPressed: () => _check(today, g.groupId),
    semanticLabel: DuesAdminMessages.groupSpoken(g),
    minSize: const Size(0, 56),
    builder: (context, states) => Padding(
      padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: SmashSpacing.sm,
              children: [
                Wrap(
                  spacing: SmashSpacing.sm,
                  children: [
                    SmashLabel(g.label, style: SmashText.bodyStrong),
                    SmashLabel(
                      DuesAdminMessages.groupCount(
                        g.checkedCount,
                        g.memberCount,
                      ),
                      style: SmashText.tabular(SmashText.body),
                    ),
                  ],
                ),
                SmashLabel(
                  DuesAdminMessages.groupAmount(g.checkedAmount, g.expected),
                  style: SmashText.tabular(SmashText.caption),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: SmashColors.textSecondary),
        ],
      ),
    ),
  );

  List<Widget> _sections(DuesRoundDetail detail, DateTime today) {
    final round = detail.round;
    final stage = round.stageAt(today);
    return [
      SmashPanel(
        child: DuesRoundFacts(
          name: round.name,
          start: round.start,
          end: round.end,
          payStart: round.payStart,
          due: round.due,
          today: today,
          stage: stage,
          payPhase: round.payPhaseAt(today),
        ),
      ),
      SmashPanel(
        variant: SmashPanelVariant.tinted,
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmashLabel(
                DuesAdminMessages.totalTitle,
                style: SmashText.bodyStrong,
              ),
              SmashLabel(
                DuesAdminMessages.won(detail.totalExpected),
                // 글자를 크게 키우면 좁은 화면에서 금액이 잘리므로 한 단계 작은 글자로 쓴다
                style: SmashText.tabular(
                  MediaQuery.textScalerOf(context).scale(1) > 1.2
                      ? SmashText.title
                      : SmashText.display,
                ),
              ),
              if (detail.memberCount > 0)
                SmashLabel(
                  DuesAdminMessages.checkedTotal(
                    detail.checkedCount,
                    detail.checkedAmount,
                  ),
                  style: SmashText.body,
                ),
              SmashLabel(
                detail.memberCount == 0
                    ? DuesAdminMessages.noTargets
                    : DuesAdminMessages.totalNote(detail.memberCount),
                style: SmashText.caption,
              ),
            ],
          ),
        ),
      ),
      if (detail.memberCount > 0)
        SmashButton(
          label: DuesAdminMessages.openCheck,
          onPressed: () => _check(today),
        ),
      if (detail.groups.isNotEmpty)
        SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmashLabel(
                DuesAdminMessages.groupsTitle,
                style: SmashText.heading,
              ),
              SmashLabel(
                DuesAdminMessages.groupsNote,
                style: SmashText.caption,
              ),
              const SizedBox(height: SmashSpacing.sm),
              for (final g in detail.groups) ...[
                const Divider(height: 1, color: SmashColors.line),
                _groupRow(g, today),
              ],
            ],
          ),
        ),
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashLabel(
              DuesAdminMessages.amountsTitle,
              style: SmashText.heading,
            ),
            SmashLabel(DuesAdminMessages.amountRule, style: SmashText.caption),
            const SizedBox(height: SmashSpacing.md),
            for (final a in round.amounts)
              Padding(
                padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                child: DuesAmountLine(
                  day: a.day,
                  count: a.sessionCount,
                  amount: a.amount,
                ),
              ),
          ],
        ),
      ),
      if (stage != DuesRoundStage.upcoming)
        const SmashInlineNotice(message: DuesAdminMessages.startedNoDelete),
      SmashButton(
        label: DuesAdminMessages.editLabel,
        variant: SmashButtonVariant.secondary,
        onPressed: () => _edit(round, today),
      ),
      if (stage == DuesRoundStage.upcoming)
        SmashButton(
          label: DuesAdminMessages.deleteLabel,
          variant: SmashButtonVariant.danger,
          onPressed: () => _delete(detail),
        ),
    ];
  }

  Widget _failed(Object error) {
    final gone = duesErrorKindOf(error) == DuesErrorKind.notFound;
    return SmashPanel(
      child: SmashStateMessage(
        icon: Icons.error_outline,
        title: gone
            ? DuesAdminMessages.detailGoneTitle
            : DuesAdminMessages.loadFailedTitle,
        message: gone
            ? DuesAdminMessages.detailGoneMessage
            : DuesAdminMessages.loadFailedMessage,
        actionLabel: gone
            ? DuesAdminMessages.backToList
            : DuesAdminMessages.retry,
        onAction: gone ? () => Navigator.of(context).maybePop() : _reload,
        liveRegion: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 목록의 상태를 함께 붙잡아 둔다 (이 화면에서 쓴 결과가 목록에 남는다)
    final listToday = ref.watch(duesAdminProvider.select((s) => s.today));
    final result = ref.watch(duesRoundDetailProvider(widget.roundId));
    // 지운 회차를 다른 임원이 먼저 지웠으면 옛 내용을 두지 않는다
    final Widget body = result.when(
      skipError: false,
      loading: () => const DuesSkeleton(label: DuesAdminMessages.detailLoading),
      error: (e, _) => _failed(e),
      data: (DuesDetailResult r) {
        final today = r.serverToday ?? listToday;
        if (today == null) return _failed(const FormatException());
        final sections = _sections(r.detail, today);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: SmashSpacing.md),
              sections[i],
            ],
          ],
        );
      },
    );
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: DuesAdminMessages.detailTitle,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [body],
          ),
        ),
      ),
    );
  }
}
