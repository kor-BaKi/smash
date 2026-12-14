import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity_admin.dart';
import 'package:app/features/activity_admin/activity_day_page.dart';
import 'package:app/features/activity_admin/activity_day_provider.dart';
import 'package:app/features/home/model/activity_admin_model.dart';
import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 지난 날짜 활동은 참여 현황과 사진만 (서버가 준 오늘 기준). 오늘과 앞날은 그대로
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ActivitySummaryItem act(
    int id, {
    String date = '2026-12-10',
    bool cancelled = false,
    String type = 'REGULAR',
  }) => ActivitySummaryItem(
    activityId: id,
    activityDate: date,
    groupLabel: id == 1 ? '목 1-3시' : '목 3-5시',
    activityType: type,
    isCancelled: cancelled,
    summary: ActivitySummary(
      regular: 5,
      carryover: 1,
      otherGroup: 0,
      freeAttend: 0,
      absent: 2,
    ),
  );

  Map<String, Object?> json(ActivitySummaryItem a) => {
    'activityId': a.activityId,
    'activityDate': a.activityDate,
    'groupLabel': a.groupLabel,
    'activityType': a.activityType,
    'isCancelled': a.isCancelled,
    'summary': {
      'regular': 5,
      'carryover': 1,
      'otherGroup': 0,
      'freeAttend': 0,
      'absent': 2,
    },
  };

  /// 서버가 "오늘"을 응답 머리글로 알려 주는 가짜 서버 (UTC 03:00 = 한국 12:00)
  FakeHttpAdapter serve({
    required String serverDate,
    required List<ActivitySummaryItem> Function(String? date) items,
  }) {
    final http = FakeHttpAdapter((o) async {
      if (o.method == 'PATCH') return jsonResponse(200, {'success': true});
      final date = o.queryParameters['date'] as String?;
      return ResponseBody.fromString(
        jsonEncode({
          'success': true,
          'data': [for (final a in items(date)) json(a)],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'date': ['$serverDate 03:00:00 GMT'],
        },
      );
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  ActivityDayState state(
    List<ActivitySummaryItem> items,
    DateTime date,
    DateTime? today,
  ) => ActivityDayState(
    phase: DayPhase.ready,
    selectedDate: date,
    serverToday: today,
    activities: items,
  );

  Future<void> open(WidgetTester tester, ActivityDayState s) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activityDayProvider.overrideWith(
            (r) => FakeActivityDayNotifier(initial: s),
          ),
        ],
        child: MaterialApp(home: const ActivityDayPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder b(String label) => find.widgetWithText(SmashButton, label);
  const changeLabels = ['활동 취소', '활동 복구', '자유 활동으로 바꾸기', '정규 활동으로 바꾸기'];

  group('화면', () {
    testWidgets('지난 날짜: 정규, 자유, 취소된 활동 모두 참여 현황과 사진만 있고 안내가 있다', (
      tester,
    ) async {
      final items = [
        act(1, date: '2026-12-03'),
        act(2, date: '2026-12-03', type: 'FREE'),
        act(3, date: '2026-12-03', cancelled: true),
      ];
      await open(
        tester,
        state(items, DateTime(2026, 12, 3), DateTime(2026, 12, 10)),
      );
      expect(b('참여 현황'), findsNWidgets(3));
      expect(b('사진'), findsNWidgets(3));
      for (final l in changeLabels) {
        expect(b(l), findsNothing, reason: l);
      }
      expect(find.text('지난 활동은 바꿀 수 없어요.'), findsNWidgets(3));
      expect(find.text('취소됨'), findsOneWidget, reason: '취소 표시는 그대로');
    });

    testWidgets('오늘과 앞날: 기존 버튼이 그대로 있고 안내가 없다', (tester) async {
      for (final day in [DateTime(2026, 12, 10), DateTime(2026, 12, 11)]) {
        await open(
          tester,
          state([act(1), act(2, cancelled: true)], day, DateTime(2026, 12, 10)),
        );
        expect(b('활동 취소'), findsOneWidget, reason: '$day');
        expect(b('자유 활동으로 바꾸기'), findsOneWidget);
        expect(b('활동 복구'), findsOneWidget);
        expect(b('참여 현황'), findsNWidgets(2));
        expect(b('사진'), findsNWidgets(2));
        expect(find.textContaining('바꿀 수 없어요'), findsNothing);
      }
    });

    testWidgets('서버의 오늘을 아직 모르면 바꾸기를 잠그고 이유를 알린다 (참여 현황과 사진은 된다)', (
      tester,
    ) async {
      await open(tester, state([act(1)], DateTime(2026, 12, 10), null));
      for (final l in changeLabels) {
        expect(b(l), findsNothing, reason: l);
      }
      expect(b('참여 현황'), findsOneWidget);
      expect(find.textContaining('오늘 날짜를 확인하지 못해서'), findsOneWidget);
      expect(find.textContaining('지난 활동'), findsNothing);
    });
  });

  group('서버 오늘 기준 (기기 날짜와 무관)', () {
    test('서버가 먼 과거를 오늘이라 하면 그보다 뒤 날짜는 기기 날짜와 상관없이 바꿀 수 있다', () async {
      serve(
        serverDate: 'Wed, 01 Jan 2020',
        items: (d) => [act(1, date: d ?? '2020-01-01')],
      );
      final n = ActivityDayNotifier();
      await n.load();
      expect(n.state.serverToday, DateTime(2020, 1, 1));
      await n.openDate(DateTime(2020, 1, 3)); // 기기 날짜(지금)로 보면 지난 날짜이다
      expect(n.state.isPast, isFalse);
      expect(n.state.canChange, isTrue);
      await n.openDate(DateTime(2019, 12, 30));
      expect(n.state.isPast, isTrue);
      expect(n.state.canChange, isFalse);
    });

    test('서버가 먼 미래를 오늘이라 하면 그보다 앞 날짜는 기기 날짜와 상관없이 지난 날짜이다', () async {
      serve(
        serverDate: 'Fri, 01 Jan 2100',
        items: (d) => [act(1, date: d ?? '2100-01-01')],
      );
      final n = ActivityDayNotifier();
      await n.load();
      await n.openDate(DateTime(2099, 12, 31)); // 기기 날짜(지금)로 보면 앞날이다
      expect(n.state.isPast, isTrue);
      expect(n.state.canChange, isFalse);
    });

    test('지난 날짜에서는 notifier도 취소와 전환을 보내지 않는다 (서버 호출 불변: PATCH 없음)', () async {
      final http = serve(
        serverDate: 'Thu, 10 Dec 2026',
        items: (d) => [act(1, date: d ?? '2026-12-10')],
      );
      final n = ActivityDayNotifier();
      await n.load();
      await n.openDate(DateTime(2026, 12, 3));
      http.requests.clear();
      expect(await n.setCancelled(1, true), DayActionResult.ignored);
      expect(await n.setType(1, 'FREE'), DayActionResult.ignored);
      expect(http.requests, isEmpty);
    });

    test('오늘 날짜에서는 요청 경로와 본문이 그대로이다', () async {
      final http = serve(
        serverDate: 'Thu, 10 Dec 2026',
        items: (d) => [act(1, date: d ?? '2026-12-10')],
      );
      final n = ActivityDayNotifier();
      await n.load();
      await n.setCancelled(1, true);
      final patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(patch.path.split('/api/v1').last, '/admin/activities/1');
      expect(patch.data, {'isCancelled': true});
    });

    test('서버의 오늘을 모르면(응답 머리글도 활동도 없음) 바꾸지 않는다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => jsonResponse(200, {'success': true, 'data': <Object?>[]}),
      );
      final n = ActivityDayNotifier();
      await n.load();
      expect(n.state.serverToday, isNull);
      expect(n.state.canChange, isFalse);
    });
  });

  group('자정을 넘길 때', () {
    test('다시 받으면 서버의 새 오늘로 갱신되어 어제 활동이 지난 날짜가 된다', () async {
      var serverDate = 'Thu, 10 Dec 2026';
      final http = FakeHttpAdapter((o) async {
        final d = o.queryParameters['date'] as String?;
        return ResponseBody.fromString(
          jsonEncode({
            'success': true,
            'data': [json(act(1, date: d ?? '2026-12-10'))],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'date': ['$serverDate 03:00:00 GMT'],
          },
        );
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      expect(n.state.canChange, isTrue);
      serverDate = 'Fri, 11 Dec 2026'; // 자정을 넘김
      await n.refresh();
      expect(n.state.serverToday, DateTime(2026, 12, 11));
      expect(n.state.selectedDate, DateTime(2026, 12, 10));
      expect(n.state.isPast, isTrue);
      expect(n.state.canChange, isFalse);
    });

    testWidgets('앱으로 돌아오면(복귀) 버튼이 정리된다', (tester) async {
      var serverDate = 'Thu, 10 Dec 2026';
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        final d = o.queryParameters['date'] as String?;
        return ResponseBody.fromString(
          jsonEncode({
            'success': true,
            'data': [json(act(1, date: d ?? '2026-12-10'))],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'date': ['$serverDate 03:00:00 GMT'],
          },
        );
      });
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp(home: const ActivityDayPage())),
      );
      await tester.pumpAndSettle();
      expect(b('활동 취소'), findsOneWidget);
      serverDate = 'Fri, 11 Dec 2026';
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(b('활동 취소'), findsNothing);
      expect(b('참여 현황'), findsOneWidget);
      expect(find.text('지난 활동은 바꿀 수 없어요.'), findsOneWidget);
    });
  });
}
