import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/withdraw_result.dart';
import 'package:app/features/auth/page/login_page.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)로 본 내 정보: 로그아웃과 탈퇴 뒤의 흐름, 탭을 오간 뒤의 상태.
void main() {
  setUpAll(loadAppFonts);

  late FakeAuthNotifier auth;
  late FakeProfileDataSource data;

  Future<void> start(WidgetTester tester, {bool admin = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    auth = FakeAuthNotifier(
      initial: AuthState(
        user: admin ? galleryAdminWithGroup : galleryMemberWithGroup,
      ),
    );
    data = FakeProfileDataSource();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
          profileDataSourceProvider.overrideWithValue(data),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) =>
              MaterialApp.router(routerConfig: r.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^내 정보, ')));
    await tester.pumpAndSettle();
  }

  testWidgets('내 정보 탭이 열리고 큰 제목, 요약 카드가 보이며 하단 막대는 내 정보가 선택되어 있다', (
    tester,
  ) async {
    await start(tester);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(tabTitle(tester), '내 정보');
    expect(find.text('테스트'), findsOneWidget);
    final nav = tester.widget<SmashBottomNav>(find.byType(SmashBottomNav));
    expect(nav.selectedIndex, 2);
    final pill = tester.widget<DecoratedBox>(
      find.byKey(SmashBottomNav.highlightKey),
    );
    expect(
      (pill.decoration as BoxDecoration).color,
      const Color(0xFFE0DDFB),
      reason: '선택 알약은 연한 남보라',
    );
  });

  testWidgets('로그아웃을 확인하면 하단 탭이 사라지고 로그인 화면으로 간다', (tester) async {
    await start(tester);
    await tester.scrollUntilVisible(
      find.text('로그아웃'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '로그아웃'));
    await tester.pumpAndSettle();
    expect(auth.logoutCalls, 1);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
    expect(find.byType(SmashBottomNav), findsNothing);
  });

  testWidgets('로그아웃 확인에서 취소하면 내 정보에 그대로 있다', (tester) async {
    await start(tester);
    await tester.scrollUntilVisible(
      find.text('로그아웃'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '취소'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('탈퇴가 끝나면 로그인 정보를 정리하고 로그인 화면으로 간다 (임원도 같다)', (tester) async {
    await start(tester, admin: true);
    await tester.scrollUntilVisible(
      find.text('탈퇴하기'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // 떠 있는 탭 막대에 가리지 않게 끝까지 올린다
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('탈퇴하기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'my-pw');
    await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
    await tester.pumpAndSettle();
    expect(auth.withdrawCalls, ['my-pw']);
    expect(auth.clearSessionCalls, 1);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(SmashBottomNav), findsNothing);
  });

  testWidgets('탈퇴가 실패하면 내 정보에 머물고 로그인 정보가 남는다', (tester) async {
    await start(tester);
    auth.onWithdraw = (_) async => WithdrawResult.failed;
    await tester.scrollUntilVisible(
      find.text('탈퇴하기'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // 떠 있는 탭 막대에 가리지 않게 끝까지 올린다
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('탈퇴하기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'pw');
    await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
    await tester.pumpAndSettle();
    expect(auth.clearSessionCalls, 0);
    expect(auth.state.user, isNotNull);
    expect(
      find.text('탈퇴하지 못했어요. 잠시 후 다시 시도해 주세요.'),
      findsOneWidget,
      reason: '앱이 돌려준 문구를 그대로 보인다',
    );
  });

  testWidgets('다른 탭에 다녀와도 내 정보는 처음 상태로 다시 열리고 알림 설정을 다시 읽는다 (탭을 유지하지 않는다)', (
    tester,
  ) async {
    await start(tester);
    expect(data.loadCalls, 1);
    await tester.tap(find.bySemanticsLabel(RegExp('^홈, ')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^내 정보, ')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(data.loadCalls, 2);
  });

  testWidgets('오픈소스 라이선스 줄을 누르면 라이선스 화면이 열리고, 뒤로 가면 내 정보가 그대로이다 (탭 상태 유지)', (
    tester,
  ) async {
    await start(tester);
    await tester.scrollUntilVisible(
      find.text('오픈소스 라이선스'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('오픈소스 라이선스'));
    await tester.pumpAndSettle();
    final offsetBefore = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(offsetBefore, greaterThan(0));
    expect(data.loadCalls, 1);

    await tester.tap(find.text('오픈소스 라이선스'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LicensePage), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(LicensePage))).brightness,
      Brightness.light,
      reason: '라이트 테마로 열린다',
    );

    // 시스템 뒤로 가기 한 번 (닫히는 움직임이 끝나도록 프레임을 두 번 넘긴다)
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LicensePage), findsNothing);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byType(SmashBottomNav), findsOneWidget);
    expect(data.loadCalls, 1, reason: '돌아와도 알림 설정을 다시 읽지 않는다');
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      offsetBefore,
      reason: '스크롤 위치가 그대로이다',
    );
    final nav = tester.widget<SmashBottomNav>(find.byType(SmashBottomNav));
    expect(nav.selectedIndex, 2);
  });
}
