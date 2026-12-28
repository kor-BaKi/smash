import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/colors.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/page/home_page.dart';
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

  Future<void> open(
    WidgetTester tester,
    UserInfo user, {
    Size size = const Size(402, 874),
  }) async {
    tester.view.physicalSize = size;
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
          theme: SmashTheme.light(),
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
      expect(find.byType(SmashLargeTitlePage), findsNothing);
      expect(find.byType(SmashLargeTitle), findsNothing);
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

  group('제목 없이 위에서 시작한다', () {
    const top = 47.0;
    Finder card() => find
        .descendant(
          of: find.byType(ScheduleCalendarView),
          matching: find.byType(SmashPanel),
        )
        .first;

    Future<void> openWithInset(
      WidgetTester tester, {
      double inset = top,
      double scale = 1,
      Size size = const Size(360, 640),
    }) async {
      tester.view.padding = FakeViewPadding(top: inset);
      tester.view.viewPadding = FakeViewPadding(top: inset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, member, size: size);
    }

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ScheduleCalendarView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    for (final scale in [1.0, 2.0]) {
      for (final inset in [0.0, top]) {
        testWidgets('위 안전 영역 $inset, 글자 $scale: 제목 자리가 남지 않는다', (tester) async {
          await openWithInset(tester, inset: inset, scale: scale);
          final list = tester.getRect(find.byType(ScheduleCalendarView));
          expect(list.top, inset, reason: '내용이 안전 영역 바로 아래에서 시작한다');
          final gap = tester.getRect(card()).top - inset;
          expect(gap, greaterThanOrEqualTo(0));
          expect(gap, lessThanOrEqualTo(16), reason: '제목 자리(44)가 비어 있다');
          expect(
            find.text('일정').hitTestable(),
            findsOneWidget,
            reason: '하단 탭의 글자뿐이다',
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('스크롤해도 상태 표시줄 자리에는 바탕색이 있고 내용이 겹치지 않는다', (tester) async {
      await openWithInset(tester);
      final bar = find.byKey(ScheduleTab.statusBarKey);
      expect(tester.getRect(bar), const Rect.fromLTWH(0, 0, 360, top));
      expect(tester.widget<ColoredBox>(bar).color, SmashColors.background);
      expect(position(tester).maxScrollExtent, greaterThan(100));
      position(tester).jumpTo(120);
      await tester.pumpAndSettle();
      expect(tester.getRect(bar), const Rect.fromLTWH(0, 0, 360, top));
      expect(tester.widget<ColoredBox>(bar).color, SmashColors.background);
      // 스크롤하는 영역은 상태 표시줄 아래에서 잘린다
      expect(
        tester
            .getRect(
              find
                  .descendant(
                    of: find.byType(ScheduleCalendarView),
                    matching: find.byType(Viewport),
                  )
                  .first,
            )
            .top,
        top,
      );
      // 스크롤해도 작은 제목 막대가 나타나지 않는다
      expect(find.byKey(SmashLargeTitlePage.barKey), findsNothing);
    });

    testWidgets('스크린리더에는 화면 제목 "일정"이 스크롤 전후 모두 한 번 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      for (final inset in [0.0, top]) {
        await openWithInset(tester, inset: inset);
        for (final offset in [0.0, 120.0]) {
          position(tester).jumpTo(offset);
          await tester.pumpAndSettle();
          final node = find.semantics.byPredicate(
            (n) => n.label == '일정' && n.flagsCollection.isHeader,
          );
          expect(node, findsOne, reason: '안전 영역 $inset, 스크롤 $offset');
        }
      }
      handle.dispose();
    });

    testWidgets('당겨서 새로고침이 된다', (tester) async {
      await openWithInset(tester);
      await tester.drag(
        find.byType(ScheduleCalendarView),
        const Offset(0, 300),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
