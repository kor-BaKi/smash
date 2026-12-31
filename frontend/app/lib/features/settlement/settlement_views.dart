import 'package:flutter/material.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/design/typography.dart';
import 'settlement_math.dart';
import 'settlement_model.dart';
import 'settlement_widgets.dart';

/// 결제자 화면: 받을 금액 요약, 탑승자별 확인, 내 계좌, 정산 삭제.
///
/// - 확인은 결제자만 한다 (탑승자가 스스로 표시하는 기능은 서버에 없다). "확인했어요"는 되돌릴 수 있고,
///   요청 중인 사람의 단추는 잠긴다 (같은 사람 연타는 무시된다)
/// - 상태는 색만이 아니라 아이콘과 글자로 구분한다: 확인 전은 시계 아이콘과 "확인 전", 확인했으면 체크 아이콘과 "확인했어요"
class SettlementPayerView extends StatelessWidget {
  const SettlementPayerView({
    super.key,
    required this.info,
    required this.busyUserIds,
    required this.deleting,
    required this.onToggle,
    required this.onCopyNumber,
    required this.onDelete,
  });

  final SettlementInfo info;
  final Set<int> busyUserIds;
  final bool deleting;
  final ValueChanged<int> onToggle;
  final VoidCallback onCopyNumber;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final allConfirmed =
        info.riderCount > 0 && info.confirmedCount == info.riderCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (allConfirmed) ...[
                const Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 22,
                      color: SmashColors.brand,
                    ),
                    SizedBox(width: SmashSpacing.xs),
                    Expanded(
                      child: SmashLabel('모두 보냈어요', style: SmashText.heading),
                    ),
                  ],
                ),
                const SizedBox(height: SmashSpacing.sm),
              ],
              SettlementInfoRow(
                label: '택시비 총액',
                value: SettlementMath.won(info.totalAmount),
              ),
              SettlementInfoRow(
                label: '1인당 금액',
                value: SettlementMath.won(info.amountPerPerson),
                strong: true,
              ),
              const Divider(height: SmashSpacing.lg),
              SettlementInfoRow(
                label: '받을 금액',
                value: SettlementMath.won(info.receivableTotal),
              ),
              SettlementInfoRow(
                label: '확인한 금액',
                value: SettlementMath.won(info.confirmedTotal),
                strong: true,
              ),
              const SizedBox(height: SmashSpacing.sm),
              SettlementProgress(info: info),
            ],
          ),
        ),
        const SizedBox(height: SmashSpacing.lg),
        const SmashSectionHeader(
          title: '탑승자별 확인',
          padding: EdgeInsets.only(bottom: SmashSpacing.sm),
        ),
        const SmashLabel(
          '송금을 받은 것을 확인하면 "확인했어요"를 눌러 주세요. 잘못 눌렀다면 되돌릴 수 있어요.',
          style: SmashText.caption,
        ),
        const SizedBox(height: SmashSpacing.sm),
        for (final payment in info.payments)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: _RiderRow(
              key: ValueKey('rider-${payment.userId}'),
              payment: payment,
              amount: info.amountPerPerson,
              busy: busyUserIds.contains(payment.userId),
              onToggle: () => onToggle(payment.userId),
            ),
          ),
        const SizedBox(height: SmashSpacing.md),
        SettlementAccountCard(
          info: info,
          title: '내 계좌',
          onCopyNumber: onCopyNumber,
        ),
        const SizedBox(height: SmashSpacing.xl),
        SmashButton(
          label: '정산 삭제',
          icon: Icons.delete_outline,
          variant: SmashButtonVariant.danger,
          size: SmashButtonSize.medium,
          isLoading: deleting,
          onPressed: deleting ? null : onDelete,
        ),
      ],
    );
  }
}

class _RiderRow extends StatelessWidget {
  const _RiderRow({
    super.key,
    required this.payment,
    required this.amount,
    required this.busy,
    required this.onToggle,
  });

  final SettlementPayment payment;
  final int amount;
  final bool busy;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final paid = payment.isPaid;
    final paidAt = SettlementMath.paidAtText(payment.paidAt);
    final status = paid
        ? (paidAt == null ? '확인했어요' : '확인했어요 · $paidAt')
        : '확인 전';
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SmashLabel(
                  payment.shownName,
                  style: SmashText.bodyStrong,
                ),
              ),
              SmashLabel(
                SettlementMath.won(amount),
                style: tabular(SmashText.body),
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.xs),
          Row(
            children: [
              Icon(
                paid ? Icons.check_circle_outline : Icons.schedule,
                size: 18,
                color: paid ? SmashColors.brand : SmashColors.textSecondary,
              ),
              const SizedBox(width: SmashSpacing.xs),
              Expanded(
                child: SmashLabel(
                  status,
                  style: tabular(
                    SmashText.caption.copyWith(
                      color: paid
                          ? SmashColors.brandDeep
                          : SmashColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: paid ? '되돌리기' : '확인했어요',
            semanticLabel: paid
                ? '${payment.shownName} 확인 되돌리기'
                : '${payment.shownName} 송금 확인했어요',
            variant: paid
                ? SmashButtonVariant.secondary
                : SmashButtonVariant.primary,
            size: SmashButtonSize.medium,
            isLoading: busy,
            onPressed: busy ? null : onToggle,
          ),
        ],
      ),
    );
  }
}

/// 탑승자 화면: "OOO님께 N원을 보내 주세요"를 가장 크게, 계좌 카드, 내 상태, 전체 진행(합계만).
///
/// **다른 탑승자의 이름이나 납부 여부는 보이지 않는다.** 서버는 모든 탑승자의 상태를 내려 주지만, 서로의 납부 여부가
/// 드러나지 않게 하려고 이 화면은 "N명 중 M명 확인"이라는 합계와 내 상태만 보인다.
/// 탑승자가 스스로 "보냈어요"를 표시하는 기능은 서버에 없다.
class SettlementRiderView extends StatelessWidget {
  const SettlementRiderView({
    super.key,
    required this.info,
    required this.myUserId,
    required this.onToss,
    required this.onCopyNumber,
    required this.onCopyAll,
  });

  final SettlementInfo info;
  final int myUserId;
  final VoidCallback onToss;
  final VoidCallback onCopyNumber;
  final VoidCallback onCopyAll;

  /// 맨 위 큰 문구
  static String headline(SettlementInfo info) =>
      '${info.shownPayerName}님께 ${SettlementMath.won(info.amountPerPerson)}을 보내 주세요';

  @override
  Widget build(BuildContext context) {
    final mine = info.paymentOf(myUserId);
    final confirmed = mine?.isPaid ?? false;
    final paidAt = SettlementMath.paidAtText(mine?.paidAt);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel(
            headline(info),
            style: tabular(
              SmashText.display.copyWith(fontSize: 28, height: 36 / 28),
            ),
          ),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          '택시비 ${SettlementMath.won(info.totalAmount)}을 결제자를 포함한 모두가 나눈 금액이에요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.lg),
        SettlementAccountCard(
          info: info,
          onToss: info.hasAccount ? onToss : null,
          onCopyNumber: info.hasAccount ? onCopyNumber : null,
          onCopyAll: info.hasAccount ? onCopyAll : null,
        ),
        const SizedBox(height: SmashSpacing.lg),
        SmashPanel(
          variant: confirmed
              ? SmashPanelVariant.tinted
              : SmashPanelVariant.plain,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    confirmed ? Icons.check_circle_outline : Icons.schedule,
                    size: 22,
                    color: confirmed
                        ? SmashColors.brand
                        : SmashColors.textSecondary,
                  ),
                  const SizedBox(width: SmashSpacing.xs),
                  Expanded(
                    child: SmashLabel(
                      confirmed ? '확인됐어요' : '결제자가 확인하기 전이에요',
                      style: SmashText.heading,
                    ),
                  ),
                ],
              ),
              if (confirmed && paidAt != null) ...[
                const SizedBox(height: 2),
                SmashLabel(
                  paidAt,
                  style: tabular(
                    SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
              ],
              if (!confirmed) ...[
                const SizedBox(height: SmashSpacing.xs),
                const SmashLabel(
                  '송금한 뒤 결제자가 확인하면 바뀌어요.',
                  style: SmashText.caption,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: SmashSpacing.lg),
        SettlementProgress(info: info),
      ],
    );
  }
}
