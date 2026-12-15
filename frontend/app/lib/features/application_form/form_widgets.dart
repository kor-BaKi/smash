import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'form_models.dart';

/// 지원자가 쓰는 공개 지원 화면 주소 (서버가 주는 웹 페이지 `apply.html`, 로그인이 필요 없다)
const applyPageUrl = 'https://cju-smash.duckdns.org/apply.html';

/// 접수 상태 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class FormStatusPill extends StatelessWidget {
  const FormStatusPill({super.key, required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = SmashBadge.colorsFor(
      isActive ? SmashBadgeTone.info : SmashBadgeTone.neutral,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SmashRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                isActive ? Icons.lock_open_outlined : Icons.lock_outline,
                size: 14,
                color: foreground,
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: SmashLabel(
                isActive ? '접수 중' : '접수 마감',
                style: SmashText.caption.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 질문 종류 아이콘
IconData kindIcon(QuestionKind k) => switch (k) {
  QuestionKind.text => Icons.short_text,
  QuestionKind.multiline => Icons.notes,
  QuestionKind.select => Icons.checklist,
};

/// 질문 한 줄 요약 (스크린리더가 읽는 말)
String questionSemantics(FormQuestionItem q, int index, int total) {
  final base =
      '$total개 중 ${index + 1}번째 질문, ${q.content}, ${q.kind.label}, ${q.isRequired ? '꼭 답해야 해요' : '비워 둘 수 있어요'}';
  return q.kind == QuestionKind.select && q.optionList.isNotEmpty
      ? '$base, 선택지 ${q.optionList.join(', ')}'
      : base;
}

/// 시각 한 줄: "12월 20일 18:00" (서버가 준 값 그대로의 날짜와 시각이고 앱 시계로 판단하지 않는다)
String formatPeriod(DateTime? v) {
  if (v == null) return '정하지 않음';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${v.year}년 ${v.month}월 ${v.day}일 ${two(v.hour)}:${two(v.minute)}';
}

/// 지원 주소 시트: 주소와 QR을 보이고 주소를 복사한다
Future<void> showApplyLinkSheet(
  BuildContext context, {
  required Future<void> Function() onCopy,
}) {
  return showSmashSheet<void>(
    context: context,
    title: '지원 화면 주소',
    builder: (sheetContext) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashLabel(
          '지원하려는 사람은 이 주소로 들어와서 지원서를 내요. 로그인은 필요 없고, 접수 중일 때만 열려요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.md),
        Center(
          child: Semantics(
            label: '지원 화면 주소 QR 코드',
            child: ExcludeSemantics(
              child: QrImageView(
                data: applyPageUrl,
                size: 180,
                backgroundColor: SmashColors.surface,
              ),
            ),
          ),
        ),
        const SizedBox(height: SmashSpacing.sm),
        Center(
          child: SelectableText(
            applyPageUrl,
            textAlign: TextAlign.center,
            style: SmashText.caption,
          ),
        ),
        const SizedBox(height: SmashSpacing.md),
        SmashButton(
          label: '주소 복사',
          icon: Icons.copy_outlined,
          onPressed: () async {
            await onCopy();
            if (sheetContext.mounted) Navigator.of(sheetContext).pop();
          },
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '닫기',
          variant: SmashButtonVariant.secondary,
          onPressed: () => Navigator.of(sheetContext).pop(),
        ),
      ],
    ),
  );
}
