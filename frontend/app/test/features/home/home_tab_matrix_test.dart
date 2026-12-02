import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 홈 탭(S3b-1)의 갤러리 상태를 기기 폭 320/360/390 × 글자 1.0/1.3/2.0 × 키보드(없음/올라옴) 행렬로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 화면 제목 "홈"(큰 제목은 인사말), 새 디자인 글자는 폭 안, 카드와 버튼은 폭 안이고 터치 높이를 지킴,
/// 키보드가 없을 때만 탭 막대가 보임, 목록은 끝까지 스크롤된다.
void main() {
  setUpAll(loadPretendard);

  final states = homeTabScreenEntry.states;

  test('행렬이 검증하는 상태가 계획한 20가지다', () {
    expect(states.map((s) => s.label), [
      '응답 전 (마감 전, 참여 / 불참)',
      '응답함 (참여, 이동 방법 정하지 않음, 호차 배정 대기)',
      '응답함 (참여, 같이 가요)',
      '응답함 (불참: 이동 방법 없음)',
      '마감, 응답함 (다시 선택 없음)',
      '마감, 응답 안 함',
      '자유활동 (참여 / 불참)',
      '이월해서 쓴 날 (이월 / 타조참만)',
      '응답 중 (버튼이 잠김)',
      '내 조 활동 + 다른 조 활동 2개 (접힘)',
      '내 조 활동 없음 + 다른 조 활동 (펼쳐서 보임)',
      '오늘은 활동이 없어요',
      '처음 불러오는 중',
      '처음 불러오기 실패',
      '새로고침 실패 (보이던 활동은 그대로)',
      '조 미배정 부원 (안내 + 다른 조 활동)',
      '조 미배정 임원 (운영 탭 안내)',
      '임원 홈 (조 있음)',
      '진행 중인 투표 (옛 디자인 카드가 아래에 이어짐)',
      '긴 이름과 긴 조 이름 (큰 글자에서 줄바꿈)',
    ]);
    expect(states.length, 20);
  });

  for (final state in states) {
    for (final width in ScreenConditions.widths) {
      for (final scale in ScreenConditions.textScales) {
        for (final keyboard in [0.0, ScreenConditions.keyboardUp]) {
          final c = ScreenConditions(
            width: width,
            textScale: scale,
            keyboardHeight: keyboard,
          );
          testWidgets('${state.label} | $c', (tester) async {
            await pumpScreen(
              tester,
              homeTabScreenEntry,
              state,
              conditions: c,
              // 처음 불러오는 중의 자리 표시는 계속 움직인다
              settle: !state.label.contains('처음 불러오는 중'),
            );

            // 화면 제목은 "홈"이고 셸 앱바는 없다. 큰 제목 자리는 인사말이다
            expect(find.byType(SmashAppBar), findsNothing);
            expect(find.byType(SmashLargeTitle), findsNothing);
            expect(
              tabTitle(tester),
              '홈',
            );

            // 탭 막대는 키보드가 없을 때만
            expect(
              find.byType(SmashBottomNav),
              keyboard > 0 ? findsNothing : findsOneWidget,
            );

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

            // 카드는 폭 안, 버튼은 폭 안이고 눌릴 만큼 높다
            for (final element in find.byType(HomeActivityCard).evaluate()) {
              final r = tester.getRect(find.byWidget(element.widget));
              expect(r.left, greaterThanOrEqualTo(-0.5));
              expect(r.right, lessThanOrEqualTo(width + 0.5));
            }
            for (final element in find.byType(SmashButton).evaluate()) {
              final r = tester.getRect(find.byWidget(element.widget));
              expect(r.right, lessThanOrEqualTo(width + 0.5));
              expect(r.height, greaterThanOrEqualTo(48));
              expect(r.width, greaterThanOrEqualTo(48));
            }

            // 목록은 끝까지 스크롤되고 그동안 오류가 없다
            final list = find.byType(Scrollable);
            if (list.evaluate().isNotEmpty) {
              await tester.drag(list.first, const Offset(0, -3000));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  }
}
