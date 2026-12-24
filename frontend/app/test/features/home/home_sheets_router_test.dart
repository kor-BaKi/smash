import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:app/features/home/model/carryover_candidate_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)로 본 홈: 이월 시트(두 단계)와 이동 방법 시트, 호차 영역이 카드와 이어지는 흐름.
void main() {
  setUpAll(loadPretendard);

  late FakeActivityNotifier fake;

  final group1 = TransportGroupInfo(
    groupId: 1,
    groupNumber: 2,
    members: [
      TransportMemberInfo(userId: 1, name: '테스트'),
      TransportMemberInfo(userId: 5, name: '김하늘'),
    ],
  );

  Future<void> start(
    WidgetTester tester, {
    required FakeActivityNotifier activities,
    UserInfo? user,
    List<TransportGroupInfo> groups = const [],
  }) async {
    fake = activities;
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => fake),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(groups),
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

  Finder button(String label) => find.bySemanticsLabel(RegExp('^$label, '));
  Finder text(String t) => find.text(t);

  final candidates = [
    CarryoverCandidate(
      targetActivityId: 7,
      date: '2026-11-19',
      status: 'PAST_ABSENT',
    ),
    CarryoverCandidate(
      targetActivityId: 9,
      date: '2026-11-30',
      status: 'FUTURE',
    ),
  ];

  FakeActivityNotifier carryoverFake({String? travelAfter}) =>
      FakeActivityNotifier(
        activities: [
          galleryActivity(
            group: '수 1-3시',
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
        candidates: candidates,
        onParticipate: (self, id, type, target) async {
          self.setActivities([
            galleryActivity(group: '수 1-3시', response: type),
          ]);
          return null;
        },
        onTravel: (self, id, travelType) async {
          self.setActivities([
            galleryActivity(
              group: '수 1-3시',
              response: 'CARRYOVER',
              travel: travelType,
            ),
          ]);
          return null;
        },
      );

  testWidgets('이월 후보를 고르고 확정하면 카드가 "이월로 응답했어요"로 바뀌고 이어서 이동 방법 시트가 뜬다', (
    tester,
  ) async {
    await start(tester, activities: carryoverFake());
    await tester.tap(button('이월'));
    await tester.pumpAndSettle();
    expect(text('이월할 날짜를 골라 주세요'), findsOneWidget);
    expect(text('수 1-3시'), findsWidgets);

    await tester.tap(text('11월 19일 (목)'));
    await tester.pumpAndSettle();
    expect(fake.participateCalls, isEmpty, reason: '고르기만으로는 확정하지 않는다');
    await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
    await tester.pumpAndSettle();

    expect(fake.participateCalls, [(1, 'CARRYOVER', 7)]);
    expect(text('이월할 날짜를 골라 주세요'), findsNothing, reason: '이월 시트는 닫혔다');
    expect(text('이월로 응답했어요'), findsOneWidget, reason: '카드의 응답 표시');
    expect(text('이동 방법을 골라 주세요'), findsOneWidget, reason: '이어서 이동 방법을 묻는다');

    await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, [(1, 'TOGETHER')]);
    expect(text('이동 방법을 골라 주세요'), findsNothing);
    expect(text('같이 가요'), findsOneWidget, reason: '카드의 이동 방법 줄이 갱신된다');
  });

  testWidgets('이월 화면은 그 활동이 든 보장 기간으로 설명한다 (회차 안이면 날짜 범위, 회차가 없으면 같은 달)', (
    tester,
  ) async {
    await start(tester, activities: carryoverFake());
    fake.period = roundPeriod(
      DateTime(2026, 11, 9),
      DateTime(2026, 12, 11),
      5,
      1,
    ).period;
    await tester.tap(button('이월'));
    await tester.pumpAndSettle();
    expect(text('11월 9일 ~ 12월 11일 안에서 보충할 수 있어요'), findsOneWidget);
    expect(find.textContaining('같은 달'), findsNothing);
    await tester.tap(find.bySemanticsLabel('닫기'));
    await tester.pumpAndSettle();

    fake.period = monthPeriod(2026, 11, 4, 1).period;
    await tester.tap(button('이월'));
    await tester.pumpAndSettle();
    expect(text('같은 달 안에서 보충할 수 있어요'), findsOneWidget);
  });

  testWidgets('이월 후보를 고르기만 하고 닫으면 서버를 부르지 않고 카드도 그대로이며 이동 방법을 묻지 않는다', (
    tester,
  ) async {
    await start(tester, activities: carryoverFake());
    await tester.tap(button('이월'));
    await tester.pumpAndSettle();
    await tester.tap(text('11월 30일 (월)'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('닫기'));
    await tester.pumpAndSettle();
    expect(fake.participateCalls, isEmpty);
    expect(find.text('이월로 응답했어요'), findsNothing);
    expect(find.text('이동 방법을 골라 주세요'), findsNothing);
    expect(button('이월'), findsOneWidget, reason: '카드는 응답 전 그대로');
  });

  testWidgets('이월 확정이 실패하면 이동 방법을 묻지 않고 시트가 남는다', (tester) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [
          galleryActivity(buttons: const ['CARRYOVER', 'OTHER_GROUP']),
        ],
        candidates: candidates,
        onParticipate: (self, id, type, target) async =>
            const ActivityFailure(message: '지금은 응답할 수 없어요.'),
      ),
    );
    await tester.tap(button('이월'));
    await tester.pumpAndSettle();
    await tester.tap(text('11월 19일 (목)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
    await tester.pumpAndSettle();
    expect(find.text('이동 방법을 골라 주세요'), findsNothing);
    expect(text('이월할 날짜를 골라 주세요'), findsOneWidget);
    expect(find.text('지금은 응답할 수 없어요.'), findsOneWidget);
  });

  testWidgets('조가 없는 부원에게는 이월 버튼이 없다 (서버가 버튼을 줘도 숨긴다)', (tester) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [
          galleryActivity(
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
      user: UserInfo(
        id: 1,
        name: '테스트',
        role: 'MEMBER',
        studentNo: '3',
        groupId: null,
      ),
    );
    expect(button('이월'), findsNothing);
    expect(find.widgetWithText(SmashButton, '타조참'), findsOneWidget);
    expect(find.widgetWithText(SmashButton, '이월'), findsNothing);
  });

  testWidgets('이동 방법 "바꾸기"는 시트를 열어 정한 값을 표시하고, 고르면 카드가 바뀐다', (tester) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [galleryActivity(response: 'REGULAR', travel: 'TOGETHER')],
        onTravel: (self, id, travelType) async {
          self.setActivities([
            galleryActivity(response: 'REGULAR', travel: travelType),
          ]);
          return null;
        },
      ),
    );
    await tester.tap(text('바꾸기'));
    await tester.pumpAndSettle();
    expect(text('이동 방법을 골라 주세요'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget, reason: '지금 정한 값 표시');
    await tester.tap(find.widgetWithText(SmashButton, '따로 가요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, [(1, 'ALONE')]);
    expect(text('따로 가요'), findsOneWidget);
  });

  testWidgets('"나중에 정할게요"로 닫으면 이동 방법은 비어 있고 카드의 "정하기"로 다시 열 수 있다', (
    tester,
  ) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [galleryActivity()],
        onParticipate: (self, id, type, target) async {
          self.setActivities([galleryActivity(response: 'REGULAR')]);
          return null;
        },
      ),
    );
    await tester.tap(button('참여'));
    await tester.pumpAndSettle();
    expect(text('이동 방법을 골라 주세요'), findsOneWidget);
    await tester.tap(find.widgetWithText(SmashButton, '나중에 정할게요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, isEmpty);
    expect(text('아직 정하지 않았어요'), findsOneWidget);
    await tester.tap(text('정하기'));
    await tester.pumpAndSettle();
    expect(text('이동 방법을 골라 주세요'), findsOneWidget);
  });

  testWidgets('응답한 카드 아래에 호차 영역이 나온다: 배정됨은 N호차와 정산 버튼, 응답 전에는 없다', (
    tester,
  ) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [galleryActivity(response: 'REGULAR', travel: 'TOGETHER')],
      ),
      groups: [group1],
    );
    expect(text('2호차'), findsOneWidget);
    expect(text('택시비 정산'), findsOneWidget);
  });

  testWidgets('응답 전 카드에는 호차 영역이 없다', (tester) async {
    await start(
      tester,
      activities: FakeActivityNotifier(activities: [galleryActivity()]),
      groups: [group1],
    );
    expect(text('2호차'), findsNothing);
    expect(text('호차 배정을 기다리고 있어요'), findsNothing);
  });

  testWidgets('호차 배정 전에는 대기 안내가 나온다', (tester) async {
    await start(
      tester,
      activities: FakeActivityNotifier(
        activities: [galleryActivity(response: 'REGULAR', travel: 'TOGETHER')],
      ),
    );
    expect(text('호차 배정을 기다리고 있어요'), findsOneWidget);
  });
}
