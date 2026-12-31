import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/profile_tab_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 내 정보 탭(S6)의 갤러리 상태를 기기 폭 320/360/390 × 글자 1.0/1.3/2.0 × 키보드(없음/올라옴)로 검증한다.
///
/// 칸마다: 오류(넘침) 없음, 새 디자인 글자는 폭 안, 눌리는 것은 높이 48 이상, 화면 상태는 끝까지 스크롤하면 탈퇴 줄과 앱 버전이
/// 하단 막대(키보드가 올라오면 키보드) 위에서 끝남, 하단 막대는 키보드가 없을 때만 보임,
/// 대화상자 상태는 대화상자가 폭 안에 있고 키보드 위에서 끝나며 버튼이 높이 48 이상이고 눌러지는 위치에 있음.
void main() {
  setUpAll(loadAppFonts);

  final states = profileTabScreenEntry.states;

  test('행렬이 검증하는 상태가 계획한 21가지다', () {
    expect(states.map((s) => s.label), [
      '부원 (내 조 이름이 보임)',
      '부원 (조 이름을 받는 중: 조 배정됨)',
      '부원 (조 이름을 받지 못함: 조 배정됨)',
      '부원 (조 미배정)',
      '임원 (조 있음)',
      '긴 이름',
      '값이 없는 필드 (학번이 비어 있고 앱 버전을 못 읽음)',
      '알림 설정을 불러오는 중 (오래 걸림)',
      '알림 설정 불러오기 실패 (안내와 다시 시도)',
      '알림 설정 일부가 꺼져 있음',
      '비밀번호 변경 시트 (입력 전)',
      '비밀번호 변경 시트 (새 비밀번호가 서로 다름: 오류 문구)',
      '비밀번호 변경 시트 (새 비밀번호가 규칙에 안 맞음: 규칙 문구)',
      '비밀번호 변경 시트 (현재 비밀번호가 틀림: 입력창 아래 문구)',
      '비밀번호 변경 시트 (연결 끊김: 이유와 남은 입력)',
      '비밀번호 변경 시트 (처리하는 중: 닫을 수 없음)',
      '오픈소스 라이선스 화면',
      '탈퇴 확인 시트 (위험 행동, 비밀번호 입력)',
      '탈퇴 확인 시트 (비밀번호가 틀림: 오류 문구)',
      '탈퇴 확인 시트 (마지막 임원: 이유)',
      '직접 눌러 보기 (알림 켜고 끄기, 비밀번호 변경, 로그아웃, 탈퇴)',
    ]);
  });

  for (final state in states) {
    final isDialog = state.label.contains('시트');
    final isLicense = state.label.contains('라이선스');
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
              profileTabScreenEntry,
              state,
              conditions: c,
              // 불러오는 중의 자리 표시는 계속 움직인다
              settle:
                  !state.label.contains('불러오는 중') &&
                  !state.label.contains('처리하는 중'),
            );
            // 대화상자가 열릴 시간
            if (state.label.contains('처리하는 중')) {
              // 버튼의 표시가 계속 돈다
              for (var i = 0; i < 5; i++) {
                await tester.pump(const Duration(milliseconds: 200));
              }
            } else if (isDialog) {
              await tester.pumpAndSettle();
            }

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

            // 하단 막대는 키보드가 없을 때만 보인다 (라이선스 화면은 막대 위로 덮어서 열리므로 막대가 보이지 않는다)
            if (!isLicense) {
              expect(
                find.byType(SmashBottomNav),
                keyboard > 0 ? findsNothing : findsOneWidget,
              );
            }

            final viewBottom = c.height - keyboard;

            if (isDialog) {
              // 시트의 흰 면(Material)이다
              final sheet = tester.getRect(
                find
                    .descendant(
                      of: find.byType(SmashSheetFrame),
                      matching: find.byType(Material),
                    )
                    .first,
              );
              expect(sheet.left, greaterThanOrEqualTo(-0.5));
              expect(sheet.right, lessThanOrEqualTo(width + 0.5));
              expect(
                sheet.top,
                greaterThanOrEqualTo(-0.5),
                reason: '시트가 화면 위로 넘치지 않는다',
              );
              expect(
                sheet.bottom,
                lessThanOrEqualTo(viewBottom + 0.5),
                reason: '시트는 키보드 위에서 끝난다',
              );
              // 입력과 버튼은 시트 안에서 스크롤로 모두 닿고 높이 48 이상이다
              final buttons = find.descendant(
                of: find.byType(SmashSheetFrame),
                matching: find.byType(SmashButton),
              );
              expect(buttons, findsNWidgets(2));
              for (final e in buttons.evaluate()) {
                await tester.ensureVisible(find.byWidget(e.widget));
                await tester.pump();
                final rect = tester.getRect(find.byWidget(e.widget));
                expect(rect.height, greaterThanOrEqualTo(48));
                expect(rect.right, lessThanOrEqualTo(width + 0.5));
                expect(rect.bottom, lessThanOrEqualTo(viewBottom + 0.5));
                expect(rect.top, greaterThanOrEqualTo(-0.5));
              }
            } else if (isLicense) {
              // 라이선스 화면: 오류 없이 열리고 라이트 테마(밝은 바탕)로 보인다
              expect(find.byType(LicensePage), findsOneWidget);
              expect(
                Theme.of(tester.element(find.byType(LicensePage))).brightness,
                Brightness.light,
              );
            } else {
              // 끝까지 스크롤하면 탈퇴 줄과 앱 버전이 막대 또는 키보드 위에서 끝난다
              final scrollable = tester.state<ScrollableState>(
                find.byType(Scrollable).first,
              );
              final position = scrollable.position;
              for (var i = 0; i < 6; i++) {
                position.jumpTo(position.maxScrollExtent);
                await tester.pump(const Duration(milliseconds: 50));
              }
              final limit = keyboard > 0
                  ? viewBottom
                  : tester.getRect(find.byType(SmashBottomNav)).top;
              final withdraw = find.ancestor(
                of: find.text('탈퇴하기'),
                matching: find.byType(SmashPanel),
              );
              expect(
                tester.getRect(withdraw).bottom,
                lessThanOrEqualTo(limit + 0.5),
              );
              if (find.textContaining('버전').evaluate().isNotEmpty) {
                expect(
                  tester.getRect(find.textContaining('버전')).bottom,
                  lessThanOrEqualTo(limit + 0.5),
                  reason: '앱 버전은 맨 아래에 있고 가려지지 않는다',
                );
              }
              // 눌리는 것은 모두 48 이상
              for (final e in find.byType(SmashListRow).evaluate()) {
                expect(
                  tester.getSize(find.byWidget(e.widget)).height,
                  greaterThanOrEqualTo(48),
                );
              }
              expect(tester.getSize(withdraw).height, greaterThanOrEqualTo(48));
            }
          });
        }
      }
    }
  }
}
