import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/applications_states.dart';
import 'package:app/dev/screens/home_shell_states.dart';
import 'package:app/dev/screens/members_states.dart';
import 'package:app/dev/screens/profile_tab_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/chip_row_checks.dart';
import '../../support/screen_pump.dart';

/// S15-A에서 바꾼 화면(홈 머리말, 일정 탭, 운영 탭, 내 정보의 조 이름, 부원 관리의 칩 줄, 지원서 상태 전환)을
/// 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다 (출석 현황과 납부 확인은 각자의 행렬에 있다).
/// 상태마다: 오류 없음, 글자는 화면 폭 안이고 낱말이 잘리지 않음, 누르는 것은 높이 44 이상이고 폭 안
Future<void> main() async {
  await initializeDateFormatting('ko_KR', null);
  setUpAll(loadPretendard);

  final cases = <(ScreenEntry, ScreenState)>[
    for (final s in homeShellScreenEntry.states)
      if (RegExp('홈 탭|일정 탭:|운영 탭 ').hasMatch(s.label))
        (homeShellScreenEntry, s),
    for (final s in profileTabScreenEntry.states)
      if (RegExp('^(부원|임원|긴 이름)').hasMatch(s.label)) (profileTabScreenEntry, s),
    (membersScreenEntry, membersScreenEntry.states.first),
    for (final s in applicationsScreenEntry.states.take(4))
      (applicationsScreenEntry, s),
  ];

  test('검사할 상태가 모두 있다', () {
    expect(cases.map((c) => c.$2.label), hasLength(4 + 6 + 1 + 4));
  });

  for (final (entry, state) in cases) {
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final inset in ScreenConditions.bottomInsets) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
            bottomInset: inset,
          );
          testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
            await pumpScreen(tester, entry, state, conditions: c);
            expect(tester.takeException(), isNull);
            final chipRows = expectChipRowsFit(tester, width);
            if (entry == membersScreenEntry) expect(chipRows, 1);

            bool under(Element e, Finder f) => find
                .descendant(of: f, matching: find.byWidget(e.widget))
                .evaluate()
                .isNotEmpty;
            for (final element in find.byType(RichText).evaluate()) {
              final box = element.renderObject;
              if (box is! RenderParagraph || inChipRow(element)) continue;
              final text = box.text.toPlainText();
              final rect = box.localToGlobal(Offset.zero) & box.size;
              expect(rect.left, greaterThanOrEqualTo(-0.5), reason: text);
              expect(rect.right, lessThanOrEqualTo(width + 0.5), reason: text);
              // 달력 격자와 막대는 정한 크기 안에 맞추는 글자라 따로 검사하고, 입력창의 예시 글자는 한 줄로 둔다.
              // 한 줄보다 긴 이름은 어쩔 수 없이 글자 단위로 줄바꿈된다
              if (under(element, find.byType(SmashCalendar)) ||
                  under(element, find.byType(SmashAppBar)) ||
                  under(element, find.byType(TextField)) ||
                  under(element, find.byKey(SmashLargeTitlePage.barKey)) ||
                  under(element, find.byType(SmashBottomNav)) ||
                  state.label.startsWith('긴 이름')) {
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

            if (entry == applicationsScreenEntry) {
              // 상태 전환: 숫자가 세 자리여도 글자 1.0배에서는 세 칸이 한 줄이고, 어느 크기에서도 라벨은 한 줄이다
              final control = find.byWidgetPredicate(
                (w) => w is SmashSegmentedControl,
              );
              // 큰 글자에서는 화면 아래에 있어서 스크롤해야 만들어진다
              await tester.scrollUntilVisible(
                control,
                100,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.pumpAndSettle();
              final labels = find.descendant(
                of: control,
                matching: find.byType(RichText),
              );
              expect(labels, findsNWidgets(3), reason: '글자 셋뿐이고 아이콘이 없다');
              final tops = <double>{};
              for (final e in labels.evaluate()) {
                final box = e.renderObject! as RenderParagraph;
                tops.add(box.localToGlobal(Offset.zero).dy);
                expect(
                  box.getMaxIntrinsicWidth(double.infinity),
                  lessThanOrEqualTo(box.size.width + 0.5),
                  reason: box.text.toPlainText(),
                );
              }
              if (scale == 1.0) expect(tops, hasLength(1));
            }
          });
        }
      }
    }
  }
}
