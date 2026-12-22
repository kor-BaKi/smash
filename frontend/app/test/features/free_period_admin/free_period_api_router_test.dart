import 'dart:convert';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/free_period_admin/free_period_page.dart';
import 'package:app/features/free_period_admin/free_period_remote.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 자유활동 기간의 서버 호출(실제 ApiClient, 네트워크만 가짜)과, 실제 routerProvider로 운영 탭에서 열어 추가/삭제하는 흐름
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late List<Map<String, dynamic>> periods;
  Object? lastBody;
  var nextId = 50;

  /// 서버의 Date 머리글: 2026-12-22 12:00 (한국 시간)
  const serverDate = 'Tue, 22 Dec 2026 03:00:00 GMT';

  ResponseBody withDate(Object body, {String? date = serverDate}) =>
      ResponseBody.fromString(
        jsonEncode(body),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'date': ?(date == null ? null : [date]),
        },
      );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    periods = [
      {'id': 1, 'startDate': '2026-12-20', 'endDate': '2026-12-27'},
      {'id': 2, 'startDate': '2027-01-04', 'endDate': '2027-01-10'},
    ];
    lastBody = null;
    nextId = 50;
    adapter = FakeHttpAdapter((o) async {
      final path = o.path;
      if (path.endsWith('/admin/free-periods')) {
        if (o.method == 'GET') {
          return withDate({'success': true, 'data': periods});
        }
        if (o.method == 'POST') {
          lastBody = o.data;
          final m = {
            'id': nextId++,
            ...(o.data as Map).cast<String, dynamic>(),
          };
          periods.add(m);
          return withDate({'success': true, 'data': m});
        }
      }
      final one = RegExp(r'/admin/free-periods/(\d+)$').firstMatch(path);
      if (one != null) {
        final id = int.parse(one.group(1)!);
        if (o.method == 'PUT') {
          lastBody = o.data;
          final i = periods.indexWhere((e) => e['id'] == id);
          periods[i] = {'id': id, ...(o.data as Map).cast<String, dynamic>()};
          return withDate({'success': true, 'data': periods[i]});
        }
        if (o.method == 'DELETE') {
          periods.removeWhere((e) => e['id'] == id);
          return jsonResponse(200, {'success': true, 'data': null});
        }
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = adapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  group('ApiFreePeriodRemote (실제 ApiClient)', () {
    test('GET: 목록과 서버의 오늘(응답 머리글 날짜, 한국 시간)을 읽는다. 어긋난 항목은 건너뛴다', () async {
      periods.add({'id': 'x'});
      final list = await const ApiFreePeriodRemote().fetch();
      expect(list.periods.length, 2);
      expect(list.serverToday, DateTime(2026, 12, 22));
      expect(adapter.requests.single.path, endsWith('/admin/free-periods'));
    });

    test('머리글 날짜가 한국 시간으로 하루 넘어간 경우(UTC 20시)도 한국 날짜로 읽는다', () async {
      adapter = FakeHttpAdapter(
        (o) async =>
            withDate({'data': []}, date: 'Tue, 22 Dec 2026 16:30:00 GMT'),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      expect(
        (await const ApiFreePeriodRemote().fetch()).serverToday,
        DateTime(2026, 12, 23),
      );
    });

    test('머리글이 없으면 서버의 오늘은 null이다 (앱 시계로 대신하지 않는다)', () async {
      adapter = FakeHttpAdapter(
        (o) async => withDate({'data': []}, date: null),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      expect((await const ApiFreePeriodRemote().fetch()).serverToday, isNull);
    });

    test('POST/PUT/DELETE: 경로와 본문 {startDate, endDate}(YYYY-MM-DD)', () async {
      const api = ApiFreePeriodRemote();
      final created = await api.create(
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 31),
      );
      expect(created.id, 50);
      expect(lastBody, {'startDate': '2026-12-28', 'endDate': '2026-12-31'});
      expect(adapter.requests.last.method, 'POST');

      final updated = await api.update(
        2,
        DateTime(2027, 1, 5),
        DateTime(2027, 1, 12),
      );
      expect(updated.end, DateTime(2027, 1, 12));
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.path, endsWith('/admin/free-periods/2'));
      expect(lastBody, {'startDate': '2027-01-05', 'endDate': '2027-01-12'});

      await api.delete(1);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, endsWith('/admin/free-periods/1'));
    });
  });

  group('실제 routerProvider: 홈 → 운영 탭 → 자유활동 기간 설정', () {
    Future<void> startApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 1400);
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
        find.text('자유활동 기간 설정'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('자유활동 기간 설정'));
      await tester.pump();
      await tester.tap(find.text('자유활동 기간 설정'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('열면 서버의 기간이 구역으로 보이고, 추가하면 POST 뒤 목록을 다시 받고, 지난 날짜 없이 삭제도 된다', (
      tester,
    ) async {
      await startApp(tester);
      expect(find.byType(FreePeriodAdminPage), findsOneWidget);
      expect(find.text('예정'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('기간 추가'));
      await tester.pumpAndSettle();
      for (final (field, day) in [('시작일', 28), ('종료일', 31)]) {
        await tester.tap(find.bySemanticsLabel(RegExp('^$field, ')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(SmashPressable, '$day').first);
        await tester.pump();
        await tester.tap(find.widgetWithText(SmashButton, '선택'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(SmashButton, '추가하기'));
      await tester.pumpAndSettle();
      expect(lastBody, {'startDate': '2026-12-28', 'endDate': '2026-12-31'});
      expect(find.text('기간을 추가했어요.'), findsOneWidget);
      expect(
        adapter.requests
            .where(
              (r) =>
                  r.method == 'GET' && r.path.endsWith('/admin/free-periods'),
            )
            .length,
        2,
        reason: '열 때와 추가 뒤 서버에서 다시 받는다',
      );

      await tester.tap(find.bySemanticsLabel(RegExp('^2027년 1월 4일.*부터')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이 기간 삭제하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '삭제하기'));
      await tester.pumpAndSettle();
      expect(periods.any((e) => e['id'] == 2), isFalse);
      expect(find.text('삭제했어요.'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FreePeriodAdminPage), findsNothing);
      expect(find.byType(AdminMenuPage), findsOneWidget);
    });

    testWidgets('서버가 실패하면 불러오기 실패와 다시 시도가 보인다', (tester) async {
      adapter = FakeHttpAdapter((o) async => jsonResponse(500));
      ApiClient.instance.httpClientAdapter = adapter;
      await startApp(tester);
      expect(find.text('자유활동 기간을 불러오지 못했어요'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });
  });
}
