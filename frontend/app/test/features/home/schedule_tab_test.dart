import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 일정 탭: 달력만 보인다. 투표 목록은 홈의 투표 아이콘과 운영 탭의 "투표 관리"로 간다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    // 서버는 가짜로 실패한다 (화면이 실패 상태로 뜬다)
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  final today = DateTime(2026, 12, 9);

  Future<void> open(WidgetTester tester, UserInfo user) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeAuthNotifier(initial: AuthState(user: user));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => fake),
          scheduleClockProvider.overrideWithValue(() => today),
          participationProvider.overrideWith(
            (r) => FakeParticipationNotifier(
              monthBuilder: (m) => ParticipationMonth(
                items: const [],
                periods: [monthPeriod(m.year, m.month, 4, 1)],
              ),
            ),
          ),
          calendarEventsProvider.overrideWith(
            (r) => FakeCalendarEventsNotifier(monthBuilder: (_) => const []),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('ko', 'KR'),
          home: const HomePage(initialTab: HomeTab.schedule),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final member = FakeAuthNotifier.fakeUser;
  final admin = FakeAuthNotifier.fakeAdmin;

  for (final (role, user) in [('부원', member), ('임원', admin)]) {
    testWidgets('$role: 달력만 있다 (투표 전환, 투표 목록, 투표 만들기, 옛 틀이 없다)', (
      tester,
    ) async {
      await open(tester, user);
      expect(find.byType(ScheduleCalendarView), findsOneWidget);
      expect(find.byType(SmashCalendar), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is SmashSegmentedControl),
        findsNothing,
      );
      expect(find.byType(PollListView, skipOffstage: false), findsNothing);
      expect(find.widgetWithText(SmashButton, '투표 만들기'), findsNothing);
      expect(find.byType(SmashLargeTitlePage), findsOneWidget);
      expect(tabTitle(tester), '일정');
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(TabBar), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('달력은 기본 스크롤 컨트롤러를 쓰지 않는다 (살아 있는 동안 다른 탭의 목록과 겹치지 않게)', (
    tester,
  ) async {
    await open(tester, member);
    expect(
      PrimaryScrollController.maybeOf(
        tester.element(find.byType(ScheduleCalendarView)),
      ),
      isNull,
    );
  });
}
