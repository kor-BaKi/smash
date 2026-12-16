import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/application_form_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 지원서 양식 관리 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다 (질문 추가 시트는 키보드가 올라온 경우도).
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[applicationFormScreenEntry];

  test('갤러리 상태 이름은 겹치지 않는다', () {
    for (final e in entries) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  for (final entry in entries) {
    for (final state in entry.states) {
      final animates =
          state.label.contains('불러오는 중') ||
          state.label.contains('처리 중') ||
          state.label.contains('단추 잠김');
      final overlay = state.label.contains('시트') || state.label.contains('메뉴');
      final keyboards =
          (state.label.contains('질문 추가 시트') ||
              state.label.contains('기간 시트') ||
              state.label.contains('언제까지'))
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
