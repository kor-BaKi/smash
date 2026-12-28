import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_voters_sheet.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/widget/home_poll_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)와 진짜 `PollNotifier`, 상태를 가진 가짜 서버로 본 투표 화면들의 연결:
/// 홈의 투표 아이콘, 운영 탭의 투표 관리, 홈의 "더 보기"와 "결과 보기", 투표와 만들기 뒤의 목록과 홈, 임원과 부원의 차이.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late List<Map<String, Object?>> store;
  var nextId = 100;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    nextId = 100;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> poll(
    int id, {
    String? title,
    int? voted,
    bool expired = false,
    bool ended = false,
    bool anonymous = false,
    List<List<String>> voters = const [[], []],
    String createdAt = '2026-12-01T10:00:00',
  }) => {
    'id': id,
    'title': title ?? '투표 $id',
    'description': null,
    'isAnonymous': anonymous,
    'isClosed': ended,
    'isExpired': expired || ended,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': createdAt,
    'myVotedOptionId': voted,
    'options': [
      {
        'id': id * 10,
        'content': '토요일',
        'orderIndex': 0,
        'voteCount': voters[0].length + (voted == id * 10 ? 1 : 0),
        'voters': voters[0],
      },
      {
        'id': id * 10 + 1,
        'content': '일요일',
        'orderIndex': 1,
        'voteCount': voters[1].length + (voted == id * 10 + 1 ? 1 : 0),
        'voters': voters[1],
      },
    ],
  };

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});

  Map<String, Object?> byId(int id) => store.firstWhere((p) => p['id'] == id);

  /// 상태를 가진 가짜 서버
  Future<ResponseBody> server(RequestOptions o) async {
    final path = o.path;
    final isOpenQuery = o.queryParameters['status'] == 'open';
    if (o.method == 'GET' && path.endsWith('/polls')) {
      return ok([
        for (final p in store)
          if (!isOpenQuery || p['isExpired'] != true) p,
      ]);
    }
    final detail = RegExp(r'/polls/(\d+)$').firstMatch(path);
    if (o.method == 'GET' && detail != null) {
      return ok(byId(int.parse(detail.group(1)!)));
    }
    final vote = RegExp(r'/polls/(\d+)/vote$').firstMatch(path);
    if (vote != null) {
      final id = int.parse(vote.group(1)!);
      final p = byId(id);
      final i = store.indexOf(p);
      if (o.method == 'POST') {
        store[i] = poll(
          id,
          title: p['title'] as String,
          voted: (o.data as Map)['optionId'] as int,
          createdAt: p['createdAt'] as String,
        );
      } else {
        store[i] = poll(
          id,
          title: p['title'] as String,
          createdAt: p['createdAt'] as String,
        );
      }
      return ok(store[i]);
    }
    if (o.method == 'POST' && path.endsWith('/admin/polls')) {
      final id = nextId++;
      store.insert(
        0,
        poll(
          id,
          title: (o.data as Map)['title'] as String,
          createdAt: '2026-12-07T10:00:00',
        ),
      );
      return ok(store.first);
    }
    final close = RegExp(r'/admin/polls/(\d+)/close$').firstMatch(path);
    if (o.method == 'PATCH' && close != null) {
      final id = int.parse(close.group(1)!);
      final p = byId(id);
      store[store.indexOf(p)] = poll(
        id,
        title: p['title'] as String,
        ended: true,
        createdAt: p['createdAt'] as String,
      );
      return ok(null);
    }
    return jsonResponse(404, {
      'success': false,
      'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
    });
  }

  Future<void> start(WidgetTester tester, {bool admin = false}) async {
    http = FakeHttpAdapter(server);
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1600);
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

  Future<void> goPolls(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  List<String> gets() => [
    for (final r in http.requests)
      if (r.method == 'GET')
        '${r.path.split('/api/v1').last}${r.queryParameters.isEmpty ? '' : '?${r.uri.query}'}',
  ];

  testWidgets('홈의 투표 아이콘: 투표 목록이 열리고 전체 목록(GET /polls)을 받는다', (tester) async {
    store = [poll(1), poll(2, expired: true)];
    await start(tester);
    await goPolls(tester);
    expect(find.byType(PollListView), findsOneWidget);
    expect(text('진행 중인 투표'), findsOneWidget);
    expect(text('마감된 투표'), findsOneWidget);
    expect(gets(), contains('/polls'));
    expect(find.byType(AppBar), findsNothing, reason: '옛 앱바가 없다');
  });

  testWidgets('목록을 끝까지 밀면 마지막 카드가 화면 안에 있다', (tester) async {
    store = [
      for (var i = 1; i <= 12; i++)
        poll(
          i,
          createdAt: '2026-12-${(i + 10).toString().padLeft(2, '0')}T10:00:00',
        ),
    ];
    await start(tester);
    await goPolls(tester);
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
    }
    final last = find.byType(PollListCard).last;
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(1600));
  });

  testWidgets('목록에서 카드 → 상세 → 투표 → 뒤로: 목록의 카드가 "투표했어요"로 바뀐다', (tester) async {
    store = [poll(1, title: '회식 장소')];
    await start(tester);
    await goPolls(tester);
    expect(text('투표해 주세요'), findsOneWidget);
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailPage), findsOneWidget);
    await tester.tap(text('토요일'));
    await tester.pumpAndSettle();
    expect(
      http.requests.any(
        (r) => r.method == 'POST' && r.path.endsWith('/polls/1/vote'),
      ),
      isTrue,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(text('투표했어요'), findsOneWidget);
    expect(text('투표해 주세요'), findsNothing);
  });

  testWidgets('홈 아이콘 → 목록 → 상세 → 투표 → 홈: 홈 카드도 투표한 모습이고 서버 값으로 다시 받는다', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    store = [poll(1, title: '회식 장소')];
    await start(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('투표 전체 보기')),
      isSemantics(isButton: true, label: '투표 전체 보기', hasTapAction: true),
    );
    await goPolls(tester);
    expect(find.byType(PollListPage), findsOneWidget);
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
    await tester.tap(text('토요일'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // 목록을 보는 동안 다른 임원이 새 투표를 열었다: 홈으로 돌아오면 보여야 한다
    store.insert(
      0,
      poll(2, title: '새로 열린 투표', createdAt: '2026-12-08T10:00:00'),
    );
    http.requests.clear();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsNothing);
    expect(find.byType(HomePollCard), findsNWidgets(2));
    expect(text('새로 열린 투표'), findsOneWidget);
    expect(text('다시 투표'), findsOneWidget, reason: '투표한 카드');
    expect(gets(), ['/polls?status=open']);
    handle.dispose();
  });

  testWidgets('홈의 "더 보기"로 갔다 와도 홈의 투표를 다시 받는다', (tester) async {
    store = [
      for (var i = 1; i <= 3; i++) poll(i, createdAt: '2026-12-0${i}T10:00:00'),
    ];
    await start(tester);
    await tester.ensureVisible(text('더 보기'));
    await tester.tap(text('더 보기'));
    await tester.pumpAndSettle();
    store = [poll(3, createdAt: '2026-12-03T10:00:00')];
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomePollCard), findsOneWidget);
  });

  testWidgets('운영 → 투표 관리 → 투표 만들기: 만든 투표가 목록과 홈에 보인다', (tester) async {
    store = [];
    await start(tester, admin: true);
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(text('투표 관리'));
    await tester.tap(text('투표 관리'));
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsOneWidget);
    await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '운영에서 만든 투표');
    await tester.enterText(fields.at(2), '가');
    await tester.enterText(fields.at(3), '나');
    await tester.ensureVisible(find.widgetWithText(SmashButton, '등록'));
    await tester.tap(find.widgetWithText(SmashButton, '등록'));
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsOneWidget);
    expect(text('운영에서 만든 투표'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AdminMenuPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^홈, ')));
    await tester.pumpAndSettle();
    expect(text('운영에서 만든 투표'), findsOneWidget);
  });

  testWidgets('홈의 "더 보기"는 새 투표 목록(쌓이는 화면)으로 가고 뒤로 가면 홈이다', (tester) async {
    store = [
      poll(3, createdAt: '2026-12-03T10:00:00'),
      poll(2, createdAt: '2026-12-02T10:00:00'),
      poll(1, createdAt: '2026-12-01T10:00:00'),
    ];
    await start(tester);
    await tester.ensureVisible(text('더 보기'));
    await tester.tap(text('더 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsOneWidget);
    expect(find.byType(PollListView), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(SmashAppBar), findsOneWidget);
    expect(find.byType(PollListCard), findsNWidgets(3));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsNothing);
    expect(find.byType(HomePollCard), findsNWidgets(2));
  });

  testWidgets('홈 카드의 "결과 보기"는 새 결과 시트를 열고 GET /polls/{id}로 받는다', (
    tester,
  ) async {
    store = [poll(1, voted: 10)];
    await start(tester);
    http.requests.clear();
    await tester.ensureVisible(text('결과 보기'));
    await tester.tap(text('결과 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(SmashSheetFrame), findsOneWidget);
    expect(text('투표 결과'), findsOneWidget);
    expect(gets(), ['/polls/1']);
  });

  testWidgets('홈 카드에서 투표하면 투표 목록에 "투표했어요"로 반영되고, 다시 투표하면 원래대로 돌아온다', (
    tester,
  ) async {
    store = [poll(1)];
    await start(tester);
    await tester.ensureVisible(text('토요일'));
    await tester.tap(text('토요일'));
    await tester.pumpAndSettle();
    await goPolls(tester);
    expect(text('투표했어요'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsNothing);
    await tester.ensureVisible(text('다시 투표'));
    await tester.tap(text('다시 투표'));
    await tester.pumpAndSettle();
    expect(
      http.requests.any(
        (r) => r.method == 'DELETE' && r.path.endsWith('/polls/1/vote'),
      ),
      isTrue,
    );
    await goPolls(tester);
    expect(text('투표해 주세요'), findsOneWidget);
  });

  testWidgets('임원: 투표를 만들면 목록에 보이고 홈의 진행 중인 투표에도 바로 보인다', (tester) async {
    store = [poll(1, title: '기존 투표')];
    await start(tester, admin: true);
    await goPolls(tester);
    await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollCreatePage), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '새 투표 제목');
    await tester.enterText(fields.at(2), '가');
    await tester.enterText(fields.at(3), '나');
    await tester.ensureVisible(find.widgetWithText(SmashButton, '등록'));
    await tester.tap(find.widgetWithText(SmashButton, '등록'));
    await tester.pumpAndSettle();
    expect(find.byType(PollCreatePage), findsNothing);
    expect(text('새 투표 제목'), findsOneWidget, reason: '목록에 새 투표');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsNothing);
    expect(text('새 투표 제목'), findsOneWidget, reason: '홈에도 새 투표');
  });

  testWidgets('부원에게는 "투표 만들기"와 "투표 종료하기"가 없고 임원에게는 있다', (tester) async {
    store = [poll(1)];
    await start(tester);
    await goPolls(tester);
    expect(find.widgetWithText(SmashButton, '투표 만들기'), findsNothing);
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
    expect(text('투표 종료하기'), findsNothing);
  });

  testWidgets('임원: 상세의 투표 종료하기 → 확인 → 종료로 바뀌고 홈에서 사라진다', (tester) async {
    store = [poll(1, title: '곧 닫을 투표')];
    await start(tester, admin: true);
    await goPolls(tester);
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
    await tester.ensureVisible(text('투표 종료하기'));
    await tester.tap(text('투표 종료하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '종료'));
    await tester.pumpAndSettle();
    expect(text('임원이 투표를 종료했어요. 결과만 볼 수 있어요'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(text('마감된 투표'), findsOneWidget, reason: '목록에서 마감된 구역으로 간다');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListPage), findsNothing);
    expect(
      find.byType(HomePollCard),
      findsNothing,
      reason: '홈의 진행 중인 투표에서 사라진다',
    );
  });

  group('투표자 보기', () {
    testWidgets('상세: 기명 투표의 "투표자 보기"가 시트를 열고 칩으로 선택지를 바꾸며, 서버를 더 부르지 않는다', (
      tester,
    ) async {
      store = [
        poll(
          1,
          voters: const [
            ['김하늘', '박바다'],
            ['이구름'],
          ],
        ),
      ];
      await start(tester);
      await goPolls(tester);
      await tester.tap(find.byType(PollListCard));
      await tester.pumpAndSettle();
      expect(text('김하늘'), findsNothing, reason: '선택지 줄에는 이름이 없다');
      http.requests.clear();
      await tester.ensureVisible(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.tap(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('김하늘'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashChip, '일요일 1명'));
      await tester.pumpAndSettle();
      expect(text('이구름'), findsOneWidget);
      expect(text('김하늘'), findsNothing);
      expect(http.requests, isEmpty, reason: '이미 받은 이름만 쓴다');
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
    });

    testWidgets('상세: 익명 투표에는 단추가 없다', (tester) async {
      store = [poll(1, anonymous: true)];
      await start(tester);
      await goPolls(tester);
      await tester.tap(find.byType(PollListCard));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
    });

    testWidgets('홈의 결과 시트: 투표자 시트를 위에 열고 닫으면 결과 시트가 그대로 남는다', (tester) async {
      store = [
        poll(
          1,
          voted: 10,
          voters: const [
            ['테스트'],
            [],
          ],
        ),
      ];
      await start(tester);
      await tester.ensureVisible(text('결과 보기'));
      await tester.tap(text('결과 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNWidgets(2));
      expect(
        text(pollMyOptionLabel),
        findsOneWidget,
        reason: '내가 투표한 선택지로 시작한다',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('투표 결과'), findsOneWidget);
    });
  });
}
