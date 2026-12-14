import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/participation_sheet_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 참여 현황 시트 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다.
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  test('갤러리 상태 개수와 이름 규칙', () {
    final labels = participationSheetScreenEntry.states.map((s) => s.label);
    expect(labels.toSet().length, labels.length);
    expect(
      participationSheetScreenEntry.states.last.label,
      startsWith('직접 눌러 보기'),
    );
    for (final needle in [
      '임원 기본',
      '이동 방법 미선택',
      '미응답 칸을 누름',
      '불참 칸을 눌러',
      '참여 칸을 눌러',
      '부원 시점',
      '미응답 계산 실패',
      '응답 없음',
      '16명 이상 긴 목록',
      '긴 이름',
      '호차 배정이 있음',
      '호차 배정이 없음',
      '호차 정보를 못 받음',
      '지난 활동',
      '불러오는 중',
      '불러오지 못함',
      '404',
    ]) {
      expect(
        participationSheetScreenEntry.states.where(
          (s) => s.label.contains(needle),
        ),
        isNotEmpty,
        reason: needle,
      );
    }
  });

  for (final state in participationSheetScreenEntry.states) {
    final animates = state.label.contains('불러오는 중');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        final c = ScreenConditions(width: width, textScale: scale);
        testWidgets('${state.label} | $c', (tester) async {
          await pumpScreen(
            tester,
            participationSheetScreenEntry,
            state,
            conditions: c,
            settle: false,
          );
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          if (!animates) await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(SmashSheetFrame), findsOneWidget);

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
            expect(rect.height, greaterThanOrEqualTo(43.5));
            expect(rect.left, greaterThanOrEqualTo(-0.5));
            expect(rect.right, lessThanOrEqualTo(width + 0.5));
          }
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
          expect(surface.top, greaterThanOrEqualTo(-0.5));
          // 호차 배정 단추는 목록이 길어도 시트 안 아래에 붙어서 늘 보인다 (다시 시도는 목록 안이라 글자가 크면 스크롤로 닿는다)
          for (final b
              in find
                  .byWidgetPredicate(
                    (w) => w is SmashButton && w.label.startsWith('호차 배정'),
                  )
                  .evaluate()) {
            final rect = tester.getRect(find.byWidget(b.widget));
            expect(rect.bottom, lessThanOrEqualTo(surface.bottom + 0.5));
            expect(rect.top, greaterThanOrEqualTo(surface.top - 0.5));
          }
        });
      }
    }
  }
}
