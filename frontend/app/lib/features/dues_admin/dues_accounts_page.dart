import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/format/bank_names.dart';
import '../home/provider/auth_provider.dart';
import 'dues_account_sheet.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_widgets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class DuesAccountsPreset {
  const DuesAccountsPreset({
    required this.openGroupId,
    this.review,
    this.error,
  });

  final int openGroupId;

  /// 저장 전 확인을 바로 보이는 입력값
  final DuesAccountInput? review;
  final DuesErrorKind? error;
}

/// 조 계좌: 조마다 부원이 송금할 계좌를 등록하고 고친다.
/// 요일과 시간대 순서이고 내 조가 맨 위다. 계좌를 지우는 기능은 서버에 없다
class DuesAccountsPage extends ConsumerStatefulWidget {
  const DuesAccountsPage({super.key, this.preset});

  final DuesAccountsPreset? preset;

  @override
  ConsumerState<DuesAccountsPage> createState() => _DuesAccountsPageState();
}

class _DuesAccountsPageState extends ConsumerState<DuesAccountsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final notifier = ref.read(duesAccountsProvider.notifier);
      // 첫 화면이 이미 받았으면 보이던 것을 두고 조용히 새로 받는다
      if (ref.read(duesAccountsProvider).phase == DuesPhase.ready) {
        await notifier.refresh();
      } else {
        await notifier.load();
      }
      final preset = widget.preset;
      if (!mounted || preset == null) return;
      final account = ref
          .read(duesAccountsProvider)
          .accounts
          .where((a) => a.groupId == preset.openGroupId)
          .firstOrNull;
      if (account != null) _edit(account);
    });
  }

  Future<void> _edit(DuesGroupAccount account) async {
    final notifier = ref.read(duesAccountsProvider.notifier);
    final saved = await showDuesAccountSheet(
      context,
      account: account,
      onSubmit: (input) => notifier.save(account.groupId, input),
      initialReview: widget.preset?.review,
      initialError: widget.preset?.error,
    );
    if (saved && mounted) {
      showSmashSnackBar(
        context,
        DuesAdminMessages.accountSaved,
        tone: SmashSnackTone.success,
      );
    }
  }

  Widget _row(DuesGroupAccount a, {required bool mine}) {
    final registered = a.registered;
    final noToss = registered && tossBankValue(a.bankName) == null;
    final label = [
      if (mine) DuesAdminMessages.myGroup,
      DuesAdminMessages.accountSheetTitle('${a.day.label} ${a.slot}'),
      if (registered) ...[
        '${DuesAdminMessages.bankLabel} ${a.bankName}',
        '${DuesAdminMessages.numberLabel} ${a.accountNumber}',
        '${DuesAdminMessages.holderLabel} ${a.accountHolder}',
        if (noToss) DuesAdminMessages.unknownBank,
      ] else
        DuesAdminMessages.notRegistered,
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPressable(
        onPressed: () => _edit(a),
        semanticLabel: label,
        borderRadius: SmashRadius.circular(SmashRadius.lg),
        builder: (context, states) => SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: SmashSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SmashLabel(a.groupLabel, style: SmashText.bodyStrong),
                        if (mine)
                          const SmashBadge(
                            label: DuesAdminMessages.myGroup,
                            tone: SmashBadgeTone.info,
                          ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: SmashColors.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: SmashSpacing.sm),
              if (registered)
                DuesAccountText(
                  bankName: a.bankName!,
                  accountNumber: a.accountNumber!,
                  accountHolder: a.accountHolder!,
                )
              else
                SmashLabel(
                  DuesAdminMessages.notRegistered,
                  style: SmashText.body.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
              if (noToss)
                SmashLabel(
                  DuesAdminMessages.unknownBank,
                  style: SmashText.caption,
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(DuesAccountsState state, int? myGroupId) {
    switch (state.phase) {
      case DuesPhase.loading:
        return const [DuesSkeleton(label: DuesAdminMessages.accountsLoading)];
      case DuesPhase.failed:
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: DuesAdminMessages.accountsFailedTitle,
              message: DuesAdminMessages.loadFailedMessage,
              actionLabel: DuesAdminMessages.retry,
              onAction: ref.read(duesAccountsProvider.notifier).load,
              liveRegion: true,
            ),
          ),
        ];
      case DuesPhase.ready:
        if (state.accounts.isEmpty) {
          return const [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.groups_outlined,
                title: DuesAdminMessages.accountsEmptyTitle,
                message: DuesAdminMessages.accountsEmptyMessage,
              ),
            ),
          ];
        }
        return [
          const SmashInlineNotice(message: DuesAdminMessages.accountsIntro),
          const SizedBox(height: SmashSpacing.md),
          for (final a in sortDuesAccounts(state.accounts, myGroupId))
            _row(a, mine: myGroupId != null && a.groupId == myGroupId),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(duesAccountsProvider);
    final myGroupId = ref.watch(authProvider.select((s) => s.user?.groupId));
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: DuesAdminMessages.accountsTitle,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: ref.read(duesAccountsProvider.notifier).refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: _body(state, myGroupId),
          ),
        ),
      ),
    );
  }
}
