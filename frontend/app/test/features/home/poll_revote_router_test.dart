import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/schedule_tab.dart';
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

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`와 진짜 PollNotifier, 상태를 가진 가짜 서버로 본 "다시 투표":
/// 일정 탭의 투표에서 상세로 가서 바꾸고, 호출 순서(DELETE 다음 POST)와 실패별 화면, 홈과 목록 반영을 확인한다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;

  /// 서버가 가진 내 투표 (선택지 id, 없으면 null)
  int? serverVote = 10;
  bool serverClosed = false;
  bool failDelete = false;
  bool failPost = false;
  bool closeOnPost = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    serverVote = 10;
    serverClosed = false;
    failDelete = false;
    failPost = false;
    closeOnPost = false;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> poll() {
    final c0 = 3 + (serverVote == 10 ? 1 : 0);
    final c1 = 1 + (serverVote == 11 ? 1 : 0);
    return {
      'id': 1,
      'title': 'MT 날짜 정하기',
      'description': null,
      'isAnonymous': false,
      'isClosed': false,
      'isExpired': serverClosed,
      'closedAt': '2026-12-20T14:00:00',
      'createdAt': '2026-12-01T10:00:00',
      'myVotedOptionId': serverVote,
      'options': [
        {
          'id': 10,
          'content': '토요일',
          'orderIndex': 0,
          'voteCount': c0,
          'voters': serverVote == 10
              ? ['테스트', '하늘', '바다', '구름']
              : ['하늘', '바다', '구름'],
        },
        {
          'id': 11,
          'content': '일요일',
          'orderIndex': 1,
          'voteCount': c1,
          'voters': serverVote == 11 ? ['테스트', '별'] : ['별'],
        },
      ],
    };
  }

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Future<ResponseBody> server(RequestOptions o) async {
    final path = o.path;
    if (path.endsWith('/polls/1/vote')) {
      if (o.method == 'DELETE') {
        if (failDelete) return err(500, 'SERVER_ERROR');
        if (serverClosed) return err(400, 'POLL_CLOSED');
        serverVote = null;
        return ok(poll());
      }
      if (closeOnPost) {
        serverClosed = true;
        return err(400, 'POLL_CLOSED');
      }
      if (failPost) return err(500, 'SERVER_ERROR');
      serverVote = (o.data as Map)['optionId'] as int;
      return ok(poll());
    }
    if (o.method == 'GET' && path.endsWith('/polls/1')) return ok(poll());
    if (o.method == 'GET' && path.endsWith('/polls')) {
      return ok(
        serverClosed && o.queryParameters['status'] == 'open' ? [] : [poll()],
      );
    }
    return jsonResponse(404, {
      'success': false,
      'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
    });
  }

  Future<void> start(WidgetTester tester) async {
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
              initial: AuthState(user: galleryMemberWithGroup),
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

  Future<void> goDetail(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^일정, ')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSegmentedControl<ScheduleView>),
        matching: find.text('투표'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PollListCard));
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder text(String t) => find.text(t);
  List<String> voteCalls() => [
    for (final r in http.requests)
      if (r.path.endsWith('/polls/1/vote'))
        '${r.method} ${r.data ?? ''}'.trim(),
  ];

  Future<void> pickSunday(WidgetTester tester) async {
    await tester.tap(button('다시 투표'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashPollOptionRow, '일요일'));
    await tester.pumpAndSettle();
  }

  testWidgets('바꾸기: DELETE 다음 POST {optionId}를 이 순서로 부르고 화면과 서버가 같아진다', (
    tester,
  ) async {
    await start(tester);
    await goDetail(tester);
    expect(find.byType(PollDetailPage), findsOneWidget);
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(voteCalls(), ['DELETE', 'POST {optionId: 11}']);
    expect(serverVote, 11);
    expect(text('투표를 바꿨어요.'), findsOneWidget);
    final sunday = tester.widget<SmashPollOptionRow>(
      find.widgetWithText(SmashPollOptionRow, '일요일'),
    );
    expect(sunday.isMine, isTrue);
    expect(button('다시 투표'), findsOneWidget);
  });

  testWidgets('같은 선택지면 아무 호출도 만들지 않는다', (tester) async {
    await start(tester);
    await goDetail(tester);
    await tester.tap(button('다시 투표'));
    await tester.pumpAndSettle();
    await tester.tap(button('취소'));
    await tester.pumpAndSettle();
    expect(voteCalls(), isEmpty);
  });

  testWidgets('바꾼 뒤 뒤로 가면 목록에 바뀐 투표가 반영되어 있다 (목록을 다시 받는다)', (tester) async {
    await start(tester);
    await goDetail(tester);
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PollListCard), findsOneWidget);
    expect(text('투표했어요'), findsOneWidget);
    final gets = http.requests.where(
      (r) => r.method == 'GET' && r.path.endsWith('/polls'),
    );
    expect(gets.length, greaterThanOrEqualTo(2));
  });

  testWidgets('홈의 투표 카드에도 바뀐 투표가 반영된다 (같은 열린 투표 목록)', (tester) async {
    await start(tester);
    // 홈에서 시작: 내가 투표한 투표 카드 (결과 보기)
    expect(text('결과 보기'), findsOneWidget);
    await goDetail(tester);
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^홈, ')));
    await tester.pumpAndSettle();
    expect(text('결과 보기'), findsOneWidget, reason: '여전히 투표한 상태');
    await tester.ensureVisible(text('결과 보기'));
    await tester.tap(text('결과 보기'));
    await tester.pumpAndSettle();
    final sunday = tester.widget<SmashPollOptionRow>(
      find.widgetWithText(SmashPollOptionRow, '일요일').last,
    );
    expect(sunday.isMine, isTrue, reason: '결과 시트에도 바뀐 내 선택이 보인다');
  });

  testWidgets('DELETE가 실패하면 POST 없이 내 투표가 그대로이고 안내가 뜬다', (tester) async {
    await start(tester);
    await goDetail(tester);
    failDelete = true;
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(voteCalls(), ['DELETE']);
    expect(serverVote, 10);
    expect(text('투표를 바꾸지 못했어요. 내 투표는 그대로예요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    final saturday = tester.widget<SmashPollOptionRow>(
      find.widgetWithText(SmashPollOptionRow, '토요일'),
    );
    expect(saturday.isMine, isTrue);
  });

  testWidgets('DELETE 뒤 POST가 실패하면 서버에서 다시 받아 투표하지 않은 상태로 보이고 다시 투표할 수 있다', (
    tester,
  ) async {
    await start(tester);
    await goDetail(tester);
    failPost = true;
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(serverVote, isNull, reason: '서버에는 내 투표가 없다');
    expect(voteCalls().first, 'DELETE');
    expect(voteCalls()[1], startsWith('POST'));
    expect(
      http.requests
          .where((r) => r.method == 'GET' && r.path.endsWith('/polls/1'))
          .length,
      greaterThanOrEqualTo(2),
      reason: '실패 뒤 상세를 다시 받는다',
    );
    expect(text('투표를 바꾸지 못했어요. 지금은 투표하지 않은 상태예요. 다시 투표해 주세요.'), findsOneWidget);
    expect(text('하나만 고를 수 있어요'), findsOneWidget);
    // 다시 투표
    failPost = false;
    await tester.tap(find.widgetWithText(SmashPollOptionRow, '일요일'));
    await tester.pumpAndSettle();
    expect(serverVote, 11);
    expect(find.textContaining('투표하지 않은 상태예요'), findsNothing);
  });

  testWidgets('바꾸는 중 마감되면: 마감 안내와 결과만 보이고 단추가 없다', (tester) async {
    await start(tester);
    await goDetail(tester);
    closeOnPost = true;
    await pickSunday(tester);
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(serverVote, isNull);
    expect(find.textContaining('마감되어 바꾸지 못했어요'), findsOneWidget);
    expect(button('다시 투표'), findsNothing);
    expect(button('투표 바꾸기'), findsNothing);
  });

  testWidgets('이미 마감된 뒤 바꾸려 하면(DELETE를 서버가 마감으로 거절): 내 투표는 그대로이고 마감 화면이 된다', (
    tester,
  ) async {
    await start(tester);
    await goDetail(tester);
    await tester.tap(button('다시 투표'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashPollOptionRow, '일요일'));
    await tester.pumpAndSettle();
    serverClosed = true; // 화면은 아직 모르고 서버만 마감됐다
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(voteCalls(), ['DELETE']);
    expect(serverVote, 10);
    expect(text('투표가 마감되어 바꿀 수 없어요. 내 투표는 그대로예요.'), findsOneWidget);
    expect(button('다시 투표'), findsNothing);
    expect(button('투표 바꾸기'), findsNothing);
  });
}
