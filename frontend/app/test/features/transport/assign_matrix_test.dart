import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/transport_assign_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 호차 배정 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다
/// (입력칸이 없는 화면이라 키보드는 올라오지 않는다).
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  test('갤러리 상태 개수와 이름 규칙', () {
    final labels = transportAssignScreenEntry.states.map((s) => s.label);
    expect(labels.toSet().length, labels.length, reason: '이름 중복 없음');
    expect(
      transportAssignScreenEntry.states.last.label,
      startsWith('직접 눌러 보기'),
    );
    for (final needle in [
      '후보 16명 기본',
      '일부 배정 중',
      '모든 호차가 가득 참',
      '호차 4명 초과 시도',
      '배정 안 된 사람이 남은 저장 확인',
      '저장 중',
      '저장 실패',
      '정산이 있어서 막힘',
      '응답이 바뀐 사람과 탈퇴한 회원',
      '서버의 배정이 다른 곳에서 바뀜',
      '이동 방법을 아직 고르지 않은 사람',
      '후보가 없음',
      '전체 초기화 확인',
      '오늘 활동 없음',
      '불러오는 중',
      '불러오지 못함',
      '활동을 찾을 수 없음',
      '오늘 활동이 둘',
      '"나"',
    ]) {
      expect(
        transportAssignScreenEntry.states.where(
          (s) => s.label.contains(needle),
        ),
        isNotEmpty,
        reason: needle,
      );
    }
  });

  for (final state in transportAssignScreenEntry.states) {
    final animates =
        state.label.contains('불러오는 중') || state.label.contains('저장 중');
    final overlay =
        state.label.contains('확인') && !state.label.contains('활동을 찾을 수 없음') ||
        state.label.contains('정산이 있어서 막힘');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        final c = ScreenConditions(width: width, textScale: scale);
        testWidgets('${state.label} | $c', (tester) async {
          await pumpScreen(
            tester,
            transportAssignScreenEntry,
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
            // 호차 안의 사람 칩은 44, 나머지는 48 이상이다
            expect(rect.height, greaterThanOrEqualTo(43.5));
            expect(rect.left, greaterThanOrEqualTo(-0.5));
            expect(rect.right, lessThanOrEqualTo(width + 0.5));
          }

          if (overlay && find.byType(SmashSheetFrame).evaluate().isNotEmpty) {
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
        });
      }
    }
  }
}
