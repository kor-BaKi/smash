import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/my_dues_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 회비 카드와 회비 내역의 갤러리 상태 전부(시트 포함)를
/// 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다 (시트는 키보드가 올라온 경우도).
Future<void> main() async {
  await initializeDateFormatting('ko_KR', null);
  setUpAll(loadPretendard);

  final cases = <(ScreenEntry, ScreenState)>[
    for (final s in myDuesCardScreenEntry.states) (myDuesCardScreenEntry, s),
    for (final s in myDuesHistoryScreenEntry.states)
      (myDuesHistoryScreenEntry, s),
  ];

  test('검사할 상태가 계획대로 있다 (카드 13개, 내역 5개)', () {
    expect(myDuesCardScreenEntry.states.length, 13);
    expect(myDuesHistoryScreenEntry.states.length, 5);
    for (final e in [myDuesCardScreenEntry, myDuesHistoryScreenEntry]) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  test('갤러리와 화면 문구에 실제처럼 보이는 계좌번호가 없다 (가짜 값만)', () {
    // 가짜 계좌번호는 0으로만 이루어진 값이다
    final realLike = RegExp(r'\d{2,}-\d{2,}-\d{2,}');
    for (final e in [myDuesCardScreenEntry, myDuesHistoryScreenEntry]) {
      expect(realLike.hasMatch(e.description), isFalse);
    }
  });

  for (final (entry, state) in cases) {
    final animates = state.label.contains('불러오는 중');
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
            testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
              await pumpScreen(
                tester,
                entry,
                state,
                conditions: c,
                settle: false,
              );
              for (var i = 0; i < 10; i++) {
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
            });
          }
        }
      }
    }
  }
}
