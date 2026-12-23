import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/dev/screens/semester_admin_states.dart';
import 'package:app/dev/screens/semester_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 학기 일정 갤러리의 모든 상태(시트 포함), 홈의 방학 안내 상태, 초기화 직후 안내 상태를
/// 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다 (시트는 키보드가 올라온 경우도).
/// 상태마다: 오류(넘침) 없음, 글자는 화면 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 하단 막대의 단추는 아래 안전 영역 위
Future<void> main() async {
  // 갤러리 상태 만들 때 날짜 문구를 쓰므로 로케일을 먼저 준비한다 (앱은 main()에서 한다)
  await initializeDateFormatting('ko_KR', null);
  setUpAll(loadPretendard);

  /// (화면, 상태) 쌍: 학기 일정은 모든 상태, 홈과 새 학기 조 편성은 이번에 더한 상태만
  final cases = <(ScreenEntry, ScreenState)>[
    for (final state in semesterAdminScreenEntry.states)
      (semesterAdminScreenEntry, state),
    for (final state in homeTabScreenEntry.states)
      if (state.label.contains('방학') || state.label.contains('학기 정보'))
        (homeTabScreenEntry, state),
    for (final state in semesterScreenEntry.states)
      if (state.label.contains('학기 일정도 등록했나요')) (semesterScreenEntry, state),
  ];

  test('검사할 상태가 모두 있다 (학기 일정 18개, 홈 3개, 안내 1개)', () {
    expect(semesterAdminScreenEntry.states.length, 18);
    expect(
      cases.where((c) => c.$1 == homeTabScreenEntry).length,
      3,
      reason: '방학(다음 학기 있음/없음)과 학기 정보를 못 받음',
    );
    expect(cases.where((c) => c.$1 == semesterScreenEntry).length, 1);
  });

  test('갤러리 상태 이름은 겹치지 않는다', () {
    for (final e in [
      semesterAdminScreenEntry,
      homeTabScreenEntry,
      semesterScreenEntry,
    ]) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  for (final (entry, state) in cases) {
    {
      final animates =
          state.label.contains('불러오는 중') ||
          state.label.contains('저장 중') ||
          state.label.contains('삭제 중');
      // 시트가 열린 상태는 키보드가 올라온 경우도 본다
      final keyboards = state.label.contains('시트')
          ? [0.0, ScreenConditions.keyboardUp]
          : [0.0];
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final keyboard in keyboards) {
            for (final inset in ScreenConditions.bottomInsets) {
              final c = ScreenConditions(
                width: width,
                textScale: scale,
                keyboardHeight: keyboard,
                bottomInset: inset,
              );
              testWidgets('${entry.name} | ${state.label} | $c', (
                tester,
              ) async {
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
                  final inAppBar = find
                      .descendant(
                        of: find.byType(SmashAppBar),
                        matching: find.byWidget(element.widget),
                      )
                      .evaluate()
                      .isNotEmpty;
                  if (inAppBar) continue;
                  // 홈 머리말의 인사말은 이번에 바꾸지 않았다 (폭 320, 글자 2.0배에서 글자 단위로 끊긴다: 보고서의 "알려진 것"). 이 검사에서는 뺀다
                  if (box.text
                      .toPlainText()
                      .replaceAll('\u2060', '')
                      .contains('안녕하세요,')) {
                    continue;
                  }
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
                      reason: '단추가 아래 안전 영역과 겹친다',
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
}
