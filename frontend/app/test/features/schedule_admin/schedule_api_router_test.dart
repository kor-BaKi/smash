import 'dart:convert';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/schedule_admin/schedule_admin_page.dart';
import 'package:app/features/schedule_admin/schedule_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 정규활동 요일의 서버 호출(실제 ApiClient, 네트워크만 가짜)과, 실제 routerProvider로 운영 탭에서 열어 저장하는 흐름
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late List<Map<String, dynamic>> rows;
  Map<String, dynamic>? lastPutBody;

  List<Map<String, dynamic>> tenRows({bool groupExists = true}) {
    final list = <Map<String, dynamic>>[];
    var id = 1;
    for (final d in ['MON', 'TUE', 'WED', 'THU', 'FRI']) {
      for (final s in ['SLOT_13_15', 'SLOT_15_17']) {
        list.add({
          'id': id++,
          'dayOfWeek': d,
          'timeSlot': s,
          'isActive': true,
          'groupExists': groupExists,
        });
      }
    }
    return list;
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    rows = tenRows();
    lastPutBody = null;
    adapter = FakeHttpAdapter((o) async {
      if (o.path.endsWith('/admin/activity-schedules')) {
        if (o.method == 'GET') {
          return jsonResponse(200, {'success': true, 'data': rows});
        }
        if (o.method == 'PUT') {
          lastPutBody = o.data as Map<String, dynamic>;
          for (final item in (lastPutBody!['schedules'] as List)) {
            for (final r in rows) {
              if (r['dayOfWeek'] == item['dayOfWeek'] &&
                  r['timeSlot'] == item['timeSlot']) {
                r['isActive'] = item['isActive'];
              }
            }
          }
          return jsonResponse(200, {'success': true, 'data': null});
        }
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = adapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  group('ApiScheduleRemote (실제 ApiClient)', () {
    test(
      'GET: 응답을 칸으로 읽고 groupExists가 없으면 조가 없는 것으로 본다. 모양이 어긋난 항목은 건너뛴다',
      () async {
        rows = [
          {
            'id': 1,
            'dayOfWeek': 'MON',
            'timeSlot': 'SLOT_13_15',
            'isActive': true,
            'groupExists': true,
          },
          {
            'id': 2,
            'dayOfWeek': 'MON',
            'timeSlot': 'SLOT_15_17',
            'isActive': false,
          },
          {'id': 'x', 'dayOfWeek': 'TUE'},
        ];
        final slots = await const ApiScheduleRemote().fetch();
        expect(slots.length, 2);
        expect(slots[0].groupExists, isTrue);
        expect(slots[1].groupExists, isFalse);
        expect(slots[1].isActive, isFalse);
        expect(
          adapter.requests.single.path,
          endsWith('/admin/activity-schedules'),
        );
      },
    );

    test('PUT: 본문은 {schedules: [{dayOfWeek, timeSlot, isActive}]}이다', () async {
      await const ApiScheduleRemote().save(const [
        ScheduleSave('MON', 'SLOT_13_15', false),
        ScheduleSave('TUE', 'SLOT_15_17', true),
      ]);
      expect(adapter.requests.single.method, 'PUT');
      expect(lastPutBody, {
        'schedules': [
          {'dayOfWeek': 'MON', 'timeSlot': 'SLOT_13_15', 'isActive': false},
          {'dayOfWeek': 'TUE', 'timeSlot': 'SLOT_15_17', 'isActive': true},
        ],
      });
    });
  });

  group('실제 routerProvider: 홈 → 운영 탭 → 정규활동 요일', () {
    Future<void> startApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeAuthNotifier(
        initial: AuthState(user: FakeAuthNotifier.fakeAdmin),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((r) => fake)],
          child: Consumer(
            builder: (context, r, _) => MaterialApp.router(
              locale: const Locale('ko', 'KR'),
              routerConfig: r.watch(routerProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('정규활동 요일'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('정규활동 요일'));
      await tester.pump();
      await tester.tap(find.text('정규활동 요일'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets(
      '열면 서버의 칸이 보이고, 켜기/끄기를 바꿔 저장하면 PUT에 10칸이 가고 토스트가 뜨고 다시 받는다. 뒤로 가면 운영 탭이다',
      (tester) async {
        await startApp(tester);
        expect(find.byType(ScheduleAdminPage), findsOneWidget);
        expect(find.text('켜짐'), findsNWidgets(10));

        await tester.tap(find.bySemanticsLabel('금요일 3-5시, 켜짐'));
        await tester.pump();
        await tester.tap(find.widgetWithText(SmashButton, '저장하기'));
        await tester.pumpAndSettle();
        expect(find.text('1칸을 끌까요?'), findsOneWidget);
        await tester.tap(find.text('끄고 저장하기'));
        await tester.pumpAndSettle();

        final schedules = (lastPutBody!['schedules'] as List).cast<Map>();
        expect(schedules.length, 10);
        expect(
          schedules
              .where((e) => e['isActive'] == false)
              .map((e) => '${e['dayOfWeek']}/${e['timeSlot']}'),
          ['FRI/SLOT_15_17'],
        );
        expect(jsonEncode(lastPutBody), isNot(contains('groupExists')));
        expect(find.text('저장했어요.'), findsOneWidget);
        expect(
          adapter.requests
              .where(
                (r) =>
                    r.method == 'GET' &&
                    r.path.endsWith('/admin/activity-schedules'),
              )
              .length,
          2,
          reason: '열 때와 저장 뒤 서버에서 다시 받는다',
        );
        expect(find.text('꺼짐'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(ScheduleAdminPage), findsNothing);
        expect(find.byType(AdminMenuPage), findsOneWidget);
      },
    );

    testWidgets('서버가 실패하면 불러오기 실패와 다시 시도가 보인다', (tester) async {
      adapter = FakeHttpAdapter((o) async => jsonResponse(500));
      ApiClient.instance.httpClientAdapter = adapter;
      await startApp(tester);
      expect(find.text('정규활동 요일을 불러오지 못했어요'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });
  });
}
