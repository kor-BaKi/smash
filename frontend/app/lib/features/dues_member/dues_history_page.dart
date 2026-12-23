import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import 'dues_member_messages.dart';
import 'dues_member_models.dart';
import 'dues_member_provider.dart';

/// 내 정보의 "회비 내역": `GET /me/dues/history` (최신순, 서버가 최대 24개를 준다. 쪽 나누기는 없다).
/// 불러오는 중, 비어 있음, 실패(다시 시도), 당겨서 새로고침이 있다. 계좌번호는 이 화면에 나오지 않는다
class DuesHistoryPage extends ConsumerWidget {
  const DuesHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(myDuesHistoryProvider);
    Future<void> reload() async {
      ref.invalidate(myDuesHistoryProvider);
      try {
        await ref.read(myDuesHistoryProvider.future);
      } catch (_) {}
    }

    Widget message({
      required IconData icon,
      required String title,
      String? text,
      String? action,
    }) => SmashPanel(
      child: SmashStateMessage(
        icon: icon,
        title: title,
        message: text,
        actionLabel: action,
        onAction: action == null
            ? null
            : () => ref.invalidate(myDuesHistoryProvider),
        liveRegion: true,
      ),
    );

    final Widget body = history.when(
      loading: () => Semantics(
        container: true,
        label: DuesMemberMessages.historyLoading,
        child: const ExcludeSemantics(
          child: SmashSkeletonPulse(
            child: Column(
              children: [
                SmashSkeleton(height: 88),
                SizedBox(height: SmashSpacing.sm),
                SmashSkeleton(height: 88),
                SizedBox(height: SmashSpacing.sm),
                SmashSkeleton(height: 88),
              ],
            ),
          ),
        ),
      ),
      error: (error, _) => message(
        icon: ErrorMessages.isOffline(error)
            ? Icons.wifi_off_outlined
            : Icons.error_outline,
        title: DuesMemberMessages.historyFailedTitle,
        text: DuesMemberMessages.historyFailedMessage,
        action: DuesMemberMessages.retry,
      ),
      data: (items) => items.isEmpty
          ? message(
              icon: Icons.receipt_long_outlined,
              title: DuesMemberMessages.historyEmptyTitle,
              text: DuesMemberMessages.historyEmptyMessage,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                    child: _HistoryRow(item: item),
                  ),
              ],
            ),
    );

    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: DuesMemberMessages.historyTitle,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: reload,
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

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.item});

  final MyDuesHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final status = DuesMemberMessages.historyStatus(item.level);
    final period = DuesMemberMessages.historyPeriod(item);
    final amount = DuesMemberMessages.amountText(item.amount);
    return Semantics(
      container: true,
      label: '${item.name}, $period, $amount, $status',
      child: ExcludeSemantics(
        child: SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SmashLabel(item.name, style: SmashText.bodyStrong),
                  ),
                  const SizedBox(width: SmashSpacing.sm),
                  SmashBadge(
                    label: status,
                    tone: switch (item.level) {
                      MyDuesLevel.confirmed => SmashBadgeTone.info,
                      _ => SmashBadgeTone.neutral,
                    },
                  ),
                ],
              ),
              const SizedBox(height: SmashSpacing.xs),
              SmashLabel(
                period,
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
              const SizedBox(height: SmashSpacing.xs),
              SmashLabel(amount, style: SmashText.tabular(SmashText.body)),
            ],
          ),
        ),
      ),
    );
  }
}
