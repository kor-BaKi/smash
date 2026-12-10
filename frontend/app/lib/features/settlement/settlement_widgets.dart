import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/design/typography.dart';
import 'settlement_model.dart';

/// 클립보드에 복사하고 안내한다. 계좌번호는 화면 밖(클립보드)으로만 나가고 로그에는 남기지 않는다
Future<void> copyAndNotify(
  BuildContext context,
  String text,
  String message,
) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSmashSnackBar(context, message);
}

/// 금액이나 숫자를 보이는 글자 (숫자 폭이 같다)
TextStyle tabular(TextStyle style) => SmashText.tabular(style);

/// 진행 막대 (뜻은 옆의 숫자 문구가 전한다)
class SettlementProgressBar extends StatelessWidget {
  const SettlementProgressBar({
    super.key,
    required this.done,
    required this.total,
  });

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final fraction = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 8,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: SmashColors.fillBar),
              ),
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction,
                  child: const ColoredBox(color: SmashColors.brand),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "N명 중 M명 확인" 한 줄과 진행 막대
class SettlementProgress extends StatelessWidget {
  const SettlementProgress({super.key, required this.info});

  final SettlementInfo info;

  static String text(SettlementInfo info) =>
      '${info.riderCount}명 중 ${info.confirmedCount}명 확인';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmashLabel(text(info), style: tabular(SmashText.bodyStrong)),
        const SizedBox(height: SmashSpacing.xs),
        SettlementProgressBar(
          done: info.confirmedCount,
          total: info.riderCount,
        ),
      ],
    );
  }
}

/// 은행과 계좌번호 카드와 복사 단추
class SettlementAccountCard extends StatelessWidget {
  const SettlementAccountCard({
    super.key,
    required this.info,
    this.title = '입금 계좌',
    this.onToss,
    this.onCopyNumber,
    this.onCopyAll,
  });

  final SettlementInfo info;
  final String title;

  /// 토스로 송금하기 (탑승자 화면에만). 가장 눈에 띄는 주 단추다
  final VoidCallback? onToss;
  final VoidCallback? onCopyNumber;
  final VoidCallback? onCopyAll;

  @override
  Widget build(BuildContext context) {
    if (!info.hasAccount) {
      return const SmashInlineNotice(
        tone: SmashNoticeTone.warning,
        message: '계좌 정보가 없어요. 결제자에게 직접 확인해 주세요.',
      );
    }
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashLabel(
            title,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(info.accountBank, style: SmashText.bodyStrong),
          const SizedBox(height: 2),
          SmashLabel(info.accountNumber, style: tabular(SmashText.heading)),
          const SizedBox(height: SmashSpacing.md),
          if (onToss != null) ...[
            SmashButton(label: '토스로 송금하기', icon: Icons.send, onPressed: onToss),
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(
              '토스에 정보가 채워지지 않으면 아래에서 복사해서 쓰세요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(height: SmashSpacing.md),
          ],
          if (onCopyNumber != null)
            SmashButton(
              label: '계좌번호 복사',
              icon: Icons.content_copy_outlined,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              onPressed: onCopyNumber,
            ),
          if (onCopyNumber != null && onCopyAll != null)
            const SizedBox(height: SmashSpacing.sm),
          if (onCopyAll != null)
            SmashButton(
              label: '은행과 계좌번호 함께 복사',
              icon: Icons.content_copy_outlined,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              onPressed: onCopyAll,
            ),
        ],
      ),
    );
  }
}

/// 한 줄 정보 (왼쪽 이름, 오른쪽 값). 폭이 좁거나 글자가 크면 값이 아래로 내려간다
class SettlementInfoRow extends StatelessWidget {
  const SettlementInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SmashSpacing.xs),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 2,
          children: [
            SmashLabel(
              label,
              style: SmashText.body.copyWith(color: SmashColors.textSecondary),
            ),
            Padding(
              padding: const EdgeInsets.only(left: SmashSpacing.sm),
              child: SmashLabel(
                value,
                style: tabular(strong ? SmashText.bodyStrong : SmashText.body),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
