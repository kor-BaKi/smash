import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/availability_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 가능 요일 화면과 홈 안내 카드 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다.
/// 칸마다: 오류(넘침) 없음, 글자는 화면 폭 안(글자가 줄바꿈되어 칸 안에 들어간다), 누르는 것은 높이 44 이상이고 폭 안,
/// 제출 단추(하단 막대)는 아래 안전 영역 위에 온전히 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[
    availabilityScreenEntry,
    needGroupNoticeScreenEntry,
  ];

  test('갤러리 상태 이름은 겹치지 않는다', () {
    for (final e in entries) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  for (final entry in entries) {
    for (final state in entry.states) {
      final animates =
          state.label.contains('불러오는 중') || state.label.contains('제출 중');
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final inset in ScreenConditions.bottomInsets) {
            final c = ScreenConditions(
              width: width,
              textScale: scale,
              bottomInset: inset,
            );
            testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
              await pumpScreen(
                tester,
                entry,
                state,
                conditions: c,
                settle: false,
              );
              for (var i = 0; i < 6; i++) {
                await tester.pump(const Duration(milliseconds: 150));
              }
              if (!animates) await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              for (final element in find.byType(RichText).evaluate()) {
                final box = element.renderObject;
                if (box is! RenderParagraph) continue;
                final rect = box.localToGlobal(Offset.zero) & box.size;
                expect(
                  rect.left,
                  greaterThanOrEqualTo(-0.5),
                  reason: box.text.toPlainText(),
                );
                expect(
                  rect.right,
                  lessThanOrEqualTo(width + 0.5),
                  reason: box.text.toPlainText(),
                );
                // 글자가 칸보다 넓어 잘리지 않는다 (줄바꿈으로 칸 안에 들어간다)
                expect(
                  box.getMinIntrinsicWidth(double.infinity),
                  lessThanOrEqualTo(box.size.width + 0.5),
                  reason: '글자가 잘린다: ${box.text.toPlainText()}',
                );
              }

              for (final e in find.byType(SmashPressable).evaluate()) {
                final rect = tester.getRect(find.byWidget(e.widget));
                expect(rect.height, greaterThanOrEqualTo(43.5));
                expect(rect.left, greaterThanOrEqualTo(-0.5));
                expect(rect.right, lessThanOrEqualTo(width + 0.5));
              }

              for (final bar in find.byType(SmashBottomBar).evaluate()) {
                final rect = tester.getRect(find.byWidget(bar.widget));
                expect(rect.bottom, closeTo(c.height, 0.5));
                for (final b
                    in find
                        .descendant(
                          of: find.byWidget(bar.widget),
                          matching: find.byType(SmashButton),
                        )
                        .evaluate()) {
                  final r = tester.getRect(find.byWidget(b.widget));
                  expect(
                    r.bottom,
                    lessThanOrEqualTo(c.height - inset + 0.5),
                    reason: '제출 단추가 아래 안전 영역과 겹친다',
                  );
                }
              }
            });
          }
        }
      }
    }
  }
}
