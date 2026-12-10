import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/schedule_calendar_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 일정 탭 달력(갤러리 17가지 상태)을 기기 폭 320/360/390 × 글자 1.0/2.0 × 키보드(없음/올라옴)로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 48 이상이고 폭 안, 날짜 칸은 너비 44 이상(폭 320 포함),
/// 달력 격자의 글자는 1.3배를 넘지 않고(글자 2.0배에서도) 아래 목록은 그대로 따른다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  test('갤러리 상태 개수와 이름 규칙', () {
    expect(scheduleCalendarScreenEntry.states.length, 17);
    expect(
      scheduleCalendarScreenEntry.states.map((s) => s.label).toSet().length,
      17,
    );
    expect(
      scheduleCalendarScreenEntry.states.last.label,
      startsWith('직접 눌러 보기'),
    );
  });

  for (final state in scheduleCalendarScreenEntry.states) {
    final animates = state.label.contains('불러오는 중');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final keyboard in [
          0.0,
          // 나가기 확인은 키보드를 먼저 내리므로 키보드가 올라온 채로 뜨지 않는다
          if (!state.label.contains('나가려 하면')) ScreenConditions.keyboardUp,
        ]) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
            keyboardHeight: keyboard,
          );
          testWidgets('${state.label} | $c', (tester) async {
            final handle = tester.ensureSemantics();
            await pumpScreen(
              tester,
              scheduleCalendarScreenEntry,
              state,
              conditions: c,
              settle: false,
            );
            for (var i = 0; i < 8; i++) {
              await tester.pump(const Duration(milliseconds: 150));
            }
            if (!animates) await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // 글자는 폭 안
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

            // 누르는 것: 높이 48 이상, 폭 안
            for (final e in find.byType(SmashPressable).evaluate()) {
              final rect = tester.getRect(find.byWidget(e.widget));
              expect(rect.height, greaterThanOrEqualTo(47.5));
              expect(rect.left, greaterThanOrEqualTo(-0.5));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }

            // 날짜 칸: 너비 44 이상 (폭 320에서도)
            final days = find.bySemanticsLabel(RegExp(r'^\d+월 \d+일 .요일'));
            if (days.evaluate().isNotEmpty) {
              final firstCell = tester.getRect(days.first);
              expect(firstCell.width, greaterThanOrEqualTo(43.9));
            }

            // 격자 글자는 1.3배까지, 목록과 요약은 시스템 배율 그대로
            final calendar = find.byType(SmashCalendar);
            if (calendar.evaluate().isNotEmpty) {
              final grid = MediaQuery.textScalerOf(tester.element(calendar));
              expect(grid.scale(10), lessThanOrEqualTo(13.01));
              expect(
                grid.scale(10),
                scale >= 1.3 ? closeTo(13, 0.01) : closeTo(10 * scale, 0.01),
              );
            }
            handle.dispose();
          });
        }
      }
    }
  }
}
