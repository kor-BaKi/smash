import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/error_messages.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../settlement/settlement_toss.dart';
import 'dues_member_card.dart';
import 'dues_member_messages.dart';
import 'dues_member_models.dart';
import 'dues_member_provider.dart';
import 'dues_member_sheets.dart';

/// 홈의 "회비" 구역. 받은 회차가 없거나 받지 못했으면 아무것도 그리지 않는다 (홈은 그대로다).
///
/// 불러오는 때: 홈이 열릴 때(이 구역이 처음 그려질 때, 5초 안에 또 받지 않는다), 당겨서 새로고침과 앱 복귀(홈이 [MyDuesNotifier.load]를 부른다),
/// 토스 열기, 계좌 복사, 송금했어요 직후. 카드가 목록에서 빠지면 "송금 확인이 끝났어요"를 한 번 알린다.
class HomeDuesSection extends ConsumerStatefulWidget {
  const HomeDuesSection({super.key});

  @override
  ConsumerState<HomeDuesSection> createState() => _HomeDuesSectionState();
}

class _HomeDuesSectionState extends ConsumerState<HomeDuesSection> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(myDuesProvider.notifier).load();
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  /// 토스 송금 화면을 연다. 열었을 때만 1차를 알린다 (열 수 없으면 알리지 않는다). 주소는 어디에도 남기지 않는다
  Future<void> _toss(MyDuesRound round) async {
    final account = round.account;
    final bank = account?.tossBank;
    if (account == null || bank == null) return;
    var opened = false;
    try {
      opened = await ref.read(tossLauncherProvider)(
        SettlementToss.uri(
          bank: bank,
          accountNumber: account.accountNumber,
          amount: round.amount,
          origin: 'qr',
        ),
      );
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    if (!opened) {
      _toast(DuesMemberMessages.tossUnavailable, tone: SmashSnackTone.error);
      return;
    }
    await ref.read(myDuesProvider.notifier).opened(round.roundId);
  }

  Future<void> _copy(MyDuesRound round) async {
    final account = round.account;
    if (account == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: account.accountNumber));
    } catch (_) {
      _toast(DuesMemberMessages.copyFailed, tone: SmashSnackTone.error);
      return;
    }
    _toast(DuesMemberMessages.copied);
    await ref.read(myDuesProvider.notifier).opened(round.roundId);
  }

  Future<void> _sent(MyDuesRound round) async {
    MyDuesConfirmResult? last;
    await showDuesConfirmSheet(
      context,
      round: round,
      onConfirm: () async {
        final result = await ref
            .read(myDuesProvider.notifier)
            .confirm(round.roundId);
        last = result;
        return switch (result) {
          MyDuesConfirmResult.done ||
          MyDuesConfirmResult.notTarget ||
          MyDuesConfirmResult.busy => null,
          MyDuesConfirmResult.concurrent => ErrorMessages.concurrent,
          MyDuesConfirmResult.failed => DuesMemberMessages.confirmFailed,
          MyDuesConfirmResult.unknown => DuesMemberMessages.confirmUnknown,
        };
      },
    );
    if (last == MyDuesConfirmResult.notTarget) {
      _toast(DuesMemberMessages.notTarget);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myDuesProvider);
    ref.listen<int>(myDuesProvider.select((s) => s.removedSeq), (_, _) {
      _toast(DuesMemberMessages.confirmedDone);
    });
    if (state.rounds.isEmpty) return const SizedBox.shrink();
    const side = EdgeInsets.fromLTRB(
      SmashSpacing.md,
      0,
      SmashSpacing.md,
      SmashSpacing.md,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SmashSectionHeader(title: DuesMemberMessages.sectionTitle),
        for (final round in state.rounds)
          Padding(
            padding: side,
            child: MyDuesCard(
              key: ValueKey(round.roundId),
              round: round,
              busy: state.busyIds.contains(round.roundId),
              onToss: () => _toss(round),
              onCopy: () => _copy(round),
              onSent: () => _sent(round),
            ),
          ),
      ],
    );
  }
}
