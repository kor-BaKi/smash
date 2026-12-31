import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../home/provider/auth_provider.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_round_form_page.dart';

/// 임원 홈의 "다음 회비 기간을 아직 안 정했어요" 카드. 누르면 회차 만들기가 열린다.
///
/// 부원이면 아무것도 그리지 않고 **서버도 부르지 않는다**. 받는 중이거나 받지 못했거나 알릴 것이 없을 때도 그리지 않는다
class HomeNextRoundCard extends ConsumerWidget {
  const HomeNextRoundCard({super.key});

  Future<void> _create(
    BuildContext context,
    WidgetRef ref,
    DuesNextRound next,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => DuesRoundFormPage(today: next.today)),
    );
    // 만들었으면 카드가 사라진다
    if (context.mounted) ref.invalidate(duesNextRoundProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(authProvider.select((s) => s.user?.isAdmin));
    if (admin != true) return const SizedBox.shrink();
    final next = ref.watch(duesNextRoundProvider).valueOrNull;
    if (next == null) return const SizedBox.shrink();
    final message = DuesAdminMessages.nextRoundMessage(next);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.md,
        0,
        SmashSpacing.md,
        SmashSpacing.md,
      ),
      child: SmashPressable(
        onPressed: () => _create(context, ref, next),
        semanticLabel: '${DuesAdminMessages.nextRoundTitle}, $message',
        borderRadius: SmashRadius.circular(SmashRadius.lg),
        builder: (context, states) => SmashPanel(
          variant: SmashPanelVariant.tinted,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmashLabel(
                      DuesAdminMessages.nextRoundTitle,
                      style: SmashText.bodyStrong,
                    ),
                    SmashLabel(message, style: SmashText.body),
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
}
