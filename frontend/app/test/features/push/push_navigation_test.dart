import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/auth/page/login_page.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_widgets.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/push/push_source.dart';
import 'package:app/features/settlement/settlement_page.dart';
import 'package:app/features/push/push_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 푸시 알림을 눌렀을 때의 이동 (실제 `routerProvider`, 진짜 PollNotifier와 가짜 서버, 가짜 푸시 통로):
/// 알림 종류별 목적지, 뒤로 가기, 대상이 없는 경우, 로그인이 풀린 경우, 앱 상태별(시작, 백그라운드 복귀, 사용 중).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late FakePushSource source;
  late FakeAuthNotifier auth;
  late FakeActivityNotifier activities;
  final transports = <int, FakeTransportNotifier>{};

  /// 서버가 가진 투표: id → (종료 여부)
  Map<int, bool> serverPolls = {};

  /// 정산 조회 응답 (null이면 404: 아직 정산 없음)
  Map<String, Object?>? settlementJson;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    serverPolls = {1: false};
    settlementJson = null;
    transports.clear();
  });
  tearDown(() async {
    ApiClient.instance.httpClientAdapter = original;
    await source.close();
  });

  Map<String, Object?> pollJson(int id, {bool ended = false}) => {
    'id': id,
    'title': '투표 $id',
    'description': null,
    'isAnonymous': false,
    'isClosed': ended,
    'isExpired': ended,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': '2026-12-01T10:00:00',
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

  Future<ResponseBody> server(RequestOptions o) async {
    if (o.method == 'GET' && o.path.endsWith('/settlement')) {
      final json = settlementJson;
      if (json != null) return ok(json);
      return jsonResponse(404, {
        'success': false,
        'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '정산 정보가 없습니다.'},
      });
    }
    final detail = RegExp(r'/polls/(\d+)$').firstMatch(o.path);
    if (o.method == 'GET' && detail != null) {
      final id = int.parse(detail.group(1)!);
      if (!serverPolls.containsKey(id)) {
        return jsonResponse(404, {
          'success': false,
          'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '존재하지 않는 투표입니다.'},
        });
      }
      return ok(pollJson(id, ended: serverPolls[id]!));
    }
    if (o.method == 'GET' && o.path.endsWith('/polls')) {
      return ok([
        for (final e in serverPolls.entries) pollJson(e.key, ended: e.value),
      ]);
    }
    return jsonResponse(404, {
      'success': false,
      'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
    });
  }

  Future<void> start(
    WidgetTester tester, {
    Map<String, Object?>? initial,
    bool loggedIn = true,
    UserInfo? user,
    List<TransportGroupInfo> groups = const [],
    int activityId = 1,
  }) async {
    http = FakeHttpAdapter(server);
    ApiClient.instance.httpClientAdapter = http;
    source = FakePushSource(initial: initial);
    final me = user ?? galleryMemberWithGroup;
    auth = FakeAuthNotifier(
      initial: loggedIn ? AuthState(user: me) : const AuthState(),
    );
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
          pushSourceProvider.overrideWithValue(source),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith(
            (r) => activities = FakeActivityNotifier(
              activities: [galleryActivity(id: activityId, group: '수 1-3시')],
            ),
          ),
          transportByActivityProvider.overrideWith(
            (r, id) => transports[id] = FakeTransportNotifier(groups),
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

  Future<void> tapAndSettle(
    WidgetTester tester,
    Map<String, Object?> data,
  ) async {
    source.tapOpened(data);
    await tester.pumpAndSettle();
  }

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$label, ')));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  List<String> pollGets() => [
    for (final r in http.requests)
      if (r.method == 'GET' && r.path.contains('/polls'))
        '${r.path.split('/api/v1').last}${r.queryParameters.isEmpty ? '' : '?${r.uri.query}'}',
  ];

  group('투표 알림 (POLL) → 투표 상세', () {
    testWidgets('백그라운드에서 알림을 눌러 돌아오면 투표 상세가 열리고, 뒤로 가면 홈 탭이다', (tester) async {
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(1));
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(text('투표 1'), findsWidgets);
      await back(tester);
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('앱이 꺼져 있다가 알림을 눌러 시작되면 홈 위에 투표 상세가 열린다 (앱이 닫히지 않는다)', (
      tester,
    ) async {
      await start(tester, initial: FakePushSource.poll(1));
      expect(find.byType(PollDetailPage), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(find.byType(PollDetailPage), findsNothing);
    });

    testWidgets('일정 탭을 보고 있었어도 뒤로 가면 홈 탭이다', (tester) async {
      await start(tester);
      await goTab(tester, '일정');
      await tapAndSettle(tester, FakePushSource.poll(1));
      expect(find.byType(PollDetailPage), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('종료된 투표도 열린다: 오류 화면이 아니라 종료 안내가 있는 상세이다', (tester) async {
      serverPolls = {2: true};
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(2));
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(text(pollPhaseNotice(PollPhase.ended)), findsOneWidget);
    });

    testWidgets('없는 투표(404)면 오류 화면 대신 안내와 함께 홈으로 돌아온다', (tester) async {
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(99));
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(text(PushMessages.pollNotFound), findsOneWidget);
    });

    testWidgets('상세를 보고 돌아오면 홈의 투표를 다시 받는다', (tester) async {
      serverPolls = {1: false, 3: false};
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(1));
      serverPolls = {3: false};
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(text('투표 1'), findsNothing, reason: '보는 동안 마감된 투표');
      expect(text('투표 3'), findsOneWidget);
    });

    testWidgets('같은 알림을 연달아 눌러도 상세는 하나만 쌓인다', (tester) async {
      await start(tester);
      source.tapOpened(FakePushSource.poll(1));
      source.tapOpened(FakePushSource.poll(1));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      await back(tester);
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('이미 다른 투표 상세를 보는 중에 눌러도 새 투표 하나만 보이고 뒤로 가면 홈이다', (
      tester,
    ) async {
      serverPolls = {1: false, 3: false};
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(1));
      await tapAndSettle(tester, FakePushSource.poll(3));
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(text('투표 3'), findsWidgets);
      await back(tester);
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('투표 만들기 화면을 쓰던 중에 눌러도 열려 있던 화면은 닫히고 상세로 간다', (tester) async {
      await start(tester, user: galleryAdminWithGroup);
      await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsOneWidget);
      await tapAndSettle(tester, FakePushSource.poll(1));
      expect(find.byType(PollCreatePage), findsNothing);
      expect(find.byType(PollDetailPage), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
    });
  });

  group('활동 알림 (ACTIVITY) → 홈 탭의 오늘 활동', () {
    testWidgets('홈 탭이 보이고, 오늘 활동을 조용히 다시 받는다 (화면이 쌓이지 않는다)', (tester) async {
      await start(tester);
      await goTab(tester, '일정');
      activities.loadCalls.clear();
      await tapAndSettle(tester, FakePushSource.activity(1));
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(
        activities.loadCalls.where((silent) => silent),
        hasLength(1),
        reason: '조용한 불러오기 한 번 (홈 탭이 다시 만들어지며 하는 불러오기는 따로)',
      );
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.textContaining('지금 보이는 활동이 아니에요'), findsNothing);
    });

    testWidgets('앱이 꺼져 있다가 알림으로 시작해도 홈 탭이다', (tester) async {
      await start(tester, initial: FakePushSource.activity(1));
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('그 활동이 오늘 목록에 없으면(지났거나 취소됨) 안내가 뜬다', (tester) async {
      await start(tester);
      await tapAndSettle(tester, FakePushSource.activity(777));
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(text(PushMessages.activityGone), findsOneWidget);
    });
  });

  group('호차 알림도 활동 알림(ACTIVITY)으로 온다', () {
    TransportGroupInfo car(int number) => TransportGroupInfo(
      groupId: number,
      groupNumber: number,
      members: [TransportMemberInfo(userId: 1, name: '테스트')],
    );

    /// 이동 방법까지 고른 내 카드가 호차 영역을 보이는 홈에서 시작한다
    Future<void> startWithCar(WidgetTester tester) async {
      await start(tester, groups: [car(1)]);
      activities.setActivities([
        galleryActivity(
          group: '수 1-3시',
          response: 'REGULAR',
          travel: 'TOGETHER',
        ),
      ]);
      await tester.pumpAndSettle();
      expect(text('1호차'), findsOneWidget);
      // 임원이 2호차로 바꿨다: 다시 받으면 2호차이다
      transports[1]!.onLoad = (self, id) async =>
          self.setTransport(groups: [car(2)]);
    }

    testWidgets('누르면 홈 카드에 바뀐 내 호차가 보인다', (tester) async {
      await startWithCar(tester);
      await goTab(tester, '일정');
      await tapAndSettle(tester, FakePushSource.activity(1));
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(text('2호차'), findsOneWidget);
      expect(text('1호차'), findsNothing);
    });

    testWidgets('이미 홈을 보고 있을 때 눌러도(카드가 새로 뜨지 않아도) 바뀐 호차가 보인다', (tester) async {
      await startWithCar(tester);
      final calls = transports[1]!.loadCalls.length;
      await tapAndSettle(tester, FakePushSource.activity(1));
      expect(transports[1]!.loadCalls.length, greaterThan(calls));
      expect(text('2호차'), findsOneWidget);
      expect(text('1호차'), findsNothing);
    });

    testWidgets('앱을 보는 중에 도착해도 홈 카드의 호차를 다시 받는다', (tester) async {
      await startWithCar(tester);
      source.deliver(FakePushSource.activity(1));
      await tester.pumpAndSettle();
      expect(text('2호차'), findsOneWidget);
    });
  });

  group('정산 알림 (SETTLEMENT) → 새 정산 화면', () {
    final groups = [
      TransportGroupInfo(
        groupId: 3,
        groupNumber: 2,
        members: [
          TransportMemberInfo(userId: 1, name: '테스트'),
          TransportMemberInfo(userId: 9, name: '결제자'),
        ],
      ),
    ];

    testWidgets('정산 화면이 열리고(정산이 아직 없으면 등록 화면), 뒤로 가면 홈 탭이다', (tester) async {
      await start(tester, groups: groups);
      await tapAndSettle(tester, FakePushSource.settlement(1, 3));
      expect(find.byType(SettlementPage), findsOneWidget);
      final page = tester.widget<SettlementPage>(find.byType(SettlementPage));
      expect(page.activityId, 1);
      expect(page.groupId, 3);
      expect(find.textContaining('2호차 탑승자 2명'), findsOneWidget);
      await back(tester);
      expect(find.byType(SettlementPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('앱이 꺼져 있다가 알림으로 시작해도 정산 화면이 열린다', (tester) async {
      await start(
        tester,
        groups: groups,
        initial: FakePushSource.settlement(1, 3),
      );
      expect(find.byType(SettlementPage), findsOneWidget);
    });

    testWidgets('정산이 있으면 탑승자 화면에 결제자와 금액이 크게 보인다', (tester) async {
      settlementJson = {
        'id': 5,
        'payerName': '결제자',
        'payerUserId': 9,
        'totalAmount': 6000,
        'amountPerPerson': 3000,
        'accountBank': '국민은행',
        'accountNumber': '123-456',
        'payments': [
          {'userId': 1, 'userName': '테스트', 'isPaid': false, 'paidAt': null},
        ],
      };
      await start(tester, groups: groups);
      await tapAndSettle(tester, FakePushSource.settlement(1, 3));
      expect(find.text('결제자님께 3,000원을 보내 주세요'), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('그 호차가 없으면(바뀌었거나 사라짐) 정산 화면 안에서 안내하고, 뒤로 가면 홈 탭이다', (
      tester,
    ) async {
      await start(tester, groups: const []);
      await tapAndSettle(tester, FakePushSource.settlement(1, 3));
      expect(find.byType(SettlementPage), findsOneWidget);
      expect(find.text('호차를 찾을 수 없어요'), findsOneWidget);
      await back(tester);
      expect(find.byType(SettlementPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('다른 호차 id면 찾지 못한 것으로 본다', (tester) async {
      await start(tester, groups: groups);
      await tapAndSettle(tester, FakePushSource.settlement(1, 4));
      expect(find.text('호차를 찾을 수 없어요'), findsOneWidget);
    });
  });

  group('로그인이 풀려 있을 때', () {
    testWidgets('로그인 화면이 뜨고, 로그인하면 원래 가려던 투표 상세로 간다 (한 번만)', (tester) async {
      await start(tester, loggedIn: false, initial: FakePushSource.poll(1));
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(PollDetailPage), findsNothing);
      auth.setUser(galleryMemberWithGroup);
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      await back(tester);
      expect(find.byType(HomeTabView), findsOneWidget);
      // 다시 로그아웃했다가 로그인해도 같은 알림으로 또 가지 않는다
      await auth.logout();
      await tester.pumpAndSettle();
      auth.setUser(galleryMemberWithGroup);
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('로그아웃 상태에서 눌러도 서버를 부르지 않는다', (tester) async {
      await start(tester, loggedIn: false);
      await tapAndSettle(tester, FakePushSource.poll(1));
      expect(find.byType(LoginPage), findsOneWidget);
      expect(http.requests, isEmpty);
    });
  });

  group('회비(DUES)와 학기(SEMESTER) 알림 → 홈', () {
    for (final type in ['DUES', 'SEMESTER']) {
      testWidgets('$type: 알림을 누르면 홈 탭이 보이고 화면이 쌓이지 않는다', (tester) async {
        await start(tester);
        await goTab(tester, '일정');
        await tapAndSettle(tester, {'type': type});
        expect(find.byType(HomeTabView), findsOneWidget);
        expect(find.byType(PollDetailPage), findsNothing);
        expect(find.byType(SettlementPage), findsNothing);
        await back(tester);
        expect(find.byType(HomeTabView), findsOneWidget);
      });

      testWidgets('$type: 앱이 꺼져 있다가 알림으로 시작해도 홈 탭이다', (tester) async {
        await start(tester, initial: {'type': type});
        expect(find.byType(HomeTabView), findsOneWidget);
      });

      testWidgets(
        '$type: 다른 데이터가 같이 와도 홈 탭이고, 새 서버 호출을 만들지 않는다 (홈이 다시 만들어지며 받는 것 외)',
        (tester) async {
          await start(tester);
          await tapAndSettle(tester, {'type': type, 'roundId': '3'});
          expect(find.byType(HomeTabView), findsOneWidget);
          expect(
            http.requests.where((r) => r.path.contains('/polls/')),
            isEmpty,
          );
        },
      );

      testWidgets('$type: 앱을 보고 있는 중에 오면 화면을 바꾸지 않고 아무것도 부르지 않는다', (
        tester,
      ) async {
        await start(tester);
        await goTab(tester, '일정');
        activities.loadCalls.clear();
        final before = http.requests.length;
        source.deliver({'type': type});
        await tester.pumpAndSettle();
        expect(find.byType(HomeTabView), findsNothing, reason: '일정 탭 그대로');
        expect(activities.loadCalls, isEmpty);
        expect(http.requests.length, before);
      });

      testWidgets('$type: 로그아웃 상태에서는 로그인 뒤에 홈으로 간다', (tester) async {
        await start(tester, loggedIn: false);
        final before = http.requests.length;
        await tapAndSettle(tester, {'type': type});
        expect(find.byType(LoginPage), findsOneWidget);
        expect(http.requests.length, before);
      });
    }
  });

  group('모르는 알림', () {
    for (final data in <Map<String, Object?>>[
      {'type': 'SOMETHING_NEW'},
      {'type': 'POLL'},
      {'type': 'POLL', 'pollId': 'abc'},
      {'type': 'POLL', 'pollId': '0'},
      {'type': 'POLL', 'pollId': '-3'},
      {'type': 'ACTIVITY'},
      {'type': 'SETTLEMENT', 'activityId': '1'},
      {'pollId': '1'},
      <String, Object?>{},
    ]) {
      testWidgets('$data: 앱만 열고 아무 데도 보내지 않는다', (tester) async {
        await start(tester);
        final before = http.requests.length;
        await tapAndSettle(tester, data);
        expect(find.byType(HomeTabView), findsOneWidget);
        expect(find.byType(PollDetailPage), findsNothing);
        expect(find.byType(SettlementPage), findsNothing);
        expect(http.requests.length, before, reason: '아무것도 부르지 않는다');
      });
    }
  });

  group('앱을 보고 있는 중에 온 알림 (화면을 바꾸지 않고 조용히 갱신)', () {
    testWidgets('투표 알림: 화면은 그대로이고 열린 투표만 조용히 다시 받는다', (tester) async {
      await start(tester);
      final before = pollGets().where((g) => g == '/polls?status=open').length;
      source.deliver(FakePushSource.poll(1));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(
        pollGets().where((g) => g == '/polls?status=open').length,
        before + 1,
      );
    });

    testWidgets('일정 탭을 보는 중에 와도 탭이 바뀌지 않는다', (tester) async {
      await start(tester);
      await goTab(tester, '일정');
      source.deliver(FakePushSource.poll(1));
      source.deliver(FakePushSource.activity(1));
      await tester.pumpAndSettle();
      expect(find.byType(HomeTabView), findsNothing);
      expect(find.byType(PollDetailPage), findsNothing);
    });

    testWidgets('활동 알림: 오늘 활동을 조용히 다시 받는다', (tester) async {
      await start(tester);
      activities.loadCalls.clear();
      source.deliver(FakePushSource.activity(1));
      await tester.pumpAndSettle();
      expect(activities.loadCalls, [true]);
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('정산 알림: 아무것도 부르지 않는다 (열 때 서버에서 받는다)', (tester) async {
      await start(tester);
      activities.loadCalls.clear();
      final before = http.requests.length;
      source.deliver(FakePushSource.settlement(1, 3));
      await tester.pumpAndSettle();
      expect(activities.loadCalls, isEmpty);
      expect(http.requests.length, before);
    });

    testWidgets('로그아웃 상태에서는 갱신하지 않는다', (tester) async {
      await start(tester, loggedIn: false);
      source.deliver(FakePushSource.poll(1));
      await tester.pumpAndSettle();
      expect(http.requests, isEmpty);
    });

    testWidgets('모르는 알림은 아무것도 하지 않는다', (tester) async {
      await start(tester);
      final before = http.requests.length;
      source.deliver({'type': 'X'});
      await tester.pumpAndSettle();
      expect(http.requests.length, before);
    });
  });

  group('서버 호출은 기존 그대로', () {
    testWidgets('알림 이동이 새로 만드는 호출은 없다: 상세는 GET /polls/{id}, 호차는 기존 호차 조회이다', (
      tester,
    ) async {
      await start(tester);
      await tapAndSettle(tester, FakePushSource.poll(1));
      final paths = {
        for (final r in http.requests)
          '${r.method} ${r.path.split('/api/v1').last}',
      };
      expect(paths, contains('GET /polls/1'));
      expect(
        paths.every((p) => p.startsWith('GET ')),
        isTrue,
        reason: '읽기만 한다',
      );
    });
  });
}
