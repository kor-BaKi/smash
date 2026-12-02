import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/radius.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/pump.dart';
import '../../../support/screen_pump.dart';

/// D3 부품 모양(테두리 없는 카드, 알약 버튼, 연한 청록 보조 버튼, 배지, 선택 줄, 입력창)을 한 화면에 모아
/// 폭 320/360/390 × 글자 1.0/2.0 에서 넘침, 잘림, 터치 크기를 확인한다.
void main() {
  setUpAll(loadPretendard);

  Widget content() => SingleChildScrollView(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashPanel(
            key: const ValueKey('panel'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final tone in SmashBadgeTone.values)
                      SmashBadge(label: '배지 ${tone.name} 긴 이름', tone: tone),
                  ],
                ),
                const SizedBox(height: 12),
                SmashParticipationButtons(
                  actions: const [
                    SmashParticipationAction.attend,
                    SmashParticipationAction.absent,
                  ],
                  onAction: (_) {},
                ),
                const SizedBox(height: 12),
                SmashParticipationButtons(
                  actions: SmashParticipationAction.values,
                  onAction: (_) {},
                ),
                const SizedBox(height: 12),
                SmashButton(label: '크게 누르는 주 버튼', onPressed: () {}),
                const SizedBox(height: 8),
                SmashButton(
                  label: '보조 버튼',
                  variant: SmashButtonVariant.secondary,
                  size: SmashButtonSize.medium,
                  onPressed: () {},
                ),
                const SizedBox(height: 8),
                SmashButton(
                  label: '글자 버튼',
                  variant: SmashButtonVariant.text,
                  onPressed: () {},
                ),
                const SizedBox(height: 8),
                SmashButton(
                  label: '삭제',
                  variant: SmashButtonVariant.danger,
                  onPressed: () {},
                ),
                const SizedBox(height: 8),
                const SmashButton(
                  label: '비활성',
                  variant: SmashButtonVariant.secondary,
                  onPressed: null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SmashPollOptionRow(label: '12월 12일 (토) 저녁 모임', onSelect: () {}),
          const SizedBox(height: 8),
          const SmashPollOptionRow(
            label: '12월 13일 (일)',
            isMine: true,
            result: SmashPollResult(votes: 14, totalVotes: 24),
          ),
          const SizedBox(height: 8),
          const SmashPollOptionRow(
            label: '참석이 어려워요',
            result: SmashPollResult(votes: 7, totalVotes: 24),
          ),
          const SizedBox(height: 12),
          const SmashTextField(label: '이름', hint: '이름을 입력해 주세요'),
        ],
      ),
    ),
  );

  for (final width in [320.0, 360.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('폭 $width, 글자 $scale배: 넘침 0, 모든 조작 요소 48 이상, 글자가 폭 안', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          smashHarness(content(), textScale: scale, width: width),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final e in find.byType(SmashPressable).evaluate()) {
          final size = tester.getSize(find.byWidget(e.widget));
          final rect = tester.getRect(find.byWidget(e.widget));
          expect(size.height, greaterThanOrEqualTo(48), reason: '$size');
          expect(size.width, greaterThanOrEqualTo(48), reason: '$size');
          expect(rect.left, greaterThanOrEqualTo(-0.5));
          expect(rect.right, lessThanOrEqualTo(width + 0.5));
        }
        for (final e in find.byType(SmashLabel).evaluate()) {
          final box = e.renderObject;
          if (box is! RenderParagraph) continue;
          final left = box.localToGlobal(Offset.zero).dx;
          expect(left, greaterThanOrEqualTo(-0.5), reason: box.text.toPlainText());
          expect(
            left + box.size.width,
            lessThanOrEqualTo(width + 0.5),
            reason: box.text.toPlainText(),
          );
        }
        // 카드: 테두리 없는 흰 면, 모서리 26
        final panel = tester.widget<DecoratedBox>(
          find.descendant(
            of: find.byKey(const ValueKey('panel')),
            matching: find.byType(DecoratedBox),
          ).first,
        );
        final decoration = panel.decoration as BoxDecoration;
        expect(decoration.border, isNull);
        expect(decoration.color, SmashColors.surface);
        expect(decoration.borderRadius, BorderRadius.circular(SmashRadius.lg));
      });
    }
  }
}
