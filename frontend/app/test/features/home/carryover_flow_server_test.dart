import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/features/home/page/carryover_sheet.dart';
import 'package:app/features/home/page/travel_sheet.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 이월 시트와 이동 방법 시트가 보내는 서버 호출이 예전 화면과 같다 (진짜 `ActivityNotifier` + 가짜 서버).
/// 경로, 방식, 보내는 값, 실패 때의 동작을 고정한다.
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> activity({String? travel, String? response}) => {
    'activityId': 1,
    'activityDate': '2026-11-26',
    'groupId': 1,
    'groupLabel': '수 1-3시',
    'activityType': 'REGULAR',
    'isMyGroup': true,
    'availableButtons': ['CARRYOVER', 'OTHER_GROUP'],
    'myParticipation': response == null
        ? null
        : {'participationId': 10, 'type': response, 'travelType': travel},
    'voteClosed': false,
  };

  ResponseBody ok([Object? data]) =>
      jsonResponse(200, {'success': true, 'data': data ?? []});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  const candidates = [
    {'targetActivityId': 9, 'date': '2026-11-30', 'status': 'FUTURE'},
    {'targetActivityId': 7, 'date': '2026-11-19', 'status': 'PAST_ABSENT'},
  ];

  late FakeHttpAdapter http;
  late ProviderContainer container;
  bool? carryoverResult;

  Future<void> open(
    WidgetTester tester,
    Future<ResponseBody> Function(RequestOptions o) handler, {
    required bool carryover,
    String? travel,
    String? response,
  }) async {
    http = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = http;
    carryoverResult = null;
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) {
                  container = ProviderScope.containerOf(context);
                  return TextButton(
                    onPressed: () async {
                      if (carryover) {
                        carryoverResult = await showCarryoverSheet(
                          context,
                          activityId: 1,
                          activityDate: '2026-11-26',
                          groupLabel: '수 1-3시',
                        );
                      } else {
                        await showTravelTypeSheet(context, activityId: 1);
                      }
                    },
                    child: const Text('열기'),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    // 활동 목록을 먼저 받아 둔다 (카드가 보이는 값)
    await tester.runAsync(
      () => container.read(activityProvider.notifier).loadTodayActivities(),
    );
    http.requests.clear();
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  List<String> calls() => [
    for (final r in http.requests) '${r.method} ${r.path}',
  ];

  group('이월', () {
    ResponseBody periodOf(Map<String, Object?> period) => ok({
      'today': '2026-11-26',
      'items': [],
      'periods': [period],
    });
    ResponseBody november() => periodOf(periodJson('2026-11-01', '2026-11-30'));
    const opened = [
      'GET /me/activities/1/carryover-candidates',
      'GET /me/participations',
    ];

    Future<ResponseBody> server(RequestOptions o) async {
      if (o.path.endsWith('/carryover-candidates')) return ok(candidates);
      if (o.path.endsWith('/participation')) return ok();
      if (o.path.endsWith('/me/participations')) return november();
      if (o.path.endsWith('/today')) {
        return ok([activity(response: 'CARRYOVER')]);
      }
      return err(404, 'NOT_FOUND');
    }

    testWidgets('열면 GET carryover-candidates로 후보를 가져온다 (이 활동의 경로)', (
      tester,
    ) async {
      await open(tester, server, carryover: true);
      expect(calls(), opened);
      expect(find.text('11월 30일 (월)'), findsOneWidget);
      expect(find.text('11월 19일 (목)'), findsOneWidget);
    });

    testWidgets('고르기만 하고 닫으면 후보 조회 말고는 서버를 부르지 않는다', (tester) async {
      await open(tester, server, carryover: true);
      await tester.tap(find.text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(calls(), opened);
      expect(carryoverResult, isFalse);
    });

    testWidgets(
      '이월하기는 POST participation에 type CARRYOVER와 targetActivityId만 보내고, 이어서 오늘 활동을 다시 받는다',
      (tester) async {
        await open(tester, server, carryover: true);
        await tester.tap(find.text('11월 19일 (목)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
        await tester.pumpAndSettle();
        final post = http.requests.firstWhere((r) => r.method == 'POST');
        expect(post.path, endsWith('/me/activities/1/participation'));
        expect(post.data, {'type': 'CARRYOVER', 'targetActivityId': 7});
        expect(calls(), [
          ...opened,
          'POST /me/activities/1/participation',
          'GET /me/activities/today',
        ]);
        expect(carryoverResult, isTrue);
        expect(
          container
              .read(activityProvider)
              .activities
              .single
              .myParticipation!
              .type,
          'CARRYOVER',
          reason: '카드가 이월 응답으로 바뀐다',
        );
      },
    );

    testWidgets(
      'INVALID_CARRYOVER_TARGET: 시트가 남고 안내하며 후보를 다시 받는다 (홈 스낵바로는 알리지 않는다)',
      (tester) async {
        await open(tester, (o) async {
          if (o.path.endsWith('/participation')) {
            return err(400, 'INVALID_CARRYOVER_TARGET');
          }
          if (o.path.endsWith('/today')) return ok([activity()]);
          if (o.path.endsWith('/me/participations')) return november();
          return ok(candidates);
        }, carryover: true);
        await tester.tap(find.text('11월 19일 (목)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
        await tester.pumpAndSettle();
        expect(find.text('이월할 수 없는 날짜예요. 다시 골라 주세요.'), findsOneWidget);
        expect(find.text('이월할 날짜를 골라 주세요'), findsOneWidget);
        expect(
          calls().where((c) => c.endsWith('carryover-candidates')).length,
          2,
          reason: '후보를 다시 받았다',
        );
        final state = container.read(activityProvider);
        expect(state.failureSeq, 0, reason: '시트 안에서 알렸으므로 홈 스낵바 신호는 없다');
        expect(carryoverResult, isNull);
      },
    );

    testWidgets('후보 조회가 실패하면 다시 시도할 수 있고, 다시 시도하면 GET을 다시 부른다', (tester) async {
      var fail = true;
      await open(tester, (o) async {
        if (o.path.endsWith('/carryover-candidates')) {
          return fail ? err(500, 'SERVER_ERROR') : ok(candidates);
        }
        return ok();
      }, carryover: true);
      expect(find.text('이월할 활동을 불러오지 못했어요'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(
        calls().where((c) => c.endsWith('carryover-candidates')).length,
        2,
      );
      expect(find.text('11월 30일 (월)'), findsOneWidget);
    });

    testWidgets('보장 기간은 이 활동의 날짜 하루로 묻고, 회차이면 그 날짜 범위로 안내한다', (tester) async {
      await open(tester, (o) async {
        if (o.path.endsWith('/me/participations')) {
          return periodOf(
            periodJson('2026-11-09', '2026-12-11', round: '2차 회비'),
          );
        }
        return ok(candidates);
      }, carryover: true);
      final r = http.requests.firstWhere(
        (r) => r.path.endsWith('/me/participations'),
      );
      expect(r.queryParameters, {'from': '2026-11-26', 'to': '2026-11-26'});
      expect(find.text('11월 9일 ~ 12월 11일 안에서 보충할 수 있어요'), findsOneWidget);
    });

    testWidgets('보장 기간을 받지 못해도 후보는 고를 수 있고, 달이라고 단정하지 않는다', (tester) async {
      await open(tester, (o) async {
        if (o.path.endsWith('/me/participations')) return err(500, 'X');
        return ok(candidates);
      }, carryover: true);
      expect(find.text('11월 30일 (월)'), findsOneWidget);
      expect(find.text('같은 활동 기간 안에서 보충할 수 있어요'), findsOneWidget);
    });

    testWidgets('화면을 연 사이 회차가 생겨 거절되면 후보와 기간을 다시 받고 이유를 알린다', (tester) async {
      var changed = false;
      await open(tester, (o) async {
        if (o.path.endsWith('/participation')) {
          changed = true;
          return err(400, 'INVALID_CARRYOVER_TARGET');
        }
        if (o.path.endsWith('/today')) return ok([activity()]);
        if (o.path.endsWith('/me/participations')) {
          return changed
              ? periodOf(periodJson('2026-11-23', '2026-12-31', round: '2차 회비'))
              : november();
        }
        return ok(changed ? [candidates.first] : candidates);
      }, carryover: true);
      expect(find.text('같은 달 안에서 보충할 수 있어요'), findsOneWidget);
      await tester.tap(find.text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
      await tester.pumpAndSettle();
      expect(find.text(carryoverPeriodChanged), findsOneWidget);
      expect(find.text('11월 23일 ~ 12월 31일 안에서 보충할 수 있어요'), findsOneWidget);
      expect(find.text('11월 19일 (목)'), findsNothing, reason: '새 후보에 없다');
      expect(find.text('11월 30일 (월)'), findsOneWidget);
    });

    testWidgets('후보가 없는 날: 빈 안내만 보이고 이월하기는 없다 (서버가 빈 목록을 준다)', (tester) async {
      await open(tester, (o) async => ok(), carryover: true);
      expect(find.text('이월할 수 있는 활동이 없어요'), findsOneWidget);
      expect(find.text('이월하기'), findsNothing);
    });

    testWidgets('다시 열면 앞서 열었을 때의 후보가 남아 보이지 않는다', (tester) async {
      var round = 0;
      await open(tester, (o) async {
        if (o.path.endsWith('/carryover-candidates')) {
          round++;
          return round == 1 ? ok(candidates) : ok();
        }
        return ok();
      }, carryover: true);
      expect(find.text('11월 19일 (목)'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('11월 19일 (목)'), findsNothing);
      expect(find.text('이월할 수 있는 활동이 없어요'), findsOneWidget);
    });
  });

  group('이동 방법', () {
    testWidgets(
      '같이 가요 → PATCH travel-type {travelType: TOGETHER}, 카드 값이 바뀌고 시트가 닫힌다',
      (tester) async {
        await open(
          tester,
          (o) async => o.path.endsWith('/today')
              ? ok([activity(response: 'REGULAR')])
              : ok(),
          carryover: false,
        );
        await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
        await tester.pumpAndSettle();
        final patch = http.requests.single;
        expect(patch.method, 'PATCH');
        expect(patch.path, endsWith('/me/activities/1/travel-type'));
        expect(patch.data, {'travelType': 'TOGETHER'});
        expect(
          container
              .read(activityProvider)
              .activities
              .single
              .myParticipation!
              .travelType,
          'TOGETHER',
        );
        expect(find.byType(SmashSheetFrame), findsNothing);
      },
    );

    testWidgets('따로 가요 → ALONE', (tester) async {
      await open(
        tester,
        (o) async => o.path.endsWith('/today')
            ? ok([activity(response: 'REGULAR')])
            : ok(),
        carryover: false,
      );
      await tester.tap(find.widgetWithText(SmashButton, '따로 가요'));
      await tester.pumpAndSettle();
      expect(http.requests.single.data, {'travelType': 'ALONE'});
    });

    testWidgets('실패하면 카드 값이 되돌아가고 시트 안에 알린다 (홈 스낵바로는 알리지 않는다)', (tester) async {
      await open(
        tester,
        (o) async => o.path.endsWith('/today')
            ? ok([activity(response: 'REGULAR', travel: 'ALONE')])
            : err(400, 'NOT_PARTICIPATED'),
        carryover: false,
      );
      await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
      await tester.pumpAndSettle();
      expect(find.text('먼저 참여를 응답해 주세요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      final state = container.read(activityProvider);
      expect(state.failureSeq, 0);
      expect(
        state.activities.single.myParticipation!.travelType,
        'ALONE',
        reason: '낙관적으로 바꿨던 값이 되돌아갔다',
      );
    });
  });
}
