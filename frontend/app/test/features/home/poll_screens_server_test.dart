import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/poll_result_sheet.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 새 투표 화면이 보내는 서버 호출은 예전 화면과 같다: 경로, 방식, 보내는 값 (진짜 `PollNotifier` + 가짜 서버).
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

  Map<String, Object?> poll(int id, {int? voted, bool expired = false}) => {
    'id': id,
    'title': '투표 $id',
    'description': null,
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': expired,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': '2026-12-01T10:00:00',
    'myVotedOptionId': voted,
    'options': [
      {
        'id': id * 10,
        'content': '토요일',
        'orderIndex': 0,
        'voteCount': 1,
        'voters': <String>[],
      },
      {
        'id': id * 10 + 1,
        'content': '일요일',
        'orderIndex': 1,
        'voteCount': 0,
        'voters': <String>[],
      },
    ],
  };

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Future<void> open(
    WidgetTester tester,
    Widget page,
    Future<ResponseBody> Function(RequestOptions o) handler, {
    UserInfo? user,
  }) async {
    http = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1400);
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
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          locale: const Locale('ko', 'KR'),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> calls() => [
    for (final r in http.requests)
      '${r.method} ${r.path.replaceFirst(RegExp(r'^.*?/(admin/)?polls'), r.path.contains('/admin/') ? '/admin/polls' : '/polls')}'
          '${r.queryParameters.isEmpty ? '' : '?${r.uri.query}'}',
  ];

  testWidgets('목록: GET /polls (쿼리 없이 전체)로 받는다', (tester) async {
    await open(
      tester,
      const PollListPage(),
      (o) async => ok([poll(1), poll(2, expired: true)]),
    );
    expect(calls(), ['GET /polls']);
    expect(find.byType(PollListCard), findsNWidgets(2));
  });

  testWidgets('목록: 불러오기가 실패하면 실패 화면이고 다시 시도하면 같은 호출을 다시 한다', (tester) async {
    var fail = true;
    await open(
      tester,
      const PollListPage(),
      (o) async => fail ? err(500, 'SERVER_ERROR') : ok([poll(1)]),
    );
    expect(find.text('투표를 불러오지 못했어요'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(calls(), ['GET /polls', 'GET /polls']);
    expect(find.byType(PollListCard), findsOneWidget);
  });

  testWidgets('목록: 카드를 누르면 GET /polls/{id}로 상세를 받고, 돌아오면 목록을 다시 받는다', (
    tester,
  ) async {
    await open(tester, const PollListPage(), (o) async {
      if (o.path.endsWith('/polls/7')) return ok(poll(7));
      return ok([poll(7)]);
    });
    http.requests.clear();
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
    expect(calls(), ['GET /polls/7']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls(), ['GET /polls/7', 'GET /polls']);
  });

  testWidgets('상세: 선택지를 누르면 POST /polls/{id}/vote {optionId}를 보낸다', (
    tester,
  ) async {
    await open(tester, const PollDetailPage(pollId: 3), (o) async {
      if (o.method == 'POST') return ok(poll(3, voted: 30));
      return ok(poll(3));
    });
    http.requests.clear();
    await tester.tap(find.text('토요일'));
    await tester.pumpAndSettle();
    final r = http.requests.single;
    expect(r.method, 'POST');
    expect(r.path, endsWith('/polls/3/vote'));
    expect(r.data, {'optionId': 30});
    expect(find.text('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('상세: 투표가 실패하면 알림이 뜬다', (tester) async {
    await open(tester, const PollDetailPage(pollId: 3), (o) async {
      if (o.method == 'POST') return err(400, 'POLL_CLOSED');
      return ok(poll(3));
    });
    await tester.tap(find.text('토요일'));
    await tester.pumpAndSettle();
    expect(find.text('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
  });

  testWidgets(
    '상세(임원): 투표 종료하기는 확인 뒤에 PATCH /admin/polls/{id}/close를 보내고 목록과 열린 투표와 상세를 다시 받는다',
    (tester) async {
      var closed = false;
      await open(tester, const PollDetailPage(pollId: 3), (o) async {
        if (o.method == 'PATCH') {
          closed = true;
          return ok(null);
        }
        if (o.path.endsWith('/polls/3')) {
          final p = poll(3, expired: closed);
          p['isClosed'] = closed;
          return ok(p);
        }
        return ok([poll(3, expired: closed)]);
      }, user: galleryAdminWithGroup);
      http.requests.clear();
      await tester.ensureVisible(find.text('투표 종료하기'));
      await tester.tap(find.text('투표 종료하기'));
      await tester.pumpAndSettle();
      expect(http.requests, isEmpty, reason: '확인 전에는 보내지 않는다');
      await tester.tap(find.widgetWithText(SmashButton, '종료'));
      await tester.pumpAndSettle();
      expect(calls().first, 'PATCH /admin/polls/3/close');
      expect(
        calls(),
        containsAll(['GET /polls', 'GET /polls?status=open', 'GET /polls/3']),
      );
      expect(find.text('임원이 투표를 종료했어요. 결과만 볼 수 있어요'), findsOneWidget);
    },
  );

  testWidgets('결과 시트: 열면 GET /polls/{id}로 받는다', (tester) async {
    await open(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPollResultSheet(context, pollId: 5),
            child: const Text('열기'),
          ),
        ),
      ),
      (o) async => ok(poll(5, voted: 50)),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(calls(), ['GET /polls/5']);
    expect(find.text('투표 결과'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  group('투표 만들기 POST /admin/polls', () {
    Future<void> fillAndSubmit(WidgetTester tester, {String desc = ''}) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'MT 날짜 정하기');
      if (desc.isNotEmpty) await tester.enterText(fields.at(1), desc);
      await tester.enterText(fields.at(2), '토요일');
      await tester.enterText(fields.at(3), '일요일');
      await tester.ensureVisible(find.widgetWithText(SmashButton, '등록'));
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
    }

    Future<void> openFromList(
      WidgetTester tester,
      Future<ResponseBody> Function(RequestOptions) h,
    ) async {
      await open(tester, const PollListPage(), h, user: galleryAdminWithGroup);
      await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsOneWidget);
      http.requests.clear();
    }

    testWidgets(
      '설명이 없으면 description을 보내지 않는다 (제목, isAnonymous, options, sendNotification만, 마감 없음)',
      (tester) async {
        await openFromList(
          tester,
          (o) async => o.method == 'POST' ? ok(poll(9)) : ok([poll(9)]),
        );
        await fillAndSubmit(tester);
        final post = http.requests.firstWhere((r) => r.method == 'POST');
        expect(post.path, endsWith('/admin/polls'));
        expect(post.data, {
          'title': 'MT 날짜 정하기',
          'isAnonymous': false,
          'options': ['토요일', '일요일'],
          'sendNotification': true,
        });
      },
    );

    testWidgets('설명이 있으면 description을 함께 보낸다', (tester) async {
      await openFromList(
        tester,
        (o) async => o.method == 'POST' ? ok(poll(9)) : ok([poll(9)]),
      );
      await fillAndSubmit(tester, desc: '가능한 날짜를 골라 주세요');
      final post = http.requests.firstWhere((r) => r.method == 'POST');
      expect((post.data as Map)['description'], '가능한 날짜를 골라 주세요');
    });

    testWidgets('성공하면 화면이 닫히고 목록과 열린 투표를 다시 받는다', (tester) async {
      await openFromList(
        tester,
        (o) async => o.method == 'POST' ? ok(poll(9)) : ok([poll(9)]),
      );
      await fillAndSubmit(tester);
      expect(find.byType(PollCreatePage), findsNothing);
      final gets = calls().where((c) => c.startsWith('GET')).toList();
      expect(gets, contains('GET /polls?status=open'));
      expect(
        gets.where((c) => c == 'GET /polls').length,
        greaterThanOrEqualTo(1),
      );
    });

    testWidgets('서버가 거절하면 화면이 남고 안내가 뜬다', (tester) async {
      await openFromList(
        tester,
        (o) async =>
            o.method == 'POST' ? err(400, 'INVALID_INPUT') : ok([poll(9)]),
      );
      await fillAndSubmit(tester);
      expect(find.byType(PollCreatePage), findsOneWidget);
      expect(find.text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('입력 확인에서 걸리면 서버를 부르지 않는다', (tester) async {
      await openFromList(tester, (o) async => ok([poll(9)]));
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(http.requests, isEmpty);
    });
  });
}
