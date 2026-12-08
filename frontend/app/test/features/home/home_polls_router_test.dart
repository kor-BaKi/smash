import 'dart:async';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:app/features/home/widget/home_poll_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`(app.dart)와 진짜 `PollNotifier`로 본 홈의 투표 영역 (가짜 서버).
/// 열린 투표 조회, 투표와 다시 투표, 불러오는 중과 실패, 복귀와 당겨서 새로고침.
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late FakeActivityNotifier activities;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> poll(
    int id, {
    String title = '',
    int? voted,
    bool expired = false,
    String createdAt = '2026-12-01T10:00:00',
  }) => {
    'id': id,
    'title': title.isEmpty ? '투표 $id' : title,
    'description': null,
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': expired,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': createdAt,
    'myVotedOptionId': voted,
    'options': [
      {
        'id': id * 10,
        'content': '토요일',
        'orderIndex': 0,
        'voteCount': voted == id * 10 ? 1 : 0,
        'voters': [],
      },
      {
        'id': id * 10 + 1,
        'content': '일요일',
        'orderIndex': 1,
        'voteCount': voted == id * 10 + 1 ? 1 : 0,
        'voters': [],
      },
    ],
  };

  ResponseBody list(List<Map<String, Object?>> items) =>
      jsonResponse(200, {'success': true, 'data': items});
  ResponseBody one(Map<String, Object?> p) =>
      jsonResponse(200, {'success': true, 'data': p});
  ResponseBody fail() => jsonResponse(500, {
    'success': false,
    'error': {'code': 'SERVER_ERROR', 'message': '서버 문구'},
  });

  Future<void> start(
    WidgetTester tester,
    Future<ResponseBody> Function(RequestOptions o) handler, {
    bool settle = true,
  }) async {
    http = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = http;
    activities = FakeActivityNotifier(
      activities: [galleryActivity(group: '수 1-3시')],
    );
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryMemberWithGroup),
            ),
          ),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => activities),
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
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  List<RequestOptions> pollGets() => [
    for (final r in http.requests)
      if (r.method == 'GET' && r.path.endsWith('/polls')) r,
  ];

  Finder text(String t) => find.text(t);

  testWidgets('홈에 들어오면 GET /polls?status=open을 한 번 부르고 열린 투표가 카드로 보인다', (
    tester,
  ) async {
    await start(tester, (o) async => list([poll(2), poll(1)]));
    expect(pollGets().length, 1);
    expect(pollGets().single.queryParameters, {'status': 'open'});
    expect(find.byType(HomePollCard), findsNWidgets(2));
    expect(text('진행 중인 투표'), findsOneWidget);
    expect(find.byType(HomeActivityCard), findsOneWidget);
  });

  testWidgets('열린 투표가 없으면 투표 구역이 없고 활동 카드는 그대로이다', (tester) async {
    await start(tester, (o) async => list([]));
    expect(text('진행 중인 투표'), findsNothing);
    expect(find.byType(HomeActivityCard), findsOneWidget);
  });

  testWidgets('응답에 마감된 투표(isExpired)가 섞여 있으면 카드로 보이지 않는다 (서버가 계산한 값을 따른다)', (
    tester,
  ) async {
    await start(
      tester,
      (o) async => list([
        poll(3, title: '마감된 투표', expired: true),
        poll(1, title: '열린 투표'),
      ]),
    );
    expect(text('열린 투표'), findsOneWidget);
    expect(text('마감된 투표'), findsNothing);
  });

  testWidgets(
    '3개 이상이면 최신 2개와 "더 보기"(남는 개수는 받은 열린 투표 전체로 센다)이고, 더 보기는 옛 투표 목록으로 간다',
    (tester) async {
      final handle = tester.ensureSemantics();
      await start(
        tester,
        (o) async => o.path.endsWith('/polls')
            ? list([
                poll(3, createdAt: '2026-12-03T10:00:00'),
                poll(2, createdAt: '2026-12-02T10:00:00'),
                poll(1, createdAt: '2026-12-01T10:00:00'),
              ])
            : list([]),
      );
      expect(find.byType(HomePollCard), findsNWidgets(2));
      await tester.ensureVisible(text('더 보기'));
      await tester.pump();
      expect(
        find.bySemanticsLabel('투표 더 보기, 진행 중인 투표가 1개 더 있어요'),
        findsOneWidget,
      );
      await tester.tap(text('더 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollListPage), findsOneWidget);
      handle.dispose();
    },
  );

  group('불러오는 중과 실패 (활동 카드는 그대로)', () {
    testWidgets('불러오는 중에는 투표 자리 표시가 보이고 활동 카드는 이미 보인다', (tester) async {
      final gate = Completer<void>();
      final handle = tester.ensureSemantics();
      await start(tester, (o) async {
        await gate.future;
        return list([poll(1)]);
      }, settle: false);
      debugPrint(
        'DBG section=${find.byType(HomePollSection).evaluate().length} skel=${find.byType(SmashSkeleton).evaluate().length} head=${find.text('진행 중인 투표').evaluate().length}',
      );
      expect(find.bySemanticsLabel('투표를 불러오고 있어요'), findsOneWidget);
      expect(find.byType(HomeActivityCard), findsOneWidget);
      expect(find.byType(HomePollCard), findsNothing);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.byType(HomePollCard), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
      '불러오기에 실패하면 구역 안에 안내와 "다시 시도"가 뜨고 활동 카드는 그대로이며, 다시 시도하면 다시 부른다',
      (tester) async {
        var ok = false;
        await start(tester, (o) async => ok ? list([poll(1)]) : fail());
        expect(text('투표를 불러오지 못했어요'), findsOneWidget);
        expect(find.byType(HomeActivityCard), findsOneWidget);
        expect(find.byType(HomePollCard), findsNothing);
        expect(pollGets().length, 1);
        ok = true;
        await tester.tap(text('다시 시도'));
        await tester.pumpAndSettle();
        expect(pollGets().length, 2);
        expect(pollGets().last.queryParameters, {'status': 'open'});
        expect(text('투표를 불러오지 못했어요'), findsNothing);
        expect(find.byType(HomePollCard), findsOneWidget);
      },
    );
  });

  group('투표와 다시 투표', () {
    testWidgets(
      '선택지를 누르면 POST /polls/{id}/vote를 보내고 카드가 결과로 바뀐다, "다시 투표"는 DELETE로 응답을 지운다',
      (tester) async {
        await start(tester, (o) async {
          if (o.method == 'POST') return one(poll(1, voted: 10));
          if (o.method == 'DELETE') return one(poll(1));
          return list([poll(1)]);
        });
        await tester.ensureVisible(text('토요일'));
        await tester.tap(text('토요일'));
        await tester.pumpAndSettle();
        final post = http.requests.firstWhere((r) => r.method == 'POST');
        expect(post.path, endsWith('/polls/1/vote'));
        expect(post.data, {'optionId': 10});
        expect(text('다시 투표'), findsOneWidget);
        expect(find.byIcon(Icons.check_circle), findsWidgets);

        await tester.ensureVisible(text('다시 투표'));
        await tester.tap(text('다시 투표'));
        await tester.pumpAndSettle();
        expect(
          http.requests.any(
            (r) => r.method == 'DELETE' && r.path.endsWith('/polls/1/vote'),
          ),
          isTrue,
        );
        expect(text('다시 투표'), findsNothing, reason: '투표 전 카드로 돌아간다');
        // 다시 등록은 사용자가 고르면 한다 (단일 선택)
        expect(http.requests.where((r) => r.method == 'POST').length, 1);
      },
    );

    testWidgets('투표 뒤에 당겨서 새로고침해도 열린 투표 조회 값으로 카드가 맞다', (tester) async {
      var voted = false;
      await start(tester, (o) async {
        if (o.method == 'POST') {
          voted = true;
          return one(poll(1, voted: 10));
        }
        return list([poll(1, voted: voted ? 10 : null)]);
      });
      await tester.ensureVisible(text('토요일'));
      await tester.tap(text('토요일'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(pollGets().length, 2);
      expect(text('다시 투표'), findsOneWidget);
    });

    testWidgets('투표가 실패하면 알림이 뜨고 카드는 투표 전 그대로이다', (tester) async {
      await start(
        tester,
        (o) async => o.method == 'POST' ? fail() : list([poll(1)]),
      );
      await tester.ensureVisible(text('토요일'));
      await tester.tap(text('토요일'));
      await tester.pumpAndSettle();
      expect(text('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(text('다시 투표'), findsNothing);
    });
  });

  group('복귀와 당겨서 새로고침', () {
    testWidgets('앱이 다시 앞으로 돌아오면 활동과 함께 열린 투표를 다시 받는다 (화면은 그대로 두고 조용히)', (
      tester,
    ) async {
      var round = 0;
      await start(tester, (o) async {
        round++;
        return round == 1 ? list([poll(1, title: '처음 투표')]) : list([]);
      });
      expect(text('처음 투표'), findsOneWidget);
      final loadsBefore = activities.loadCalls.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(pollGets().length, 2);
      expect(pollGets().last.queryParameters, {'status': 'open'});
      expect(activities.loadCalls.length, greaterThan(loadsBefore));
      expect(text('처음 투표'), findsNothing, reason: '그 사이 마감되어 서버가 빼면 카드가 사라진다');
      expect(text('진행 중인 투표'), findsNothing);
    });

    testWidgets('복귀할 때 새로고침이 실패해도 보이던 투표는 그대로이고 알림이 없다', (tester) async {
      var round = 0;
      await start(tester, (o) async {
        round++;
        return round == 1 ? list([poll(1, title: '처음 투표')]) : fail();
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(text('처음 투표'), findsOneWidget);
      expect(text('투표를 불러오지 못했어요'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('당겨서 새로고침하면 활동과 열린 투표를 함께 다시 받는다', (tester) async {
      await start(tester, (o) async => list([poll(1)]));
      final loadsBefore = activities.loadCalls.length;
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(pollGets().length, 2);
      expect(activities.loadCalls.length, greaterThan(loadsBefore));
    });

    testWidgets('주기적으로 다시 받지 않는다 (시간이 지나도 호출이 늘지 않는다)', (tester) async {
      await start(tester, (o) async => list([poll(1)]));
      await tester.pump(const Duration(minutes: 30));
      expect(pollGets().length, 1);
    });
  });
}
