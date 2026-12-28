import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_sheets_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 홈 시트와 호차(S3b-2)의 갤러리 상태를 기기 폭 320/360/390 × 글자 1.0/2.0 × 키보드 없음으로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 새 디자인 글자는 폭 안, 시트는 폭 안에서 화면 위로 넘치지 않고 아래에서 끝나며 시트 안의
/// 버튼과 선택 줄은 높이 48 이상이고 스크롤로 닿는다, 호차 영역은 이름과 버튼이 폭 안에 있고 정산 버튼이 높이 48 이상이다.
void main() {
  setUpAll(loadPretendard);

  final states = homeSheetsScreenEntry.states;

  test('행렬이 검증하는 상태가 계획한 27가지다', () {
    expect(states.map((s) => s.label), [
      '이월 시트: 후보 불러오는 중',
      '이월 시트: 후보 하나',
      '이월 시트: 두 묶음 (앞으로 있을 활동과 참여하지 못한 활동)',
      '이월 시트: 앞으로 있을 활동만 (다른 묶음 제목은 숨김)',
      '이월 시트: 회차 안 (활동 기간의 날짜 범위로 설명)',
      '이월 시트: 후보 없음',
      '이월 시트: 회차 안에서 후보 없음',
      '이월 시트: 활동 기간이 바뀌어 거절됨 (이유 안내)',
      '이월 시트: 불러오기 실패 (다시 시도)',
      '이월 시트: 후보 선택됨 (이월하기가 눌러짐)',
      '이월 시트: 예정 날짜를 고름 (미리 쓰는 날이라는 안내)',
      '이월 시트: 예정 날짜 확정 실패 (안내 둘이 함께 보임)',
      '이월 시트: 확정 중 (버튼과 선택 줄 잠김)',
      '이월 시트: 확정 실패 (시트 안에 안내)',
      '이월 시트: 후보가 많음 (큰 글자와 좁은 폭은 조건 바꾸기로)',
      '이동 방법 시트: 선택 전',
      '이동 방법 시트: 이미 정함 (같이 가요)',
      '이동 방법 시트: 요청 중 (눌린 버튼에 처리 중 표시)',
      '이동 방법 시트: 실패 (시트 안에 안내)',
      '호차: 배정 대기 (시계 아이콘)',
      '호차: 배정됨 (여러 명, 택시비 정산 버튼)',
      '호차: 배정됨 (구성원 1명)',
      '호차: 배정됨 (긴 이름은 잘리지 않고 줄바꿈)',
      '호차: 이름이 같은 사람 (구분 이름이 붙음)',
      '호차: 불러오는 중',
      '호차: 불러오기 실패 (다시 시도)',
      '직접 눌러 보기 (가짜 서버: 이월과 이동 방법)',
    ]);
  });

  for (final state in states) {
    final isSheet = state.label.contains('시트:');
    final animates =
        state.label.contains('불러오는 중') ||
        state.label.contains('확정 중') ||
        state.label.contains('요청 중');
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        final c = ScreenConditions(width: width, textScale: scale);
        testWidgets('${state.label} | $c', (tester) async {
          await pumpScreen(
            tester,
            homeSheetsScreenEntry,
            state,
            conditions: c,
            settle: false,
          );
          // 시트가 열리고 자리가 잡힐 시간 (움직이는 표시가 있어도 짧게만 기다린다)
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          if (!animates) await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          // 새 디자인 글자는 폭 안에 있다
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

          if (isSheet) {
            final frame = find.byType(SmashSheetFrame);
            expect(frame, findsOneWidget);
            final surface = tester.getRect(
              find.descendant(of: frame, matching: find.byType(Material)).first,
            );
            expect(surface.left, greaterThanOrEqualTo(-0.5));
            expect(surface.right, lessThanOrEqualTo(width + 0.5));
            expect(
              surface.top,
              greaterThanOrEqualTo(-0.5),
              reason: '시트가 화면 위로 넘치지 않는다',
            );
            expect(surface.bottom, lessThanOrEqualTo(c.height + 0.5));
            // 시트 안의 누르는 것(버튼, 선택 줄)은 높이 48 이상이고 스크롤로 닿는다
            final pressables = find.descendant(
              of: frame,
              matching: find.byType(SmashPressable),
            );
            for (final e in pressables.evaluate()) {
              await tester.ensureVisible(find.byWidget(e.widget));
              await tester.pump();
              final rect = tester.getRect(find.byWidget(e.widget));
              expect(rect.height, greaterThanOrEqualTo(48));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
              expect(rect.left, greaterThanOrEqualTo(-0.5));
            }
          } else if (state.label.startsWith('호차')) {
            // 호차 영역을 화면 안으로 가져와 폭을 확인한다
            final anchor = find.byIcon(
              state.label.contains('대기')
                  ? Icons.schedule
                  : Icons.directions_car,
            );
            if (anchor.evaluate().isNotEmpty) {
              await tester.ensureVisible(anchor.first);
              await tester.pump();
            }
            if (state.label.contains('택시비 정산') ||
                state.label.contains('긴 이름') ||
                state.label.contains('구성원 1명')) {
              final settle = find.widgetWithText(SmashButton, '택시비 정산');
              await tester.ensureVisible(settle);
              await tester.pump();
              final rect = tester.getRect(settle);
              expect(rect.height, greaterThanOrEqualTo(48));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }
            for (final name in ['아주아주긴이름을가진부원입니다정말로길어요']) {
              if (find.text(name).evaluate().isEmpty) continue;
              final rect = tester.getRect(find.text(name));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }
          }
        });
      }
    }
  }
}
