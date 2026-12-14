import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_activity_admin.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/activity_admin/activity_day_page.dart';
import 'package:app/features/activity_admin/activity_day_provider.dart';
import 'package:app/features/activity_admin/activity_photos_page.dart';
import 'package:app/features/activity_admin/activity_photos_provider.dart';
import 'package:app/features/activity_admin/attendance_page.dart';
import 'package:app/features/activity_admin/attendance_provider.dart';
import 'package:app/features/home/model/activity_admin_model.dart';
import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/model/activity_photo_model.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 확인 시트를 거쳐야만 서버 호출이 나가는지, 실제 라우터에서 운영 탭으로 들어가고 돌아오는지
void main() {
  setUpAll(loadPretendard);

  ActivitySummaryItem act(
    int id, {
    bool cancelled = false,
    String type = 'REGULAR',
  }) => ActivitySummaryItem(
    activityId: id,
    activityDate: '2026-12-10',
    groupLabel: id == 1 ? '목 1-3시' : '목 3-5시',
    activityType: type,
    isCancelled: cancelled,
    summary: ActivitySummary(
      regular: 5,
      carryover: 1,
      otherGroup: 0,
      freeAttend: 0,
      absent: 2,
    ),
  );

  ActivityDayState dayState(List<ActivitySummaryItem> items) =>
      ActivityDayState(
        phase: DayPhase.ready,
        selectedDate: DateTime(2026, 12, 10),
        serverToday: DateTime(2026, 12, 10),
        activities: items,
      );

  Future<FakeActivityDayNotifier> openDay(
    WidgetTester tester,
    List<ActivitySummaryItem> items, {
    double scale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeActivityDayNotifier(initial: dayState(items));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [activityDayProvider.overrideWith((r) => fake)],
        child: MaterialApp(home: const ActivityDayPage()),
      ),
    );
    await tester.pumpAndSettle();
    fake.calls.clear();
    return fake;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);

  group('활동 취소와 복구', () {
    testWidgets('활동 취소: 확인 시트가 영향을 알리고, 돌아가기와 닫기는 호출하지 않는다', (tester) async {
      final fake = await openDay(tester, [act(1)]);
      await tester.tap(button('활동 취소'));
      await tester.pumpAndSettle();
      expect(find.text('목 1-3시 활동을 취소할까요?'), findsOneWidget);
      expect(find.textContaining('이미 한 응답은 지워지지 않고 그대로 남아요'), findsOneWidget);
      expect(find.textContaining('알림은 가지 않아요'), findsOneWidget);
      expect(find.textContaining('언제든 복구할 수 있어요'), findsOneWidget);
      expect(fake.calls, isEmpty, reason: '확인 전에는 호출하지 않는다');
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await tester.tap(button('활동 취소'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
    });

    testWidgets('확인하면 isCancelled=true 한 번만 보낸다', (tester) async {
      final fake = await openDay(tester, [act(1), act(2)]);
      await tester.tap(button('활동 취소').first);
      await tester.pumpAndSettle();
      await tester.tap(button('활동 취소하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['cancel 1 true']);
    });

    testWidgets('취소된 활동에는 복구만 있고 확인 뒤 isCancelled=false', (tester) async {
      final fake = await openDay(tester, [act(1, cancelled: true)]);
      expect(find.text('취소됨'), findsOneWidget);
      expect(button('활동 취소'), findsNothing);
      expect(button('자유 활동으로 바꾸기'), findsNothing);
      expect(button('호차 배정'), findsNothing);
      await tester.tap(button('활동 복구'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(find.text('목 1-3시 활동을 복구할까요?'), findsOneWidget);
      await tester.tap(button('활동 복구하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['cancel 1 false']);
    });
  });

  group('유형 전환', () {
    testWidgets('정규 → 자유: 영향을 알리고 확인해야 activityType=FREE', (tester) async {
      final fake = await openDay(tester, [act(1)]);
      await tester.tap(button('자유 활동으로 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('정규 활동 수에서 빠져서 부원의 보장 횟수가 줄어요'),
        findsOneWidget,
      );
      expect(find.textContaining('이미 한 응답과 충족 횟수는 바뀌지 않아요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('자유 활동으로 바꾸기').last);
      await tester.pumpAndSettle();
      expect(fake.calls, ['type 1 FREE']);
    });

    testWidgets('자유 → 정규: 확인해야 activityType=REGULAR', (tester) async {
      final fake = await openDay(tester, [act(1, type: 'FREE')]);
      expect(find.text('자유 활동'), findsWidgets);
      await tester.tap(button('정규 활동으로 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('보장 횟수가 늘어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('정규 활동으로 바꾸기').last);
      await tester.pumpAndSettle();
      expect(fake.calls, ['type 1 REGULAR']);
    });
  });

  group('날짜 화면', () {
    testWidgets('활동이 없는 날과 아직 오지 않은 날의 안내가 다르다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final past = FakeActivityDayNotifier(
        initial: ActivityDayState(
          phase: DayPhase.ready,
          selectedDate: DateTime(2026, 12, 9),
          serverToday: DateTime(2026, 12, 10),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [activityDayProvider.overrideWith((r) => past)],
          child: MaterialApp(home: const ActivityDayPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('이 날은 활동이 없어요'), findsOneWidget);
    });

    testWidgets('오늘에는 "오늘" 배지가 있고 "오늘로" 단추는 없다', (tester) async {
      await openDay(tester, [act(1)]);
      expect(find.text('오늘'), findsWidgets);
      expect(button('오늘로'), findsNothing);
    });

    testWidgets('카드에는 호차 배정이 없다 (정규, 자유, 취소된 활동, 오늘과 다른 날)', (tester) async {
      final items = [act(1), act(2, type: 'FREE'), act(3, cancelled: true)];
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final today in [true, false]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              activityDayProvider.overrideWith(
                (r) => FakeActivityDayNotifier(
                  initial: ActivityDayState(
                    phase: DayPhase.ready,
                    selectedDate: DateTime(2026, 12, 10),
                    serverToday: DateTime(2026, today ? 12 : 11, 10),
                    activities: items,
                  ),
                ),
              ),
            ],
            child: UniqueKeyed(
              child: MaterialApp(home: const ActivityDayPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.widgetWithText(SmashButton, '참여 현황'), findsNWidgets(3));
        expect(button('호차 배정'), findsNothing);
        expect(find.textContaining('호차'), findsNothing);
        expect(find.byIcon(Icons.local_taxi_outlined), findsNothing);
      }
    });

    testWidgets('하루 뒤 단추는 그 날짜로 불러온다', (tester) async {
      final fake = await openDay(tester, [act(1)]);
      await tester.tap(find.bySemanticsLabel('하루 뒤'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load 12/11']);
    });
  });

  group('활동 사진', () {
    ActivityPhotoInfo ph(int id) => ActivityPhotoInfo(
      id: id,
      url: 'https://x.test/$id.jpg',
      uploadedBy: '임원',
      createdAt: '2026-12-10T15:00',
    );

    testWidgets('크게 보기에서 지우기: 확인 시트를 거쳐야 호출한다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeActivityPhotosNotifier(
        1,
        initial: ActivityPhotosState(
          phase: PhotosPhase.ready,
          photos: [ph(1), ph(2)],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activityPhotosProvider.overrideWith((r, id) => fake),
            photoBytesLoaderProvider.overrideWithValue(
              (url) => Future.error('no image'),
            ),
          ],
          child: MaterialApp(
            home: const ActivityPhotoViewerPage(
              activityId: 1,
              initialPhotoId: 2,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(button('이 사진 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('이 사진을 지울까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsOneWidget);
      expect(find.textContaining('임원만 볼 수 있어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await tester.tap(button('이 사진 지우기'));
      await tester.pumpAndSettle();
      await tester.tap(button('사진 지우기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['delete 2']);
    });

    testWidgets('사진 목록은 임원 전용임을 알리고, 사진이 없으면 안내와 올리기 단추', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeActivityPhotosNotifier(
        1,
        initial: const ActivityPhotosState(phase: PhotosPhase.ready),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activityPhotosProvider.overrideWith((r, id) => fake),
            photoPickerProvider.overrideWithValue(
              () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
            ),
          ],
          child: MaterialApp(
            home: const ActivityPhotosPage(
              activityId: 1,
              activityTitle: '12월 10일 목 1-3시',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('아직 사진이 없어요'), findsOneWidget);
      expect(find.textContaining('임원만 볼 수 있어요'), findsOneWidget);
      fake.calls.clear();
      await tester.tap(button('사진 올리기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['upload 2']);
    });

    testWidgets('사진 권한이 없으면 안내하고 올리지 않는다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeActivityPhotosNotifier(
        1,
        initial: const ActivityPhotosState(phase: PhotosPhase.ready),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activityPhotosProvider.overrideWith((r, id) => fake),
            photoPickerProvider.overrideWithValue(
              () async => throw PlatformException(code: 'photo_access_denied'),
            ),
          ],
          child: MaterialApp(
            home: const ActivityPhotosPage(activityId: 1, activityTitle: 'x'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      fake.calls.clear();
      await tester.tap(button('사진 올리기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('사진 접근 권한이 없어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
    });
  });

  group('실제 라우터', () {
    testWidgets('운영 탭 → 날짜별 활동 관리 → 뒤로, 운영 탭 → 출석 현황 → 뒤로', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final day = FakeActivityDayNotifier(initial: dayState([act(1)]));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (r) => FakeAuthNotifier(
                initial: AuthState(user: galleryAdminWithGroup),
              ),
            ),
            activityProvider.overrideWith((r) => FakeActivityNotifier()),
            pollProvider.overrideWith((r) => FakePollNotifier()),
            activityDayProvider.overrideWith((r) => day),
            attendanceViewProvider.overrideWith(
              (r) => FakeAttendanceNotifier(
                AttendanceViewState(
                  year: 2026,
                  month: 12,
                  groups: const Section(status: LoadStatus.ready, data: []),
                ),
              ),
            ),
          ],
          child: Consumer(
            builder: (context, r, _) =>
                MaterialApp.router(routerConfig: r.watch(routerProvider)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(SmashMenuTile, '날짜별 활동 관리'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityDayPage), findsOneWidget);
      expect(find.text('목 1-3시'), findsWidgets);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityDayPage), findsNothing);
      expect(find.widgetWithText(SmashMenuTile, '날짜별 활동 관리'), findsOneWidget);

      final att = find.widgetWithText(SmashMenuTile, '출석 현황');
      await tester.scrollUntilVisible(
        att,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(att);
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceStatusPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceStatusPage), findsNothing);
    });
  });
}

/// 같은 테스트에서 화면을 다시 띄울 때 상태를 새로 시작하게 하는 겉싸개
class UniqueKeyed extends StatelessWidget {
  const UniqueKeyed({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: UniqueKey(), child: child);
}
