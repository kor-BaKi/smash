import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/settlement_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 택시 정산 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0 × 키보드(없음/올라옴)로 검증한다.
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 48 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  test('갤러리 상태 개수와 이름 규칙', () {
    expect(settlementScreenEntry.states.length, 24);
    expect(settlementScreenEntry.states.map((s) => s.label).toSet().length, 24);
    expect(settlementScreenEntry.states.last.label, startsWith('직접 눌러 보기'));
    for (final needle in [
      '빈 입력',
      '입력 중',
      '나누어떨어지지 않는',
      '입력 오류',
      '등록 확인 시트',
      '등록 중',
      '결제자: 확인 0명',
      '일부 확인',
      '모두 확인',
      '확인 요청 중',
      '정산 삭제 확인',
      '탑승자: 결제자가 확인하기 전',
      '탑승자: 확인됨',
      '계좌 정보 없음',
      '403',
      '호차를 찾을 수 없음',
      '네트워크',
      '409',
      '불러오는 중',
    ]) {
      expect(
        settlementScreenEntry.states.where((s) => s.label.contains(needle)),
        isNotEmpty,
        reason: needle,
      );
    }
  });

  for (final state in settlementScreenEntry.states) {
    final animates =
        state.label.contains('불러오는 중') ||
        state.label.contains('등록 중') ||
        state.label.contains('확인 요청 중');
    final dialog =
        state.label.contains('나가려 하면') ||
        state.label.contains('삭제 확인') ||
        state.label.contains('확인 시트');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final keyboard in [
          0.0,
          // 입력이 없는 삭제 확인과 나가기 확인(키보드를 먼저 내린다)은 키보드가 올라온 채로 뜨지 않는다
          if (!state.label.contains('나가려 하면') &&
              !state.label.contains('삭제 확인') &&
              // 입력칸이 없는 화면에서는 키보드가 올라오지 않는다
              !state.label.contains('토스를 열 수 없음'))
            ScreenConditions.keyboardUp,
        ]) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
            keyboardHeight: keyboard,
          );
          testWidgets('${state.label} | $c', (tester) async {
            await pumpScreen(
              tester,
              settlementScreenEntry,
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
              expect(rect.height, greaterThanOrEqualTo(47.5));
              expect(rect.left, greaterThanOrEqualTo(-0.5));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }

            if (dialog && find.byType(SmashSheetFrame).evaluate().isNotEmpty) {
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
              expect(
                surface.bottom,
                lessThanOrEqualTo(c.height - keyboard + 0.5),
              );
            }
          });
        }
      }
    }
  }
}
