import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/invite_code_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 가입코드 갤러리의 모든 상태(시트 포함)를 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다.
/// 상태마다: 오류(넘침) 없음, 글자는 화면 폭 안이고 잘리지 않는다(8글자 코드는 줄바꿈), 누르는 것은 높이 44 이상이고 폭 안
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entry = inviteCodeScreenEntry;

  test('갤러리 상태 이름은 겹치지 않는다', () {
    final labels = entry.states.map((s) => s.label);
    expect(labels.toSet().length, labels.length);
  });

  for (final state in entry.states) {
    final animates =
        state.label.contains('불러오는 중') || state.label.contains('저장 중');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final inset in ScreenConditions.bottomInsets) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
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
