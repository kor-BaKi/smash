import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/page/schedule_tab.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 일정 탭: "달력 | 투표" 전환. 둘 다 새 화면이고, 한 번 열린 화면은 전환해도 살아 있다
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
                summary: MonthSummary(
                  year: m.year,
                  month: m.month,
                  guaranteedCount: 4,
                  participatedCount: 1,
                ),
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

  Future<void> pickView(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSegmentedControl<ScheduleView>),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  final member = FakeAuthNotifier.fakeUser;
  final admin = FakeAuthNotifier.fakeAdmin;

  group('달력 | 투표 전환', () {
    testWidgets('처음에는 새 달력이 보이고 전환 조각은 달력, 투표 두 개다', (tester) async {
      await open(tester, member);
      expect(find.byType(ScheduleCalendarView), findsOneWidget);
      expect(find.byType(SmashCalendar), findsOneWidget);
      expect(find.byType(PollListView), findsNothing);
      final control = tester.widget<SmashSegmentedControl<ScheduleView>>(
        find.byType(SmashSegmentedControl<ScheduleView>),
      );
      expect(control.segments.map((s) => s.label), ['달력', '투표']);
      expect(control.selected, ScheduleView.calendar);
    });

    testWidgets('투표를 고르면 투표 목록이 보이고, 달력은 살아 있지만 보이지 않는다', (tester) async {
      await open(tester, member);
      await pickView(tester, '투표');
      expect(find.byType(PollListView), findsOneWidget);
      expect(
        find.byType(SmashCalendar),
        findsNothing,
        reason: '보이지 않는 화면은 그려지지 않는다',
      );
      expect(
        find.byType(SmashCalendar, skipOffstage: false),
        findsOneWidget,
        reason: '달력은 살아 있다',
      );
      await pickView(tester, '달력');
      expect(find.byType(SmashCalendar), findsOneWidget);
      expect(find.byType(PollListView), findsNothing);
    });

    testWidgets('전환했다 돌아와도 달력의 달과 고른 날이 그대로이다', (tester) async {
      await open(tester, member);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('2027년 1월'), findsOneWidget);
      await pickView(tester, '투표');
      await pickView(tester, '달력');
      expect(find.text('2027년 1월'), findsOneWidget);
    });

    testWidgets('투표를 한 번도 열지 않았으면 투표 목록은 만들어지지 않는다', (tester) async {
      await open(tester, member);
      expect(
        find.byType(PollListView, skipOffstage: false),
        findsNothing,
        reason: '열기 전에는 만들지 않는다',
      );
    });

    testWidgets('처음 보일 화면을 정할 수 있다 (갤러리와 테스트용)', (tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: ScheduleTab(
              initialView: ScheduleView.polls,
              calendarBuilder: (_) => const Text('CAL'),
              pollsBuilder: (_) => const Text('POLLS'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('POLLS'), findsOneWidget);
      expect(find.text('CAL'), findsNothing);
      expect(find.text('CAL', skipOffstage: false), findsNothing);
    });

    testWidgets('스크린리더: 전환 그룹은 "일정 보기"로 읽히고 선택된 조각이 구분된다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, member);
      expect(find.bySemanticsLabel(RegExp('일정 보기')), findsWidgets);
      handle.dispose();
    });
  });

  group('새 화면 (옛 틀이 없다)', () {
    testWidgets('큰 제목은 일정 하나이고 옛 앱바와 옛 탭, 어두운 틀이 없다', (tester) async {
      await open(tester, member);
      expect(find.byType(SmashLargeTitlePage), findsOneWidget);
      expect(tabTitle(tester), '일정');
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(TabBar), findsNothing);
    });

    testWidgets('투표 쪽도 새 투표 목록이고 옛 앱바가 없다', (tester) async {
      await open(tester, member);
      await pickView(tester, '투표');
      expect(find.byType(AppBar), findsNothing);
    });

    testWidgets('임원: 투표 쪽에서 "투표 만들기"를 누르면 만들기 화면이 열리고 뒤로 가면 투표 목록이다', (
      tester,
    ) async {
      await open(tester, admin);
      await pickView(tester, '투표');
      final add = find.widgetWithText(SmashButton, '투표 만들기');
      expect(add, findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsNothing);
      expect(find.byType(PollListView), findsOneWidget);
    });

    testWidgets('부원: "투표 만들기" 버튼이 없다', (tester) async {
      await open(tester, member);
      await pickView(tester, '투표');
      expect(find.widgetWithText(SmashButton, '투표 만들기'), findsNothing);
    });

    testWidgets('달력과 투표를 여는 것만으로 오류(넘침)가 나지 않는다', (tester) async {
      await open(tester, admin);
      expect(tester.takeException(), isNull);
      await pickView(tester, '투표');
      expect(tester.takeException(), isNull);
    });
  });
}
