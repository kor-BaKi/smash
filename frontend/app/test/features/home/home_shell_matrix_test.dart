import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_shell_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';
import '../../support/text_lines.dart';

/// 홈 셸 상태 5가지를 기기 폭 320/360/390 × 글자 1.0/1.3/2.0 × 키보드(없음/올라옴) 행렬로 검증한다.
///
/// 칸마다: 오류(오버플로) 없음, 탭 막대는 키보드가 없을 때만 보이고 라벨이 한 줄이며 폭 안에 있고 내용과 겹치지 않음,
/// 화면 제목(큰 제목)이 폭 안에 있고 제목 영역에 뒤로 가기나 프로필 버튼 같은 버튼이 없음, 옛 화면 흉내의 자기 앱바는 많아야 하나(투표),
/// 운영 탭은 14개 항목이 모두 스크롤로 닿음, 일정 탭은 달력만 있음, 홈 탭은 투표 아이콘과 인사말, 내 정보 탭은 옛 설정 흉내가 보이고 뒤로 가기가 없음.
void main() {
  setUpAll(loadPretendard);

  final states = homeShellScreenEntry.states.take(5).toList();
  test('행렬이 검증하는 상태 5가지가 계획한 것이다', () {
    expect(states.map((s) => s.label), [
      '부원 홈 탭 (탭 3개, 조 미배정 안내, 활동 없음)',
      '부원 일정 탭: 달력',
      '임원 홈 탭 (탭 4개)',
      '임원 운영 탭 (14개 항목)',
      '내 정보 탭 (옛 설정 화면 흉내)',
    ]);
  });

  const expectedTabs = {
    '부원 홈 탭 (탭 3개, 조 미배정 안내, 활동 없음)': ['홈', '일정', '내 정보'],
    '부원 일정 탭: 달력': ['홈', '일정', '내 정보'],
    '임원 홈 탭 (탭 4개)': ['홈', '일정', '운영', '내 정보'],
    '임원 운영 탭 (14개 항목)': ['홈', '일정', '운영', '내 정보'],
    '내 정보 탭 (옛 설정 화면 흉내)': ['홈', '일정', '운영', '내 정보'],
  };

  const shellTitle = {
    '부원 홈 탭 (탭 3개, 조 미배정 안내, 활동 없음)': '홈',
    '부원 일정 탭: 달력': '일정',
    '임원 홈 탭 (탭 4개)': '홈',
    '임원 운영 탭 (14개 항목)': '운영',
    '내 정보 탭 (옛 설정 화면 흉내)': '내 정보',
  };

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
            {
              await pumpScreen(
                tester,
                homeShellScreenEntry,
                state,
                conditions: c,
              );

              // 제목: 탭 화면의 큰 제목 하나. 셸 앱바도, 옛 앱바도 없다 (일정 탭 안쪽이 모두 새 화면이 되었다)
              final appBarFinder = find.byType(SmashLargeTitlePage);
              expect(appBarFinder, findsOneWidget);
              expect(tabTitle(tester), shellTitle[state.label]);
              expect(find.byType(SmashAppBar), findsNothing);
              final oldAppBars = find.byType(AppBar).evaluate().length;
              expect(oldAppBars, 0, reason: '옛 앱바가 없다');
              // 큰 제목(홈은 인사말)은 상단 바 아래에 있고 폭 안에 있다. 일정과 내 정보(접는 방식)는
              // 키보드가 올라오고 글자가 아주 커서 자리가 모자라면 큰 제목 대신 상단 바에 작은 제목을 보인다
              final big = state.label.contains('홈 탭')
                  ? find.textContaining('안녕하세요')
                  : find.descendant(
                      of: find.byType(SmashLargeTitle),
                      matching: find.text(shellTitle[state.label]!),
                    );
              final collapsing =
                  state.label.contains('일정') || state.label.contains('내 정보');
              if (collapsing && big.evaluate().isEmpty) {
                expect(keyboard, greaterThan(0), reason: '키보드 없이는 접지 않는다');
                expect(scale, 2.0, reason: '글자가 아주 클 때만 접는다');
                final small = find.descendant(
                  of: find.byKey(SmashLargeTitlePage.barKey),
                  matching: find.text(shellTitle[state.label]!),
                );
                expect(small, findsOneWidget);
                expect(
                  tester
                      .widget<AnimatedOpacity>(
                        find.ancestor(
                          of: small,
                          matching: find.byType(AnimatedOpacity),
                        ),
                      )
                      .opacity,
                  1,
                );
              } else {
                final heading = tester.getRect(big.first);
                expect(
                  heading.top,
                  greaterThanOrEqualTo(
                    ScreenConditions.safeTop + SmashLargeTitlePage.barHeight,
                  ),
                );
                expect(heading.left, greaterThanOrEqualTo(-0.5));
                expect(heading.right, lessThanOrEqualTo(width + 0.5));
              }

              // 제목 영역에는 버튼이 없다 (뒤로 가기도, 프로필 버튼도): 내 정보는 하단 탭이고 첫 화면이라 뒤로 가기가 없다
              // (제목 영역 = 위 바와 큰 제목. 일정 탭 달력의 이전, 다음 달 버튼은 내용 안에 있으므로 제외한다)
              for (final titleArea in [
                find.byKey(SmashLargeTitlePage.barKey),
                find.byType(SmashLargeTitle),
              ]) {
                expect(
                  find.descendant(
                    of: titleArea,
                    matching: find.byType(SmashIconButton),
                  ),
                  findsNothing,
                );
              }
              expect(
                find.descendant(
                  of: appBarFinder,
                  matching: find.byType(SmashAvatar),
                ),
                findsNothing,
                reason: '프로필 버튼(이름 첫 글자 원)이 없다',
              );
              expect(find.bySemanticsLabel('뒤로'), findsNothing);
              // 내 정보 탭: 옛 설정 흉내가 보인다
              if (state.label.contains('내 정보 탭')) {
                expect(find.text('부원으로 바꾸기'), findsOneWidget);
              }

              // 일정 탭: 달력만 있고 투표 전환이 없다
              if (state.label.contains('일정')) {
                expect(find.byType(SmashCalendar), findsOneWidget);
                expect(
                  find.byWidgetPredicate((w) => w is SmashSegmentedControl),
                  findsNothing,
                );
              }

              // 홈 탭: 날짜 줄 오른쪽 끝에 투표 아이콘 단추가 있고 누르는 영역은 44 이상이다.
              // 인사말은 낱말 중간에서 끊기지 않는다
              if (state.label.contains('홈 탭')) {
                final icon = find.byIcon(Icons.how_to_vote_outlined);
                final button = tester.getRect(
                  find.ancestor(
                    of: icon,
                    matching: find.byType(SmashIconButton),
                  ),
                );
                expect(button.width, greaterThanOrEqualTo(44));
                expect(button.height, greaterThanOrEqualTo(44));
                expect(button.right, lessThanOrEqualTo(width + 0.5));
                expect(tester.getRect(icon).right, closeTo(width - 16, 0.5));
                final date = tester.getRect(find.textContaining('요일').first);
                expect(date.right, lessThanOrEqualTo(button.left + 0.5));
                expect(date.center.dy, closeTo(button.center.dy, 0.5));
                expect(
                  midWordBreaks(tester, find.textContaining('안녕하세요')),
                  0,
                  reason: '인사말이 글자 단위로 끊긴다',
                );
              }

              final tabs = expectedTabs[state.label]!;
              double bodyBottom =
                  c.height -
                  (keyboard > 0 ? keyboard : ScreenConditions.safeBottom);

              if (keyboard > 0) {
                expect(
                  find.byType(SmashBottomNav),
                  findsNothing,
                  reason: '키보드가 올라오면 탭 막대를 숨긴다',
                );
              } else {
                final navFinder = find.byType(SmashBottomNav);
                expect(navFinder, findsOneWidget);
                final navRect = tester.getRect(navFinder);
                expect(navRect.left, greaterThanOrEqualTo(-0.5));
                expect(navRect.right, lessThanOrEqualTo(width + 0.5));
                expect(
                  navRect.bottom,
                  closeTo(c.height, 0.5),
                  reason: '화면 맨 아래에 붙는다',
                );
                bodyBottom = navRect.top;

                final nav = tester.widget<SmashBottomNav>(navFinder);
                expect(nav.destinations.map((d) => d.label).toList(), tabs);
                // 라벨은 한 줄이고 폭 안에 있다 (글자 확대는 1.3배까지만 따라간다)
                final applied = scale > 1.3 ? 1.3 : scale;
                for (final label in tabs) {
                  final p = find
                      .descendant(
                        of: navFinder,
                        matching: find.byType(RichText),
                      )
                      .evaluate()
                      .map((e) => e.renderObject)
                      .whereType<RenderParagraph>()
                      .firstWhere(
                        (p) =>
                            p.text.toPlainText().replaceAll('⁠', '') == label,
                      );
                  expect(
                    (p.size.height / (13 * 1.2 * applied)).round(),
                    1,
                    reason: '$label 한 줄',
                  );
                  final left = p.localToGlobal(Offset.zero).dx;
                  expect(left, greaterThanOrEqualTo(-0.5), reason: label);
                  expect(
                    left + p.size.width,
                    lessThanOrEqualTo(width + 0.5),
                    reason: label,
                  );
                }
                // 탭 칸은 조작 크기 이상이다
                for (final item
                    in find
                        .descendant(
                          of: navFinder,
                          matching: find.byType(SmashPressable),
                        )
                        .evaluate()) {
                  final size = tester.getSize(find.byWidget(item.widget));
                  expect(size.width, greaterThanOrEqualTo(48));
                  expect(size.height, greaterThanOrEqualTo(48));
                }
              }

              // 운영 탭: 항목 10개가 모두 스크롤로 닿고 보이는 영역(상태 표시줄 아래, 탭 막대/키보드 위) 안에 들어온다
              if (state.label.contains('운영 탭')) {
                final labels = adminMenuSections
                    .expand((s) => s.items)
                    .map((i) => i.label)
                    .toList();
                expect(labels.length, 14);
                for (final label in labels) {
                  // 목록이 화면보다 길어서 아직 만들어지지 않은 줄은 스크롤해서 만든 뒤 찾는다 (위에서 아래 순서로 본다)
                  await tester.scrollUntilVisible(
                    find.text(label),
                    120,
                    scrollable: find.byType(Scrollable).first,
                  );
                  await tester.ensureVisible(find.text(label));
                  await tester.pump();
                  final rect = tester.getRect(find.text(label));
                  expect(
                    rect.top,
                    greaterThanOrEqualTo(
                      ScreenConditions.safeTop +
                          SmashLargeTitlePage.barHeight -
                          0.5,
                    ),
                    reason: label,
                  );
                  expect(
                    rect.bottom,
                    lessThanOrEqualTo(bodyBottom + 0.5),
                    reason: label,
                  );
                  expect(
                    rect.right,
                    lessThanOrEqualTo(width + 0.5),
                    reason: label,
                  );
                }
                // 끌어서 스크롤된다
                final scrollable = tester.state<ScrollableState>(
                  find.byType(Scrollable).first,
                );
                scrollable.position.jumpTo(0);
                await tester.pump();
                await tester.drag(
                  find.byType(ListView).first,
                  const Offset(0, -100),
                );
                await tester.pump();
                expect(scrollable.position.pixels, greaterThan(0));
              }

              // 글자가 폭을 넘지 않는다 (옛 화면 흉내의 글자는 옛 디자인이라 제외하고, 새 디자인 글자만)
              for (final element in find.byType(RichText).evaluate()) {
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

              expect(tester.takeException(), isNull);
            }
          });
        }
      }
    }
  }
}
