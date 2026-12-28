import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/activity_admin_states.dart';
import 'package:app/dev/screens/fake_names.dart';
import 'package:app/dev/screens/home_sheets_states.dart';
import 'package:app/dev/screens/schedule_calendar_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/chip_row_checks.dart';
import '../../support/screen_pump.dart';

/// 보장 기간을 보여 주는 화면(일정 요약, 이월 시트, 출석 현황)의 상태를 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다.
/// 상태마다: 오류(넘침) 없음, 글자는 화면 폭 안이고 잘리지 않음(달력 격자 제외), 누르는 것은 높이 44 이상이고 폭 안
Future<void> main() async {
  await initializeDateFormatting('ko_KR', null);
  setUpAll(loadPretendard);

  final cases = <(ScreenEntry, ScreenState)>[
    for (final s in scheduleCalendarScreenEntry.states)
      if (RegExp('평범한 달|요약|기간|방학|참여 기록 없음|조 미배정').hasMatch(s.label))
        (scheduleCalendarScreenEntry, s),
    for (final s in homeSheetsScreenEntry.states)
      if (s.label.startsWith('이월 시트')) (homeSheetsScreenEntry, s),
    for (final s in attendanceScreenEntry.states) (attendanceScreenEntry, s),
  ];

  test('검사할 상태가 모두 있고 이름이 겹치지 않는다', () {
    expect(cases.length, 8 + 15 + 21);
    expect(cases.map((c) => c.$2.label).toSet().length, cases.length);
  });

  for (final (entry, state) in cases) {
    final animates = RegExp('불러오는 중|확정 중').hasMatch(state.label);
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final inset in ScreenConditions.bottomInsets) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
            bottomInset: inset,
          );
          testWidgets('${state.label} | $c', (tester) async {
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

            if (state.label.startsWith('조 고르기')) {
              // 큰 글자에서는 칩 줄이 화면 아래에 있어서 스크롤해야 만들어진다
              await tester.scrollUntilVisible(
                find.byWidgetPredicate((w) => w is SmashChipRow),
                100,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.pumpAndSettle();
              expect(expectChipRowsFit(tester, width), 1);
            }

            final calendar = find.byType(SmashCalendar);
            for (final element in find.byType(RichText).evaluate()) {
              final box = element.renderObject;
              if (box is! RenderParagraph || inChipRow(element)) continue;
              final text = box.text.toPlainText();
              final rect = box.localToGlobal(Offset.zero) & box.size;
              expect(rect.left, greaterThanOrEqualTo(-0.5), reason: text);
              expect(rect.right, lessThanOrEqualTo(width + 0.5), reason: text);
              final inCalendar = find
                  .descendant(
                    of: calendar,
                    matching: find.byWidget(element.widget),
                  )
                  .evaluate()
                  .isNotEmpty;
              if (inCalendar) continue;
              // 한 줄보다 긴 이름은 글자 단위로 줄바꿈된다: 줄임표 없이 끝까지 보이는지만 본다
              if (state.label.startsWith(galleryDistinctLabel)) {
                expect(box.didExceedMaxLines, isFalse, reason: text);
                continue;
              }
              expect(
                box.getMinIntrinsicWidth(double.infinity),
                lessThanOrEqualTo(box.size.width + 0.5),
                reason: '글자가 잘린다: $text',
              );
            }
            for (final e in find.byType(SmashPressable).evaluate()) {
              final rect = tester.getRect(find.byWidget(e.widget));
              expect(rect.height, greaterThanOrEqualTo(43.5));
              if (inChipRow(e)) continue;
              expect(rect.left, greaterThanOrEqualTo(-0.5));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }
            for (final e in find.byType(SmashSheetFrame).evaluate()) {
              final rect = tester.getRect(find.byWidget(e.widget));
              expect(rect.bottom, lessThanOrEqualTo(c.height + 0.5));
            }
          });
        }
      }
    }
  }
}
