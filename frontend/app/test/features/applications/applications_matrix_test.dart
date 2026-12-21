import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/applications_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 지원서 목록과 상세 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다 (메모 입력 중은 키보드가 올라온 경우도).
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[
    applicationsScreenEntry,
    applicationReviewScreenEntry,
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
          state.label.contains('불러오는 중') || state.label.contains('처리 중');
      final overlay = state.label.contains('시트') || state.label.contains('결과');
      final keyboards = state.label.contains('메모 입력 중')
          ? [0.0, ScreenConditions.keyboardUp]
          : [0.0];
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final keyboard in keyboards) {
            final c = ScreenConditions(
              width: width,
              textScale: scale,
              keyboardHeight: keyboard,
            );
            testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
              await pumpScreen(
                tester,
                entry,
                state,
                conditions: c,
                settle: false,
              );
              for (var i = 0; i < 8; i++) {
                await tester.pump(const Duration(milliseconds: 150));
              }
              if (!animates) await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              for (final element in find.byType(SmashLabel).evaluate()) {
                final box = element.renderObject;
                if (box is! RenderParagraph) continue;
                final left = box.localToGlobal(Offset.zero).dx;
                expect(
                  left,
                  greaterThanOrEqualTo(-0.5),
                  reason: box.text.toPlainText(),
                );
                expect(
                  left + box.size.width,
                  lessThanOrEqualTo(width + 0.5),
                  reason: box.text.toPlainText(),
                );
              }

              // 맨 위 접수 카드: 글자와 스위치가 카드 좌우 가장자리에서 한 칸(16) 안쪽에 있다
              final switchRows = find.byType(SmashSwitchRow);
              if (switchRows.evaluate().isNotEmpty &&
                  entry == applicationsScreenEntry) {
                final panelFinder = find
                    .ancestor(
                      of: switchRows.first,
                      matching: find.byType(SmashPanel),
                    )
                    .first;
                final panel = tester.getRect(panelFinder);
                for (final e
                    in find
                        .descendant(
                          of: panelFinder,
                          matching: find.byType(SmashLabel),
                        )
                        .evaluate()) {
                  final r = tester.getRect(find.byWidget(e.widget));
                  expect(
                    r.left,
                    greaterThanOrEqualTo(panel.left + 16 - 0.5),
                    reason: '카드 왼쪽 가장자리에 붙었다: ${(e.widget as SmashLabel).data}',
                  );
                  expect(
                    r.right,
                    lessThanOrEqualTo(panel.right - 16 + 0.5),
                    reason:
                        '카드 오른쪽 가장자리에 붙었다: ${(e.widget as SmashLabel).data}',
                  );
                }
                final sw = tester.getRect(
                  find
                      .descendant(
                        of: panelFinder,
                        matching: find.byType(Switch),
                      )
                      .first,
                );
                expect(sw.right, lessThanOrEqualTo(panel.right - 16 + 0.5));
              }

              for (final e in find.byType(SmashPressable).evaluate()) {
                final rect = tester.getRect(find.byWidget(e.widget));
                expect(rect.height, greaterThanOrEqualTo(43.5));
                expect(rect.left, greaterThanOrEqualTo(-0.5));
                expect(rect.right, lessThanOrEqualTo(width + 0.5));
              }

              if (overlay &&
                  find.byType(SmashSheetFrame).evaluate().isNotEmpty) {
                final surface = tester.getRect(
                  find
                      .descendant(
                        of: find.byType(SmashSheetFrame),
                        matching: find.byType(Material),
                      )
                      .first,
                );
                expect(surface.left, greaterThanOrEqualTo(-0.5));
                expect(surface.right, lessThanOrEqualTo(width + 0.5));
                expect(surface.bottom, lessThanOrEqualTo(c.height + 0.5));
              }
            });
          }
        }
      }
    }
  }
}
