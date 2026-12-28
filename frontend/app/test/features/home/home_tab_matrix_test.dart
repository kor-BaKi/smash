import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 홈 탭(D4)의 갤러리 상태를 기기 폭 320/360/390 × 글자 1.0/1.3/2.0 × 키보드(없음/올라옴) 행렬로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 화면 제목 "홈"(큰 제목은 인사말), 새 디자인 글자는 폭 안, 카드와 버튼은 폭 안이고 터치 높이를 지킴,
/// 키보드가 없을 때만 탭 막대가 보임, 목록은 끝까지 스크롤된다.
void main() {
  setUpAll(loadPretendard);

  final states = homeTabScreenEntry.states;

  test('행렬이 검증하는 상태가 계획한 41가지다', () {
    expect(states.map((s) => s.label), [
      '활동 1개, 응답 전 (마감 전, 참여 / 불참)',
      '활동 2개 (내 조 1-3시 + 다른 조 3-5시, 서버는 거꾸로 줌)',
      '활동 2개 (다른 조 1-3시 + 내 조 3-5시: 내 조가 아래)',
      '응답함: 참여 (이동 방법 정하지 않음, 호차 배정 대기)',
      '응답함: 참여 (같이 가요)',
      '응답함: 참여, 호차 배정됨 (임시로 새 모양만 입힌 호차 영역)',
      '응답함: 불참 (이동 방법 없음)',
      '응답함: 이월',
      '응답함: 이월 (앞으로 있을 날을 미리 씀)',
      '응답함: 타조참 (다른 조 활동)',
      '자유활동 (참여 / 불참)',
      '자유활동 응답함 (자유활동 참여)',
      '이월해서 쓴 날 (이월 / 타조참만)',
      '응답 중 (버튼이 잠김)',
      '마감 후, 응답함 (다시 선택 없음)',
      '마감 후, 불참으로 응답함',
      '마감 후, 응답 못 함 (응답 시간이 지났어요)',
      '조 미배정 부원 (안내 + 다른 조 활동 2개, 이월 버튼 없음)',
      '조 미배정 임원 (안내 + 가능 요일 제출하기)',
      '투표 0개 (활동만)',
      '투표 1개, 투표 전',
      '투표 1개, 투표함 (결과와 내 선택, 익명)',
      '투표 2개 (최신순)',
      '투표 3개 (최신 2개와 더 보기)',
      '활동 1개 + 투표 1개 + 회비 카드 (투표 아래)',
      '활동 없음 + 회비 카드 2개 (1차와 기한 지남)',
      '활동 2개 + 투표 3개 (시간대 순 카드, 투표 최신 2개와 더 보기)',
      '투표 영역 불러오는 중 (활동 카드는 그대로)',
      '투표 영역 불러오기 실패 (안내와 다시 시도, 활동 카드는 그대로)',
      '투표 새로고침 실패 (보이던 투표는 그대로)',
      '임원 홈 (조 있음, 활동 2개와 투표)',
      '임원 홈: 다음 회비 기간을 정하지 않음 (곧 끝남)',
      '임원 홈: 다음 회비 기간을 정하지 않음 (이미 끝남)',
      '오늘은 활동이 없어요',
      '오늘은 활동이 없어요: 방학 (다음 학기 3월 2일)',
      '오늘은 활동이 없어요: 방학 (다음 학기 미정)',
      '오늘은 활동이 없어요: 학기 정보를 못 받음 (지금 문구)',
      '처음 불러오는 중 (오래 걸림)',
      '처음 불러오기 실패',
      '새로고침 실패 (보이던 활동은 그대로)',
      '긴 이름과 긴 조 이름, 긴 투표 이름 (큰 글자에서 줄바꿈)',
    ]);
    expect(states.length, 41);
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
              settle: !state.label.contains('불러오는 중'),
            );

            // 화면 제목은 "홈"이고 셸 앱바는 없다. 큰 제목 자리는 인사말이다
            expect(find.byType(SmashAppBar), findsNothing);
            expect(find.byType(SmashLargeTitle), findsNothing);
            expect(tabTitle(tester), '홈');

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
