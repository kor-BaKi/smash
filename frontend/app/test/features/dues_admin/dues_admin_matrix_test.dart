import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/dues_admin_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/chip_row_checks.dart';
import '../../support/screen_pump.dart';

/// 회비 관리 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다 (입력 화면과 시트는 키보드가 올라온 경우도).
/// 상태마다: 오류(넘침) 없음, 글자는 화면 폭 안이고 잘리지 않음, 누르는 것은 높이 44 이상이고 폭 안, 하단 단추는 아래 안전 영역 위
Future<void> main() async {
  await initializeDateFormatting('ko_KR', null);
  setUpAll(loadPretendard);

  final entries = [
    duesAdminScreenEntry,
    duesRoundScreenEntry,
    duesRoundFormScreenEntry,
    duesAccountsScreenEntry,
    duesCheckScreenEntry,
  ];
  final cases = <(ScreenEntry, ScreenState)>[
    for (final e in entries)
      for (final s in e.states) (e, s),
  ];

  test('검사할 상태가 모두 있고 이름이 겹치지 않는다', () {
    expect(entries.map((e) => e.states.length), [5, 9, 24, 12, 17]);
    for (final e in entries) {
      expect(e.states.map((s) => s.label).toSet().length, e.states.length);
    }
  });

  for (final (entry, state) in cases) {
    {
      final animates =
          state.label.contains('불러오는 중') || state.label.contains('세는 중');
      // 시트가 열린 상태는 키보드가 올라온 경우도 본다
      final keyboards =
          entry == duesRoundFormScreenEntry ||
              state.label.contains('시트') ||
              state.label.contains('저장 전')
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
                final chipRows = expectChipRowsFit(tester, width);
                if (state.label.startsWith('조 고르기')) expect(chipRows, 1);

                for (final element in find.byType(RichText).evaluate()) {
                  final box = element.renderObject;
                  if (box is! RenderParagraph || inChipRow(element)) continue;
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
                  expect(
                    box.getMinIntrinsicWidth(double.infinity),
                    lessThanOrEqualTo(box.size.width + 0.5),
                    reason: '글자가 잘린다: ${box.text.toPlainText()}',
                  );
                }

                for (final e in find.byType(SmashPressable).evaluate()) {
                  final rect = tester.getRect(find.byWidget(e.widget));
                  expect(rect.height, greaterThanOrEqualTo(43.5));
                  if (inChipRow(e)) continue;
                  expect(rect.left, greaterThanOrEqualTo(-0.5));
                  expect(rect.right, lessThanOrEqualTo(width + 0.5));
                }

                for (final bar in find.byType(SmashBottomBar).evaluate()) {
                  final rect = tester.getRect(find.byWidget(bar.widget));
                  expect(rect.bottom, closeTo(c.height - keyboard, 0.5));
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
                      lessThanOrEqualTo(
                        c.height - (keyboard > 0 ? keyboard : inset) + 0.5,
                      ),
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
