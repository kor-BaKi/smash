import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)로 본 운영 탭: 임원에게만 보이고, 타일은 10개이며 큰 제목 "운영"이다.
void main() {
  setUpAll(loadPretendard);

  late FakeAuthNotifier auth;

  Future<void> start(WidgetTester tester, AuthState initial) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    auth = FakeAuthNotifier(initial: initial);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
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
  }

  List<String> navLabels(WidgetTester tester) => tester
      .widget<SmashBottomNav>(find.byType(SmashBottomNav))
      .destinations
      .map((d) => d.label)
      .toList();

  testWidgets('일반 부원: 운영 탭이 하단 막대에 없고 운영 화면도 어디에도 없다', (tester) async {
    await start(tester, AuthState(user: galleryMemberWithGroup));
    expect(find.byType(HomePage), findsOneWidget);
    expect(navLabels(tester), ['홈', '일정', '내 정보']);
    expect(find.text('운영'), findsNothing);
    expect(find.byType(AdminMenuPage), findsNothing);
    expect(find.byType(SmashMenuTile), findsNothing);
  });

  testWidgets('임원: 운영 탭이 있고 누르면 큰 제목 "운영"과 타일 10개(5묶음)가 보인다', (tester) async {
    await start(tester, AuthState(user: galleryAdminWithGroup));
    expect(navLabels(tester), ['홈', '일정', '운영', '내 정보']);
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
    expect(find.byType(AdminMenuPage), findsOneWidget);
    expect(tabTitle(tester), '운영');
    // 긴 목록은 필요한 만큼만 만들어지므로 끝까지 내리며 모두 만난다
    final seen = <String>{};
    final titles = <String>{};
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    for (var i = 0; i < 12; i++) {
      for (final e in find.byType(SmashSectionHeader).evaluate()) {
        titles.add((e.widget as SmashSectionHeader).title);
      }
      for (final e in find.byType(SmashMenuTile).evaluate()) {
        seen.add((e.widget as SmashMenuTile).title);
      }
      scrollable.position.jumpTo(scrollable.position.pixels + 200);
      await tester.pumpAndSettle();
    }
    expect(titles, adminMenuSections.map((s) => s.title).toSet());
    expect(seen.length, 10);
    expect(
      seen,
      adminMenuSections.expand((s) => s.items).map((i) => i.label).toSet(),
    );
  });

  testWidgets('임원이 부원으로 바뀌면 운영 탭이 사라진다 (권한 규칙은 실시간으로 따른다)', (tester) async {
    await start(tester, AuthState(user: galleryAdminWithGroup));
    expect(navLabels(tester), contains('운영'));
    auth.setUser(galleryMemberWithGroup);
    await tester.pumpAndSettle();
    expect(navLabels(tester), ['홈', '일정', '내 정보']);
  });
}
