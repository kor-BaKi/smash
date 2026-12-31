import 'package:flutter/material.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/design/typography.dart';
import 'dues_member_messages.dart';
import 'dues_member_models.dart';

/// 홈의 회비 카드 한 장. 서버와 통신하지 않는다 (눌림은 콜백으로 나간다).
///
/// - 계좌가 없으면(조장이 아직 등록 전) 안내 글만 보이고 단추는 없다
/// - 은행 이름을 토스 값으로 바꿀 수 없으면 "토스로 송금하기"만 숨기고 계좌번호 복사와 송금했어요는 보인다
/// - 금액을 풀어 쓰는 줄은 금액이 "기본 행사비 + 체육관비 × 횟수"와 같을 때만 보인다
/// - 계좌번호는 화면에만 둔다 (스크린리더는 은행, 예금주, 계좌번호를 한 덩어리로 읽는다)
class MyDuesCard extends StatelessWidget {
  const MyDuesCard({
    super.key,
    required this.round,
    required this.onToss,
    required this.onCopy,
    required this.onSent,
    this.busy = false,
  });

  final MyDuesRound round;
  final VoidCallback onToss;
  final VoidCallback onCopy;
  final VoidCallback onSent;

  /// "송금했어요"를 처리하는 중
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final account = round.account;
    final showToss = account != null && account.tossBank != null;
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (round.reverted) ...[
            const SmashInlineNotice(
              message: DuesMemberMessages.revertedNotice,
              tone: SmashNoticeTone.warning,
            ),
            const SizedBox(height: SmashSpacing.md),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: SmashLabel(round.name, style: SmashText.heading),
                ),
              ),
              const SizedBox(width: SmashSpacing.sm),
              SmashBadge(
                label: round.level == MyDuesLevel.opened
                    ? DuesMemberMessages.badgeOpened
                    : DuesMemberMessages.badgeNone,
                tone: round.level == MyDuesLevel.opened
                    ? SmashBadgeTone.info
                    : SmashBadgeTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashLabel(
            DuesMemberMessages.amountText(round.amount),
            style: SmashText.tabular(SmashText.title),
          ),
          if (round.hasBreakdown) ...[
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(
              DuesMemberMessages.breakdown(round),
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: SmashSpacing.sm),
          SmashLabel(
            DuesMemberMessages.due(round),
            style: SmashText.bodyStrong.copyWith(
              color: round.overdue ? SmashColors.danger : SmashColors.text,
            ),
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            DuesMemberMessages.period(round),
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.md),
          if (account == null)
            const SmashInlineNotice(
              message: DuesMemberMessages.noAccountNotice,
              tone: SmashNoticeTone.info,
            )
          else ...[
            _AccountBlock(account: account),
            const SizedBox(height: SmashSpacing.md),
            SmashLabel(
              DuesMemberMessages.statusOf(round.level),
              style: SmashText.body.copyWith(color: SmashColors.textSecondary),
            ),
            const SizedBox(height: SmashSpacing.md),
            if (showToss) ...[
              Semantics(
                container: true,
                child: SmashButton(
                  label: DuesMemberMessages.tossButton,
                  semanticLabel:
                      '${round.name} ${DuesMemberMessages.tossButton}',
                  icon: Icons.open_in_new,
                  onPressed: onToss,
                ),
              ),
              const SizedBox(height: SmashSpacing.sm),
            ],
            Semantics(
              container: true,
              child: SmashButton(
                label: DuesMemberMessages.copyButton,
                semanticLabel: '${round.name} ${DuesMemberMessages.copyButton}',
                variant: SmashButtonVariant.secondary,
                icon: Icons.copy_outlined,
                onPressed: onCopy,
              ),
            ),
            const SizedBox(height: SmashSpacing.sm),
            Semantics(
              container: true,
              child: SmashButton(
                label: DuesMemberMessages.sentButton,
                semanticLabel: '${round.name} ${DuesMemberMessages.sentButton}',
                variant: SmashButtonVariant.secondary,
                isLoading: busy,
                onPressed: busy ? null : onSent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AccountBlock extends StatelessWidget {
  const _AccountBlock({required this.account});

  final MyDuesAccount account;

  @override
  Widget build(BuildContext context) {
    Widget line(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmashLabel(
            label,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          value,
        ],
      ),
    );
    // 계좌번호는 하이픈 뒤에서 줄바꿈된다 (큰 글자에서도 넘치지 않게)
    final parts = account.accountNumber.split('-');
    final number = Wrap(
      children: [
        for (var i = 0; i < parts.length; i++)
          SmashLabel(
            i < parts.length - 1 ? '${parts[i]}-' : parts[i],
            style: SmashText.tabular(SmashText.bodyStrong),
          ),
      ],
    );
    return Semantics(
      container: true,
      label:
          '${DuesMemberMessages.bankLabel} ${account.bankName}, ${DuesMemberMessages.holderLabel} ${account.accountHolder}, ${DuesMemberMessages.numberLabel} ${account.accountNumber}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            SmashSpacing.sm,
            SmashSpacing.sm,
            SmashSpacing.sm,
            SmashSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: SmashColors.brandTintSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(
                DuesMemberMessages.bankLabel,
                SmashLabel(account.bankName, style: SmashText.bodyStrong),
              ),
              line(
                DuesMemberMessages.holderLabel,
                SmashLabel(account.accountHolder, style: SmashText.bodyStrong),
              ),
              line(DuesMemberMessages.numberLabel, number),
            ],
          ),
        ),
      ),
    );
  }
}
