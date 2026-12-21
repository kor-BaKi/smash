import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/semester_states.dart';
import 'package:app/features/groups/semester_confirm_bar.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 새 학기 조 편성 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다 (초기화 시트는 키보드가 올라온 경우도).
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[semesterScreenEntry];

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
          state.label.contains('만드는 중') ||
          state.label.contains('처리 중');
      final overlay = state.label.contains('시트') || state.label.contains('확인');
      final keyboards =
          state.label.contains('새 학기 시작하기 시트') || state.label.contains('검색')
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

                for (final element in find.byType(SmashLabel).evaluate()) {
                  // 가로로 밀어 보는 필터 칩 줄은 화면 밖으로 이어지는 것이 정상이다
                  final scroller = element
                      .findAncestorWidgetOfExactType<SingleChildScrollView>();
                  if (scroller?.scrollDirection == Axis.horizontal) continue;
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
                  final inChipRow =
                      e
                          .findAncestorWidgetOfExactType<
                            SingleChildScrollView
                          >()
                          ?.scrollDirection ==
                      Axis.horizontal;
                  if (inChipRow) continue;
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

                // 떠 있는 확정 바: 좌우 여백을 두고 아래 안전 영역(최소 12) 위에 뜬다. 키보드가 올라오면 숨긴다
                final floatingBar = find.byKey(SemesterConfirmBar.barKey);
                if (keyboard > 0) {
                  expect(floatingBar, findsNothing, reason: '키보드가 올라오면 바를 숨긴다');
                } else if (floatingBar.evaluate().isNotEmpty) {
                  final r = tester.getRect(floatingBar);
                  final gap = inset > SemesterConfirmBar.minBottomGap
                      ? inset
                      : SemesterConfirmBar.minBottomGap;
                  expect(r.bottom, closeTo(c.height - gap, 0.5));
                  expect(r.left, closeTo(16, 0.5));
                  expect(r.right, closeTo(width - 16, 0.5));
                  final button = tester.getRect(
                    find.descendant(
                      of: floatingBar,
                      matching: find.byType(SmashButton),
                    ),
                  );
                  expect(button.height, greaterThanOrEqualTo(43.5));
                  expect(button.left, greaterThanOrEqualTo(r.left));
                  expect(button.right, lessThanOrEqualTo(r.right));
                  expect(
                    find.byKey(SemesterConfirmBar.shadowKey),
                    findsOneWidget,
                  );
                }

                // 확정 단추(하단 고정)는 아래 안전 영역 위에 온전히 있다 (공용 하단 막대를 쓰지 않으면 겹쳐서 잘린다)
                for (final b
                    in find
                        .byWidgetPredicate(
                          (w) =>
                              w is SmashButton &&
                              w.label.endsWith('명 배정 확정하기') &&
                              w.onPressed != null,
                        )
                        .evaluate()) {
                  final inSheet = find
                      .ancestor(
                        of: find.byWidget(b.widget),
                        matching: find.byType(SmashSheetFrame),
                      )
                      .evaluate()
                      .isNotEmpty;
                  if (inSheet) continue;
                  final rect = tester.getRect(find.byWidget(b.widget));
                  expect(
                    rect.bottom,
                    lessThanOrEqualTo(c.height - inset + 0.5),
                    reason: '확정 단추가 아래 안전 영역과 겹친다: $rect',
                  );
                }

                // 아래 안전 영역(홈 인디케이터): 시트와 하단 고정 막대의 단추는 그 영역과 겹치지 않는다.
                // (스크롤로 화면 밖에 있는 단추는 제외 — 걸쳐 있는 것이 문제다)
                if (keyboard == 0) {
                  final buttons = [
                    ...find
                        .descendant(
                          of: find.byType(SmashSheetFrame),
                          matching: find.byType(SmashButton),
                        )
                        .evaluate(),
                    ...find
                        .descendant(
                          of: find.byType(SmashBottomBar),
                          matching: find.byType(SmashButton),
                        )
                        .evaluate(),
                  ];
                  for (final b in buttons) {
                    final button = find.byWidget(b.widget);
                    // 시트 안에서 스크롤되는 내용이면 단추가 아니라 스크롤 영역(보이는 창)이 안전 영역 위에서 끝나야 한다
                    final scroll = find.ancestor(
                      of: button,
                      matching: find.byType(Scrollable),
                    );
                    final rect = tester.getRect(
                      scroll.evaluate().isNotEmpty ? scroll.last : button,
                    );
                    expect(
                      rect.bottom,
                      lessThanOrEqualTo(c.height - inset + 0.5),
                      reason: '아래 안전 영역과 겹친다: $rect, 안전 영역 $inset',
                    );
                  }
                  for (final bar in find.byType(SmashBottomBar).evaluate()) {
                    final rect = tester.getRect(find.byWidget(bar.widget));
                    expect(
                      rect.bottom,
                      closeTo(c.height, 0.5),
                      reason: '막대는 화면 맨 아래에 붙는다',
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
