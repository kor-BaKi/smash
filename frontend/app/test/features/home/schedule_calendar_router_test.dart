import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)와 진짜 notifier, 가짜 서버로 본 일정 탭 달력:
/// 탭 진입 때의 서버 호출(경로, from, to), 날짜 선택, 월 이동과 캐시, 투표 상세로 갔다 오기, 탭을 오간 뒤의 상태 유지, 오류.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> item(
    int id,
    String date,
    String type, {
    String? target,
    String group = '금 3-5시',
    String slot = '3-5시',
  }) => {
    'activityId': id,
    'activityDate': date,
    'groupId': 1,
    'groupLabel': group,
    'timeSlot': 'SLOT_15_17',
    'timeSlotLabel': slot,
    'type': type,
    'carryoverTargetActivityId': target == null ? null : 90,
    'carryoverTargetDate': target,
    'isFree': false,
  };

  Map<String, Object?> poll(int id, String title) => {
    'id': id,
    'title': title,
    'description': null,
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': false,
    'closedAt': '2026-12-14T14:00:00',
    'createdAt': '2026-12-09T10:00:00',
    'myVotedOptionId': null,
    'options': [
      {
        'id': id * 10,
        'content': '가',
        'orderIndex': 0,
        'voteCount': 0,
        'voters': [],
      },
      {
        'id': id * 10 + 1,
        'content': '나',
        'orderIndex': 1,
        'voteCount': 0,
        'voters': [],
      },
    ],
  };

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});

  /// 달마다 다른 답을 주는 가짜 서버
  Future<ResponseBody> server(RequestOptions o) async {
    if (o.path.endsWith('/me/participations')) {
      // 앞 달 1일부터 보는 달 말일까지 받는다: 보는 달은 to의 달이다
      final to = o.queryParameters['to'] as String;
      final y = int.parse(to.substring(0, 4));
      final m = int.parse(to.substring(5, 7));
      final from = '${to.substring(0, 8)}01';
      final isDec = y == 2026 && m == 12;
      return ok({
        'from': from,
        'to': o.queryParameters['to'],
        'items': [
          if (isDec) item(1, '2026-12-04', 'REGULAR'),
          if (isDec)
            item(
              2,
              '2026-12-10',
              'CARRYOVER',
              target: '2026-12-11',
              group: '목 1-3시',
              slot: '1-3시',
            ),
          if (!isDec)
            item(9, '$y-${m.toString().padLeft(2, '0')}-05', 'REGULAR'),
        ],
        'today': '2026-12-09',
        'periods': [
          periodJson(
            from,
            o.queryParameters['to'] as String,
            guaranteed: isDec ? 4 : 5,
            done: isDec ? 2 : 1,
          ),
        ],
      });
    }
    if (o.path.endsWith('/calendar')) {
      return ok([
        if (o.queryParameters['month'] == 12)
          {'id': 1, 'title': '송년회', 'date': '2026-12-19', 'memo': null},
      ]);
    }
    if (o.method == 'GET' && o.path.endsWith('/polls')) {
      return ok([poll(1, 'MT 날짜 정하기')]);
    }
    final detail = RegExp(r'/polls/(\d+)$').firstMatch(o.path);
    if (o.method == 'GET' && detail != null) {
      return ok(poll(int.parse(detail.group(1)!), 'MT 날짜 정하기'));
    }
    return jsonResponse(404, {
      'success': false,
      'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
    });
  }

  Future<void> start(
    WidgetTester tester, {
    Future<ResponseBody> Function(RequestOptions)? handler,
    bool admin = false,
  }) async {
    http = FakeHttpAdapter(handler ?? server);
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: admin ? galleryAdminWithGroup : galleryMemberWithGroup,
              ),
            ),
          ),
          scheduleClockProvider.overrideWithValue(() => DateTime(2026, 12, 9)),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [galleryActivity(group: '수 1-3시')],
            ),
          ),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) => MaterialApp.router(
            routerConfig: r.watch(routerProvider),
            locale: const Locale('ko', 'KR'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goSchedule(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^일정, ')));
    await tester.pumpAndSettle();
  }

  Future<void> goHome(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^홈, ')));
    await tester.pumpAndSettle();
  }

  List<String> participationGets() => [
    for (final r in http.requests)
      if (r.method == 'GET' && r.path.endsWith('/me/participations'))
        '${r.queryParameters['from']}~${r.queryParameters['to']}',
  ];

  Finder text(String t) => find.text(t);

  /// 달력 머리의 달 이름 (요약의 기간 이름과 글자가 같을 수 있다)
  Finder monthTitle(String t) =>
      find.descendant(of: find.byType(SmashCalendar), matching: text(t));

  testWidgets('일정 탭에 들어가면 앞 달 1일~이번 달 말일로 한 번 요청하고 요약과 표시가 보인다', (
    tester,
  ) async {
    await start(tester);
    expect(participationGets(), isEmpty, reason: '홈에서는 달력 기록을 받지 않는다');
    await goSchedule(tester);
    expect(participationGets(), ['2026-11-01~2026-12-31']);
    final r = http.requests.firstWhere(
      (r) => r.path.endsWith('/me/participations'),
    );
    expect(r.method, 'GET');
    expect(r.path, endsWith('/me/participations'));
    expect(find.byType(ScheduleCalendarView), findsOneWidget);
    expect(text('2/4회 참여'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('marker|2026-12-4|circle')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('marker|2026-12-10|diamond')),
      findsOneWidget,
      reason: '이월은 간 날',
    );
    expect(
      find.byKey(const ValueKey('marker|2026-12-19|square')),
      findsOneWidget,
      reason: '행사 (GET /calendar)',
    );
    expect(
      http.requests
          .where((r) => r.path.endsWith('/calendar'))
          .single
          .queryParameters,
      {'year': 2026, 'month': 12},
    );
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('날짜를 고르면 그날의 목록이 보이고 이월은 대신한 날을 설명한다', (tester) async {
    await start(tester);
    await goSchedule(tester);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 10일')));
    await tester.pumpAndSettle();
    expect(text('12월 10일 목요일'), findsOneWidget);
    expect(text('1-3시 · 이월 · 12월 11일 활동을 대신했어요'), findsOneWidget);
  });

  testWidgets('다음 달로 넘기면 그 달 기간으로 한 번만 요청하고, 돌아오면 다시 받지 않는다', (tester) async {
    await start(tester);
    await goSchedule(tester);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(participationGets(), [
      '2026-11-01~2026-12-31',
      '2026-12-01~2027-01-31',
    ]);
    expect(text('1/5회 참여'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(text('2/4회 참여'), findsOneWidget);
    expect(participationGets(), hasLength(2), reason: '받아 둔 달은 다시 받지 않는다');
  });

  testWidgets('투표 항목을 눌러 상세로 갔다 오면 달력의 달과 고른 날이 그대로이다', (tester) async {
    await start(tester);
    await goSchedule(tester);
    expect(find.byKey(const ValueKey('poll-row|1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('poll-row|1')));
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailPage), findsOneWidget);
    expect(
      http.requests.where((r) => RegExp(r'/polls/1$').hasMatch(r.path)),
      isNotEmpty,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailPage), findsNothing);
    expect(find.byType(ScheduleCalendarView), findsOneWidget);
    expect(text('12월 9일 수요일'), findsOneWidget);
    expect(text('2/4회 참여'), findsOneWidget);
  });

  testWidgets('탭을 오간 뒤에도 일정 탭의 달이 그대로이고 서버 값으로 다시 맞춘다', (tester) async {
    await start(tester);
    await goSchedule(tester);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(monthTitle('2027년 1월'), findsOneWidget);
    final before = participationGets().length;

    await goHome(tester);
    expect(find.byType(HomeTabView), findsOneWidget);
    expect(
      find.byType(ScheduleCalendarView),
      findsNothing,
      reason: '가려진 동안은 그려지지 않는다',
    );
    expect(
      find.byType(ScheduleCalendarView, skipOffstage: false),
      findsOneWidget,
      reason: '그래도 살아 있다',
    );
    await goSchedule(tester);
    expect(monthTitle('2027년 1월'), findsOneWidget, reason: '보던 달이 그대로이다');
    expect(
      participationGets().length,
      greaterThan(before),
      reason: '다시 보이면 서버 값으로 다시 받는다',
    );
    expect(participationGets().last, '2026-12-01~2027-01-31');
  });

  testWidgets('탭을 오가도 달력 목록의 스크롤 위치가 유지된다', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    await start(tester);
    tester.view.physicalSize = const Size(390, 600);
    await goSchedule(tester);
    ScrollableState scrollable() => tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ScheduleCalendarView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(ScheduleCalendarView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final offset = scrollable().position.pixels;
    expect(offset, greaterThan(0));
    await goHome(tester);
    await goSchedule(tester);
    expect(scrollable().position.pixels, offset);
  });

  testWidgets('홈의 투표 목록에 갔다 와도 일정 탭의 달이 그대로이고, 일정 탭에는 투표 전환이 없다', (
    tester,
  ) async {
    await start(tester);
    await goSchedule(tester);
    expect(text('투표 만들기'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is SmashSegmentedControl),
      findsNothing,
    );
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    await goHome(tester);
    await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await goSchedule(tester);
    expect(monthTitle('2027년 1월'), findsOneWidget);
  });

  group('오류', () {
    Future<ResponseBody> failing(
      int status, {
      String message = '서버 문구',
    }) async => jsonResponse(status, {
      'success': false,
      'error': {'code': 'X', 'message': message},
    });

    testWidgets('500: 앱의 문구로 안내하고 다시 시도하면 불러온다', (tester) async {
      var failNow = true;
      await start(
        tester,
        handler: (o) async {
          if (o.path.endsWith('/me/participations') && failNow) {
            return failing(500);
          }
          return server(o);
        },
      );
      await goSchedule(tester);
      expect(text('참여 기록을 불러오지 못했어요'), findsOneWidget);
      expect(text('서버에 문제가 생겼어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      failNow = false;
      await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
      await tester.pumpAndSettle();
      expect(text('2/4회 참여'), findsOneWidget);
      expect(text('참여 기록을 불러오지 못했어요'), findsNothing);
    });

    testWidgets('401: 로그인 만료 안내 (토큰 갱신은 ApiClient가 하고 서버 문구는 보이지 않는다)', (
      tester,
    ) async {
      await start(
        tester,
        handler: (o) async => o.path.endsWith('/me/participations')
            ? failing(401, message: 'Unauthorized')
            : server(o),
      );
      await goSchedule(tester);
      expect(text('로그인이 만료됐어요. 다시 로그인해 주세요.'), findsOneWidget);
      expect(find.textContaining('Unauthorized'), findsNothing);
    });

    testWidgets('404: 서버가 한글 문구를 주면 그 문구, 아니면 앱의 문구', (tester) async {
      await start(
        tester,
        handler: (o) async => o.path.endsWith('/me/participations')
            ? failing(404, message: '존재하지 않는 유저입니다.')
            : server(o),
      );
      await goSchedule(tester);
      expect(text('참여 기록을 불러오지 못했어요'), findsOneWidget);
      expect(text('존재하지 않는 유저입니다.'), findsOneWidget);
    });

    testWidgets('400: 입력 확인 안내 (서버가 한글 문구를 주면 그 문구)', (tester) async {
      await start(
        tester,
        handler: (o) async => o.path.endsWith('/me/participations')
            ? failing(400, message: '조회 기간은 최대 62일까지 가능합니다.')
            : server(o),
      );
      await goSchedule(tester);
      expect(text('참여 기록을 불러오지 못했어요'), findsOneWidget);
      expect(find.textContaining('조회 기간은 최대 62일'), findsOneWidget);
    });
  });
}
