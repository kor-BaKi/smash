import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/real_app.dart';
import '../../support/screen_pump.dart';

/// Android 뒤로 가기: 홈이 아닌 탭 → 홈 탭 → 앱 나가기. 쌓인 화면, 시트, 확인 창은 하나씩 먼저 닫힌다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  /// 앱을 나간 횟수
  late int exits;

  Future<void> open(WidgetTester tester, UserInfo user) async {
    exits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await RealApp.start(tester, user: user, size: const Size(390, 1600));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$label, ')));
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  final home = find.byType(HomeTabView);

  for (final (role, user, tabs) in [
    ('부원', galleryMemberWithGroup, ['일정', '내 정보']),
    ('임원', galleryAdminWithGroup, ['일정', '운영', '내 정보']),
  ]) {
    group(role, () {
      for (final tab in tabs) {
        testWidgets('$tab 탭에서 뒤로 → 홈 탭 → 한 번 더 누르면 앱을 나간다', (tester) async {
          await open(tester, user);
          await goTab(tester, tab);
          expect(home, findsNothing);
          await back(tester);
          expect(home, findsOneWidget);
          expect(exits, 0);
          await back(tester);
          expect(exits, 1);
        });
      }

      testWidgets('여러 탭을 돌아다녀도 뒤로 한 번이면 홈이다 (지나온 탭을 되짚지 않는다)', (tester) async {
        await open(tester, user);
        for (final tab in tabs) {
          await goTab(tester, tab);
        }
        await back(tester);
        expect(home, findsOneWidget);
        expect(exits, 0);
      });

      testWidgets('확인 창은 확인 창만, 탭 위에 쌓인 화면은 그 화면만 닫힌다', (tester) async {
        await open(tester, user);
        await goTab(tester, '내 정보');
        await tester.tap(find.text('로그아웃'));
        await tester.pumpAndSettle();
        await back(tester);
        expect(find.text('로그아웃 할까요?'), findsNothing);
        expect(find.byType(ProfilePage), findsOneWidget);

        await tester.tap(find.text('비밀번호 변경'));
        await tester.pumpAndSettle();
        await back(tester);
        expect(find.byType(SmashSheetFrame), findsNothing);
        expect(find.byType(ProfilePage), findsOneWidget);

        await tester.tap(find.text('오픈소스 라이선스'));
        await tester.pumpAndSettle();
        expect(find.byType(LicensePage), findsOneWidget);
        await back(tester);
        expect(find.byType(LicensePage), findsNothing);
        expect(find.byType(ProfilePage), findsOneWidget);
        expect(exits, 0);

        await back(tester);
        expect(home, findsOneWidget);
      });
    });
  }

  testWidgets('임원: 운영 → 투표 관리 → 작성 중인 투표 만들기에서 확인이 그대로 뜨고, 하나씩 돌아온다', (
    tester,
  ) async {
    await open(tester, galleryAdminWithGroup);
    await goTab(tester, '운영');
    await tester.tap(find.text('투표 관리'));
    await tester.pumpAndSettle();
    await tester.tap(button('투표 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'MT 날짜');
    await tester.pump();

    await back(tester);
    expect(find.text('나갈까요?'), findsOneWidget);
    await back(tester);
    expect(find.text('나갈까요?'), findsNothing);
    expect(find.text('MT 날짜'), findsOneWidget, reason: '확인 창만 닫힌다');

    await back(tester);
    await tester.tap(button('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollCreatePage), findsNothing);
    expect(find.byType(PollListView), findsOneWidget);
    await back(tester);
    expect(find.byType(AdminMenuPage), findsOneWidget);
    await back(tester);
    expect(home, findsOneWidget);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
  });

  testWidgets('로그인 화면에서는 전처럼 바로 앱을 나간다', (tester) async {
    exits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits++;
        return null;
      },
    );
    await RealApp.start(tester, loggedIn: false);
    await back(tester);
    expect(exits, 1);
  });
}
