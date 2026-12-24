import 'dart:convert';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/semester_admin/semester_admin_page.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 학기 일정의 서버 호출(실제 ApiClient, 네트워크만 가짜)과, 실제 routerProvider로 운영 탭에서 열어 추가/삭제하는 흐름.
/// 경로와 본문, 응답 모양은 서버 코드(SemesterController, SemesterResponse, CurrentSemesterResponse)에 맞춘다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late List<Map<String, dynamic>> semesters;
  Object? lastBody;
  var nextId = 50;

  /// true이면 /semesters/current가 방학(다음 학기 3월 2일)으로 답한다
  var vacation = false;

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

  Map<String, dynamic> semester(int id, String a, String b, String status) => {
    'id': id,
    'startDate': a,
    'endDate': b,
    'status': status,
  };

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    semesters = [
      semester(1, '2026-09-01', '2026-12-31', 'ONGOING'),
      semester(2, '2027-03-02', '2027-06-18', 'UPCOMING'),
    ];
    lastBody = null;
    nextId = 50;
    vacation = false;
    adapter = FakeHttpAdapter((o) async {
      final path = o.path;
      if (path.endsWith('/semesters/current')) {
        return jsonResponse(200, {
          'success': true,
          'data': {
            'registered': true,
            'inSemester': !vacation,
            'current': vacation
                ? null
                : {'startDate': '2026-09-01', 'endDate': '2026-12-31'},
            'next': {'startDate': '2027-03-02', 'endDate': '2027-06-18'},
            'today': '2026-12-22',
          },
        });
      }
      if (path.endsWith('/admin/semesters')) {
        if (o.method == 'GET') {
          return withDate({'success': true, 'data': semesters});
        }
        if (o.method == 'POST') {
          lastBody = o.data;
          final m = {
            'id': nextId++,
            ...(o.data as Map).cast<String, dynamic>(),
            'status': 'UPCOMING',
          };
          semesters.add(m);
          return withDate({'success': true, 'data': m});
        }
      }
      final one = RegExp(r'/admin/semesters/(\d+)$').firstMatch(path);
      if (one != null) {
        final id = int.parse(one.group(1)!);
        if (o.method == 'PUT') {
          lastBody = o.data;
          final i = semesters.indexWhere((e) => e['id'] == id);
          semesters[i] = {
            'id': id,
            ...(o.data as Map).cast<String, dynamic>(),
            'status': semesters[i]['status'],
          };
          return withDate({'success': true, 'data': semesters[i]});
        }
        if (o.method == 'DELETE') {
          semesters.removeWhere((e) => e['id'] == id);
          return jsonResponse(200, {'success': true, 'data': null});
        }
      }
      if (path.endsWith('/me/activities/today')) {
        return jsonResponse(200, {'success': true, 'data': []});
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = adapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  int count(String method, String suffix) => adapter.requests
      .where((r) => r.method == method && r.path.endsWith(suffix))
      .length;

  group('ApiSemesterAdminRemote (실제 ApiClient)', () {
    test(
      'GET: 목록(상태 포함)과 서버의 오늘(응답 머리글 날짜, 한국 시간)을 읽는다. 어긋난 항목은 건너뛴다',
      () async {
        semesters.add({'id': 'x'});
        semesters.add(semester(9, '2027-09-01', '2027-12-18', 'WHATEVER'));
        final list = await const ApiSemesterAdminRemote().fetch();
        expect(list.semesters.length, 2);
        expect(list.semesters.first.status.name, 'ongoing');
        expect(list.semesters.last.status.name, 'upcoming');
        expect(list.serverToday, DateTime(2026, 12, 22));
        expect(adapter.requests.single.path, endsWith('/admin/semesters'));
        expect(adapter.requests.single.method, 'GET');
      },
    );

    test('머리글 날짜가 한국 시간으로 하루 넘어간 경우(UTC 16시 30분)도 한국 날짜로 읽는다', () async {
      adapter = FakeHttpAdapter(
        (o) async =>
            withDate({'data': []}, date: 'Tue, 22 Dec 2026 16:30:00 GMT'),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      expect(
        (await const ApiSemesterAdminRemote().fetch()).serverToday,
        DateTime(2026, 12, 23),
      );
    });

    test('머리글이 없으면 서버의 오늘은 null이다 (앱 시계로 대신하지 않는다)', () async {
      adapter = FakeHttpAdapter(
        (o) async => withDate({'data': []}, date: null),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      expect(
        (await const ApiSemesterAdminRemote().fetch()).serverToday,
        isNull,
      );
    });

    test('POST/PUT/DELETE: 경로와 본문 {startDate, endDate}(YYYY-MM-DD)', () async {
      const api = ApiSemesterAdminRemote();
      final created = await api.create(
        DateTime(2027, 9, 1),
        DateTime(2027, 12, 18),
      );
      expect(created.id, 50);
      expect(lastBody, {'startDate': '2027-09-01', 'endDate': '2027-12-18'});
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, endsWith('/admin/semesters'));

      final updated = await api.update(
        2,
        DateTime(2027, 3, 3),
        DateTime(2027, 6, 30),
      );
      expect(updated.end, DateTime(2027, 6, 30));
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.path, endsWith('/admin/semesters/2'));
      expect(lastBody, {'startDate': '2027-03-03', 'endDate': '2027-06-30'});

      await api.delete(1);
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, endsWith('/admin/semesters/1'));
    });

    test('저장 응답의 모양이 어긋나면 오류이다 (성공으로 착각하지 않는다)', () async {
      adapter = FakeHttpAdapter(
        (o) async => jsonResponse(200, {'success': true, 'data': 'x'}),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      await expectLater(
        const ApiSemesterAdminRemote().create(
          DateTime(2027, 9, 1),
          DateTime(2027, 12, 18),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('ApiSemesterCurrentRemote (홈이 부르는 GET /semesters/current)', () {
    test('경로와 응답을 읽는다', () async {
      final c = await const ApiSemesterCurrentRemote().fetch();
      expect(adapter.requests.single.path, endsWith('/semesters/current'));
      expect(adapter.requests.single.method, 'GET');
      expect(c.inSemester, isTrue);
      expect(c.next!.start, DateTime(2027, 3, 2));
    });

    test('방학과 다음 학기 없음(current/next null)을 읽는다', () async {
      adapter = FakeHttpAdapter(
        (o) async => jsonResponse(200, {
          'success': true,
          'data': {
            'registered': true,
            'inSemester': false,
            'current': null,
            'next': null,
            'today': '2027-01-10',
          },
        }),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      final c = await const ApiSemesterCurrentRemote().fetch();
      expect(c.inSemester, isFalse);
      expect(c.next, isNull);
    });

    test('서버가 실패하거나 모양이 어긋나면 오류이다 (홈의 provider가 받아서 기존 문구로 돌린다)', () async {
      adapter = FakeHttpAdapter((o) async => jsonResponse(500));
      ApiClient.instance.httpClientAdapter = adapter;
      await expectLater(
        const ApiSemesterCurrentRemote().fetch(),
        throwsA(isA<DioException>()),
      );
      adapter = FakeHttpAdapter(
        (o) async => jsonResponse(200, {
          'success': true,
          'data': {'x': 1},
        }),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      await expectLater(
        const ApiSemesterCurrentRemote().fetch(),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('실제 routerProvider: 홈 → 운영 탭 → 학기 일정', () {
    Future<void> startApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeAuthNotifier(
        initial: AuthState(user: FakeAuthNotifier.fakeAdmin),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // 임원 홈의 다음 회비 기간 카드가 회차와 학기를 받는 요청은 이 시험이 보는 것이 아니다 (알릴 것 없음으로 고정)
            duesNextRoundProvider.overrideWith((ref) async => null),
            authProvider.overrideWith((r) => fake),
          ],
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
        find.text('학기 일정'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('학기 일정'));
      await tester.pump();
      await tester.tap(find.text('학기 일정'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets(
      '열면 서버의 학기가 구역으로 보이고, 추가하면 POST 뒤 목록과 홈(학기 정보, 오늘 활동)을 다시 받고, 삭제도 된다',
      (tester) async {
        await startApp(tester);
        expect(find.byType(SemesterAdminPage), findsOneWidget);
        expect(find.text('예정'), findsOneWidget);
        final todayBefore = count('GET', '/me/activities/today');

        await tester.tap(find.bySemanticsLabel('학기 추가'));
        await tester.pumpAndSettle();
        // 올해 말과 겹치지 않는 날짜: 시작 2027년 9월, 종강 2027년 12월
        Future<void> pick(String field, int day, int monthsAhead) async {
          await tester.tap(find.bySemanticsLabel(RegExp('^$field, ')));
          await tester.pumpAndSettle();
          for (var i = 0; i < monthsAhead; i++) {
            await tester.tap(find.bySemanticsLabel('다음 달'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.widgetWithText(SmashPressable, '$day').first);
          await tester.pump();
          await tester.tap(find.widgetWithText(SmashButton, '선택'));
          await tester.pumpAndSettle();
        }

        await pick('시작일', 1, 9);
        await pick('종강일', 18, 3);
        await tester.tap(find.widgetWithText(SmashButton, '추가하기'));
        await tester.pumpAndSettle();
        expect(lastBody, {'startDate': '2027-09-01', 'endDate': '2027-12-18'});
        expect(find.text('학기를 추가했어요.'), findsOneWidget);
        expect(
          count('GET', '/admin/semesters'),
          2,
          reason: '열 때와 추가 뒤 서버에서 다시 받는다',
        );
        expect(
          count('GET', '/me/activities/today'),
          greaterThan(todayBefore),
          reason: '홈의 오늘 활동을 다시 받는다',
        );

        await tester.tap(find.bySemanticsLabel(RegExp('^2027년 3월 2일.*부터')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('이 학기 삭제하기'));
        await tester.pumpAndSettle();
        expect(find.text('등록된 학기가 없으면 방학에도 투표가 올라와요.'), findsNothing);
        await tester.tap(find.widgetWithText(SmashButton, '삭제하기'));
        await tester.pumpAndSettle();
        expect(semesters.any((e) => e['id'] == 2), isFalse);
        expect(find.text('삭제했어요.'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(SemesterAdminPage), findsNothing);
        expect(find.byType(AdminMenuPage), findsOneWidget);
      },
    );

    testWidgets('서버가 실패하면 불러오기 실패와 다시 시도가 보인다', (tester) async {
      adapter = FakeHttpAdapter((o) async => jsonResponse(500));
      ApiClient.instance.httpClientAdapter = adapter;
      await startApp(tester);
      expect(find.text('학기 일정을 불러오지 못했어요'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });
  });
}
