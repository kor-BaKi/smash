import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/schedule_tab.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 진짜 홈 셸의 네 탭에서 큰 제목이 스크롤에 따라 작은 상단 바 제목으로 바뀐다. 옛 화면(일정, 내 정보)은 위에서 접힌다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  Future<void> open(
    WidgetTester tester,
    HomeTab tab, {
    Size size = const Size(360, 640),
    int activities = 6,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [
                for (var i = 1; i <= activities; i++)
                  galleryActivity(id: i, group: '월 13:30 조 $i'),
              ],
            ),
          ),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          participationProvider.overrideWith(
            (r) => FakeParticipationNotifier(
              monthBuilder: (m) => ParticipationMonth(
                items: const [],
                summary: MonthSummary(
                  year: m.year,
                  month: m.month,
                  guaranteedCount: 4,
                  participatedCount: 0,
                ),
              ),
            ),
          ),
          calendarEventsProvider.overrideWith(
            (r) => FakeCalendarEventsNotifier(monthBuilder: (_) => const []),
          ),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('ko', 'KR'),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: const EdgeInsets.only(top: 24)),
            child: app!,
          ),
          home: HomePage(initialTab: tab),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder bar() => find.byKey(SmashLargeTitlePage.barKey);
  bool collapsed(WidgetTester tester) =>
      tester
          .widget<AnimatedOpacity>(
            find.descendant(of: bar(), matching: find.byType(AnimatedOpacity)),
          )
          .opacity ==
      1;
  Finder big(String title) => find.descendant(
    of: find.byType(SmashLargeTitle),
    matching: find.text(title),
  );

  testWidgets('홈: 인사말이 큰 제목이고, 올리면 상단 바에 "홈"이 보인다', (tester) async {
    await open(tester, HomeTab.home);
    expect(find.byType(SmashLargeTitle), findsNothing);
    final greeting = find.textContaining('안녕하세요');
    expect(greeting, findsOneWidget);
    expect(collapsed(tester), isFalse);
    expect(tester.getRect(greeting).top, greaterThan(24 + 44));
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isTrue);
    expect(
      find.descendant(of: bar(), matching: find.text('홈')),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
  });

  testWidgets('홈: 활동이 없어 내용이 짧으면 인사말이 계속 큰 제목이다', (tester) async {
    await open(tester, HomeTab.home, activities: 0, size: const Size(390, 844));
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
    expect(find.textContaining('안녕하세요'), findsOneWidget);
  });

  testWidgets('홈: 인사말은 제목(heading)으로 읽힌다', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, HomeTab.home);
    expect(
      tester
          .getSemantics(find.textContaining('안녕하세요'))
          .flagsCollection
          .isHeader,
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('운영: 큰 제목이 올라가면 상단 바에 "운영"이 보인다', (tester) async {
    await open(tester, HomeTab.admin);
    expect(big('운영'), findsOneWidget);
    expect(collapsed(tester), isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isTrue);
  });

  testWidgets('일정(달력): 낮은 화면에서 세로 스크롤을 내리면 제목이 접히고 전환은 남으며, 올리면 펼쳐진다', (
    tester,
  ) async {
    await open(tester, HomeTab.schedule);
    expect(big('일정'), findsOneWidget);
    final scroll = find.byType(ListView);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(100), reason: '낮은 화면의 달력');
    await tester.drag(scroll, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isTrue);
    expect(find.byType(SmashSegmentedControl<ScheduleView>), findsOneWidget);
    await tester.drag(scroll, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('일정: 접힌 채 투표로 바꾸면 제목이 다시 펼쳐진다', (tester) async {
    await open(tester, HomeTab.schedule);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isTrue);
    await tester.tap(find.bySemanticsLabel(RegExp('^투표')).first);
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
    expect(big('일정'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing, reason: '투표는 새 화면이라 옛 앱바가 없다');
  });

  testWidgets('내 정보: 큰 제목은 하나뿐이고, 내리면 작은 상단 바 제목으로 접힌다', (tester) async {
    await open(tester, HomeTab.profile);
    expect(big('내 정보'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
  });

  testWidgets('탭을 바꾸면 새 탭의 제목은 펼쳐진 상태로 시작한다', (tester) async {
    await open(tester, HomeTab.admin);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^홈, ')));
    await tester.pumpAndSettle();
    expect(collapsed(tester), isFalse);
  });
}
