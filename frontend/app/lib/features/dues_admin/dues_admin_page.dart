import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../free_period_admin/free_period_models.dart';
import 'dues_accounts_page.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_widgets.dart';
import 'dues_round_form_page.dart';
import 'dues_round_page.dart';

/// 회비 관리 첫 화면: 회차를 진행 중, 예정, 지난 회차로 나눠 보고, 회차를 만들고, 조 계좌로 간다.
///
/// - 구역은 서버의 오늘로 나눈다 (앱 시계를 쓰지 않는다). 비는 구역은 숨긴다
/// - 계좌가 없는 조가 있으면 위에 알리고 조 계좌 화면으로 보낸다. 계좌를 받지 못했으면 알리지 않는다 (회차 목록은 그대로 보인다)
class DuesAdminPage extends ConsumerStatefulWidget {
  const DuesAdminPage({super.key});

  @override
  ConsumerState<DuesAdminPage> createState() => _DuesAdminPageState();
}

class _DuesAdminPageState extends ConsumerState<DuesAdminPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(duesAdminProvider.notifier).load();
      ref.read(duesAccountsProvider.notifier).load();
    });
  }

  Future<void> _refresh() => Future.wait([
    ref.read(duesAdminProvider.notifier).refresh(),
    ref.read(duesAccountsProvider.notifier).refresh(),
  ]);

  void _push(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Widget _period(String label, DateTime? start, DateTime end, DateTime today) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            label,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          if (start == null)
            SmashLabel(periodDateText(end, today), style: SmashText.body)
          else
            DuesPeriodText(start: start, end: end, today: today),
        ],
      );

  Widget _row(DuesRound round, DateTime today) {
    final phase = round.payPhaseAt(today);
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPressable(
        onPressed: () => _push(DuesRoundPage(roundId: round.id)),
        semanticLabel: [
          round.name,
          DuesAdminMessages.payPhase(phase),
          '${DuesAdminMessages.periodLabel} ${duesSpokenPeriod(round.start, round.end, today)}',
          duesSpokenPay(round, today),
        ].join(', '),
        borderRadius: SmashRadius.circular(SmashRadius.lg),
        builder: (context, states) => SmashPanel(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: SmashSpacing.sm,
                      runSpacing: SmashSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SmashLabel(round.name, style: SmashText.bodyStrong),
                        DuesPayBadge(phase),
                      ],
                    ),
                    _period(
                      DuesAdminMessages.periodLabel,
                      round.start,
                      round.end,
                      today,
                    ),
                    _period(
                      round.payStart == null
                          ? DuesAdminMessages.dueLabel
                          : DuesAdminMessages.payPeriodLabel,
                      round.payStart,
                      round.due,
                      today,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: SmashColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _section(String title, List<DuesRound> rounds, DateTime today) =>
      [
        if (rounds.isNotEmpty) ...[
          SmashSectionHeader(
            title: title,
            padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
          ),
          for (final r in rounds) _row(r, today),
        ],
      ];

  Widget _accountsRow() => SmashPressable(
    onPressed: () => _push(const DuesAccountsPage()),
    semanticLabel:
        '${DuesAdminMessages.accountsLabel}, ${DuesAdminMessages.accountsDescription}',
    borderRadius: SmashRadius.circular(SmashRadius.lg),
    builder: (context, states) => SmashPanel(
      child: Row(
        children: [
          const Icon(
            Icons.account_balance_outlined,
            color: SmashColors.textSecondary,
          ),
          const SizedBox(width: SmashSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashLabel(
                  DuesAdminMessages.accountsLabel,
                  style: SmashText.bodyStrong,
                ),
                SmashLabel(
                  DuesAdminMessages.accountsDescription,
                  style: SmashText.caption,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: SmashColors.textSecondary),
        ],
      ),
    ),
  );

  List<Widget> _rounds(DuesAdminState state) {
    switch (state.phase) {
      case DuesPhase.loading:
        return const [DuesSkeleton(label: DuesAdminMessages.loading)];
      case DuesPhase.failed:
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: DuesAdminMessages.loadFailedTitle,
              message: DuesAdminMessages.loadFailedMessage,
              actionLabel: DuesAdminMessages.retry,
              onAction: ref.read(duesAdminProvider.notifier).load,
              liveRegion: true,
            ),
          ),
        ];
      case DuesPhase.ready:
        if (state.rounds.isEmpty) {
          return const [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.wallet_outlined,
                title: DuesAdminMessages.emptyTitle,
                message: DuesAdminMessages.emptyMessage,
              ),
            ),
          ];
        }
        final today = state.today!;
        final s = DuesRoundSections.of(state.rounds, today);
        return [
          ..._section(DuesAdminMessages.sectionOngoing, s.ongoing, today),
          ..._section(DuesAdminMessages.sectionUpcoming, s.upcoming, today),
          ..._section(DuesAdminMessages.sectionPast, s.past, today),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(duesAdminProvider);
    final missing = ref.watch(duesAccountsProvider).missing ?? 0;
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: DuesAdminMessages.title,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        bottom: state.phase == DuesPhase.ready
            ? SmashBottomBar(
                child: SmashButton(
                  label: DuesAdminMessages.createLabel,
                  onPressed: () =>
                      _push(DuesRoundFormPage(today: state.today!)),
                ),
              )
            : null,
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [
              if (missing > 0) ...[
                SmashInlineNotice(
                  message: DuesAdminMessages.missingAccounts(missing),
                  tone: SmashNoticeTone.warning,
                  actionLabel: DuesAdminMessages.openAccounts,
                  onAction: () => _push(const DuesAccountsPage()),
                ),
                const SizedBox(height: SmashSpacing.md),
              ],
              ..._rounds(state),
              const SizedBox(height: SmashSpacing.md),
              _accountsRow(),
            ],
          ),
        ),
      ),
    );
  }
}
