import 'package:app/features/availability/availability_remote.dart';
import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:app/features/home/widget/home_poll_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)로 로그인한 사용자가 홈에 들어갔을 때의 모습.
/// 화면 갤러리의 가짜 라우터가 아니라 앱이 쓰는 라우터로 본다.
void main() {
  setUpAll(loadPretendard);

  Future<void> start(
    WidgetTester tester, {
    required AuthState auth,
    required FakeActivityNotifier activities,
    PollState polls = const PollState(),
  }) async {
    tester.view.physicalSize = const Size(360, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => FakeAuthNotifier(initial: auth)),
          availabilityRemoteProvider.overrideWithValue(FakeAvailabilityRemote()),
          activityProvider.overrideWith((r) => activities),
          pollProvider.overrideWith((r) => FakePollNotifier(polls)),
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

  FakeActivityNotifier twoActivities() => FakeActivityNotifier(
    activities: [
      galleryActivity(
        id: 2,
        group: '수 3-5시',
        mine: false,
        buttons: const ['CARRYOVER', 'OTHER_GROUP'],
      ),
      galleryActivity(id: 1, group: '수 1-3시'),
    ],
  );

  PollState threePolls() => PollState(
    polls: [
      galleryPoll(id: 1, title: '가장 오래된 투표', createdAt: '2026-11-20T10:00:00'),
      galleryPoll(id: 2, title: '두 번째 투표', createdAt: '2026-11-24T09:00:00'),
      galleryPoll(id: 3, title: '가장 새 투표', createdAt: '2026-11-25T18:00:00'),
    ],
  );

  testWidgets('로그인한 부원이 /home에 들어가면 홈이 열리고 활동은 시간대 순, 투표는 최신 2개와 더 보기다', (
    tester,
  ) async {
    await start(
      tester,
      auth: AuthState(user: galleryMemberWithGroup),
      activities: twoActivities(),
      polls: threePolls(),
    );
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(HomeActivityCard), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('수 1-3시 정규활동')).dy,
      lessThan(tester.getTopLeft(find.text('수 3-5시 정규활동')).dy),
    );
    expect(find.text('내 조'), findsOneWidget);
    expect(find.byType(HomePollCard), findsNWidgets(2));
    expect(find.text('더 보기'), findsOneWidget);
    expect(find.text('가장 오래된 투표'), findsNothing);
    // 탭은 부원 3개
    final nav = tester.widget<SmashBottomNav>(find.byType(SmashBottomNav));
    expect(nav.destinations.map((d) => d.label).toList(), ['홈', '일정', '내 정보']);
  });

  testWidgets('임원의 홈도 같은 구성이고 탭만 4개다 (임원 전용 카드는 없다)', (tester) async {
    await start(
      tester,
      auth: AuthState(user: galleryAdminWithGroup),
      activities: twoActivities(),
      polls: threePolls(),
    );
    expect(find.byType(HomeActivityCard), findsNWidgets(2));
    expect(find.byType(HomePollCard), findsNWidgets(2));
    expect(find.text('더 보기'), findsOneWidget);
    final nav = tester.widget<SmashBottomNav>(find.byType(SmashBottomNav));
    expect(nav.destinations.map((d) => d.label).toList(), [
      '홈',
      '일정',
      '운영',
      '내 정보',
    ]);
  });

  testWidgets('조가 없는 부원: 안내 카드가 맨 위에 있고 이월 버튼은 없다', (tester) async {
    await start(
      tester,
      auth: AuthState(user: FakeAuthNotifier.fakeUser),
      activities: FakeActivityNotifier(
        activities: [
          galleryActivity(
            id: 2,
            group: '수 3-5시',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    );
    expect(find.text('가능 요일을 내 주세요'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('가능 요일을 내 주세요')).dy,
      lessThan(tester.getTopLeft(find.text('수 3-5시 정규활동')).dy),
    );
    expect(find.text('이월'), findsNothing);
    expect(find.text('타조참'), findsOneWidget);
  });
}
