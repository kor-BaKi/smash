import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/poll_screen_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 투표 화면 갤러리(목록, 상세, 결과 시트, 만들기)의 모든 상태를 기기 폭 320/360/390 × 글자 1.0/2.0 × 키보드(없음/올라옴)로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 새 디자인 글자는 폭 안, 누르는 것은 높이 48 이상이고 폭 안,
/// 시트는 폭 안에서 화면 위로 넘치지 않고 키보드 위에서 끝남, 만들기 화면은 키보드가 올라와도 등록 버튼이 키보드 위에 닿는다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <(String, ScreenEntry, int)>[
    ('목록', pollListScreenEntry, 9),
    ('상세', pollDetailScreenEntry, 23),
    ('결과', pollResultScreenEntry, 9),
    ('투표자', pollVotersScreenEntry, 6),
    ('만들기', pollCreateScreenEntry, 10),
  ];

  test('행렬이 검증하는 상태 개수가 계획과 같다', () {
    for (final (name, entry, count) in entries) {
      expect(entry.states.length, count, reason: name);
    }
  });

  for (final (name, entry, _) in entries) {
    for (final state in entry.states) {
      final animates =
          state.label.contains('불러오는 중') ||
          state.label.contains('처리 중') ||
          state.label.contains('바꾸는 중') ||
          state.label.contains('등록 중');
      final isSheet = name == '결과' || name == '투표자';
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          // 확인 대화상자는 키보드가 올라올 일이 없다: 입력이 없거나, 나가기 확인은 키보드를 먼저 내린다 (키보드 칸은 건너뛴다)
          for (final keyboard in [
            0.0,
            if (!state.label.contains('투표 종료 확인') &&
                !state.label.contains('나가려 하면'))
              ScreenConditions.keyboardUp,
          ]) {
            final c = ScreenConditions(
              width: width,
              textScale: scale,
              keyboardHeight: keyboard,
            );
            testWidgets('$name | ${state.label} | $c', (tester) async {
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

              final viewBottom = c.height - keyboard;
              if (isSheet &&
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
                expect(surface.top, greaterThanOrEqualTo(-0.5));
                expect(surface.bottom, lessThanOrEqualTo(viewBottom + 0.5));
              }

              // 누르는 것: 높이 48 이상, 폭 안 (화면에 만들어진 것만)
              for (final e in find.byType(SmashPressable).evaluate()) {
                final f = find.byWidget(e.widget);
                final rect = tester.getRect(f);
                expect(
                  rect.height,
                  greaterThanOrEqualTo(47.5),
                  reason: '${e.widget}',
                );
                // 투표자 시트의 선택지 칩은 가로로 스크롤되므로 화면 밖으로 이어질 수 있다 (높이만 확인한다)
                if (name != '투표자') {
                  expect(rect.left, greaterThanOrEqualTo(-0.5));
                  expect(rect.right, lessThanOrEqualTo(width + 0.5));
                }
              }

              // 만들기: 키보드가 올라와도 등록 버튼이 스크롤로 키보드 위에 닿는다
              if (name == '만들기' && !state.label.contains('나가려 하면')) {
                final submit = find.widgetWithText(SmashButton, '등록');
                await tester.scrollUntilVisible(
                  submit,
                  300,
                  scrollable: find.byType(Scrollable).first,
                );
                await tester.pump();
                final rect = tester.getRect(submit);
                expect(rect.bottom, lessThanOrEqualTo(viewBottom + 0.5));
                expect(rect.height, greaterThanOrEqualTo(47.5));
              }
            });
          }
        }
      }
    }
  }
}
