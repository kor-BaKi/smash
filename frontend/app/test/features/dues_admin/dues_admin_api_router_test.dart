import 'dart:convert';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/features/activity_admin/activity_day_model.dart';
import 'package:app/features/dues_admin/dues_accounts_page.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_page.dart';
import 'package:app/features/dues_admin/dues_admin_remote.dart';
import 'package:app/features/dues_admin/dues_check_page.dart';
import 'package:app/features/dues_admin/dues_next_round_card.dart';
import 'package:app/features/dues_admin/dues_round_form_page.dart';
import 'package:app/features/dues_admin/dues_round_page.dart';
import 'package:app/features/dues_member/dues_member_models.dart'
    show MyDuesLevel;
import 'package:app/features/free_period_admin/free_period_models.dart';
import 'package:app/features/free_period_admin/free_period_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/guarantee_fixtures.dart';
import '../../support/screen_pump.dart';

typedef M = DuesAdminMessages;

/// 회비 관리의 서버 호출(실제 ApiClient, 네트워크만 가짜)과 실제 routerProvider 흐름.
/// 경로, 쿼리, 본문, 응답 모양은 서버 코드(DuesRoundController, DuesRoundRequest, DuesRoundResponses)에 맞춘다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late FakeDuesAdminRemote server;

  String day(DateTime d) => serverDateText(d);
  Map<String, Object?> period(int id, DateTime a, DateTime b) => {
    'id': id,
    'startDate': day(a),
    'endDate': day(b),
  };
  Map<String, Object?> summary(DuesRound r) => {
    ...period(r.id, r.start, r.end),
    'name': r.name,
    'dueDate': day(r.due),
    'payStartDate': day(r.payStart!),
    'collectionStarted': r.collectionStarted,
    'baseFee': r.baseFee,
    'perSessionFee': r.perSessionFee,
    'amounts': [
      for (final a in r.amounts)
        {
          'dayOfWeek': a.day.server,
          'sessionCount': a.sessionCount,
          'amount': a.amount,
        },
    ],
  };
  Map<String, Object?> detail(DuesRound r) {
    final d = fakeDuesDetail(r, server.members);
    return {
      ...summary(r),
      'groups': [
        for (final g in d.groups)
          {
            'groupId': g.groupId,
            'dayOfWeek': g.day.server,
            'timeSlot': g.slot == '1-3시' ? 'SLOT_13_15' : 'SLOT_15_17',
            'memberCount': g.memberCount,
            'expectedAmount': g.expected,
            'checkedCount': g.checkedCount,
            'confirmedCount': 0,
          },
      ],
      'totalExpectedAmount': d.totalExpected,
      'members': [
        for (final m in d.members)
          {
            'userId': m.userId,
            'name': m.name,
            'studentNo': m.studentNo,
            'groupId': m.groupId,
            'level': m.level.name.toUpperCase(),
            'revertedAt': null,
          },
      ],
    };
  }

  Map<String, Object?> preview(DuesPreview p, RequestOptions o) => {
    'startDate': o.queryParameters['startDate'],
    'endDate': o.queryParameters['endDate'],
    'baseFee': int.parse(o.queryParameters['baseFee'] as String),
    'perSessionFee': int.parse(o.queryParameters['perSessionFee'] as String),
    'days': [
      for (final x in p.days)
        {
          'dayOfWeek': x.day.server,
          'sessionCount': x.sessionCount,
          'dates': x.dates.map(day).toList(),
          'freeDates': x.freeDates.map(day).toList(),
          'outOfSemesterDates': x.outOfSemesterDates.map(day).toList(),
          'amount': x.amount,
          'groups': [
            {'groupId': 1, 'timeSlot': 'SLOT_13_15'},
          ],
        },
    ],
    'freePeriods': [
      for (final f in p.freePeriods) period(f.id, f.start, f.end),
    ],
    'previousRoundEndDate': null,
    'gapWeekdays': p.gapWeekdays.map(day).toList(),
    'overlappingRounds': [
      for (final r in p.overlapping)
        {...period(r.id, r.start, r.end), 'name': r.name},
    ],
  };
  Map<String, Object?> account(DuesGroupAccount a) => {
    'groupId': a.groupId,
    'dayOfWeek': a.day.server,
    'timeSlot': a.slot == '1-3시' ? 'SLOT_13_15' : 'SLOT_15_17',
    'registered': a.registered,
    'bankName': a.bankName,
    'accountNumber': a.accountNumber,
    'accountHolder': a.accountHolder,
  };

  DuesRoundDraft draftOf(Object? body) {
    final m = (body as Map).cast<String, dynamic>();
    return DuesRoundDraft(
      name: m['name'] as String,
      start: parseServerDay(m['startDate'] as String)!,
      end: parseServerDay(m['endDate'] as String)!,
      due: parseServerDay(m['dueDate'] as String)!,
      payStart: parseServerDay(m['payStartDate'] as String)!,
      baseFee: m['baseFee'] as int,
      perSessionFee: m['perSessionFee'] as int,
      amounts: {
        for (final a in m['amounts'] as List)
          DuesDay.of((a as Map)['dayOfWeek'])!: a['amount'] as int,
      },
    );
  }

  ResponseBody ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'success': true, 'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      // 2026-12-23 12:00 (한국 시간)
      'date': ['Wed, 23 Dec 2026 03:00:00 GMT'],
    },
  );

  Future<ResponseBody> handle(RequestOptions o) async {
    final path = o.path;
    if (path.endsWith('/admin/dues/rounds/preview')) {
      final q = o.queryParameters;
      return ok(
        preview(
          await server.preview(
            start: parseServerDay(q['startDate'] as String)!,
            end: parseServerDay(q['endDate'] as String)!,
            baseFee: int.parse(q['baseFee'] as String),
            perSessionFee: int.parse(q['perSessionFee'] as String),
          ),
          o,
        ),
      );
    }
    if (path.endsWith('/admin/dues/rounds')) {
      return ok(
        o.method == 'POST'
            ? summary(await server.create(draftOf(o.data)))
            : server.rounds.map(summary).toList(),
      );
    }
    final one = RegExp(r'/admin/dues/rounds/(\d+)$').firstMatch(path);
    if (one != null) {
      final id = int.parse(one[1]!);
      if (o.method == 'PUT') {
        return ok(summary(await server.update(id, draftOf(o.data))));
      }
      if (o.method == 'DELETE') {
        await server.delete(id);
        return ok(null);
      }
      return ok(detail(server.rounds.firstWhere((r) => r.id == id)));
    }
    final pay = RegExp(
      r'/admin/dues/rounds/(\d+)/members/(\d+)/payment$',
    ).firstMatch(path);
    if (pay != null) {
      final level = await server.setPayment(
        int.parse(pay[1]!),
        int.parse(pay[2]!),
        (o.data as Map)['checked'] as bool,
      );
      return ok({
        'roundId': int.parse(pay[1]!),
        'userId': int.parse(pay[2]!),
        'level': level.name.toUpperCase(),
        'revertedAt': null,
      });
    }
    final remind = RegExp(
      r'/admin/dues/rounds/(\d+)/reminders$',
    ).firstMatch(path);
    if (remind != null) {
      try {
        await server.remind(
          int.parse(remind[1]!),
          (o.data as Map)['groupId'] as int?,
        );
      } on DioException catch (e) {
        return jsonResponse(e.response!.statusCode!, e.response!.data);
      }
      return ok({'sentCount': 3});
    }
    if (path.endsWith('/admin/dues/accounts')) {
      return ok(server.accounts.map(account).toList());
    }
    final acc = RegExp(r'/admin/dues/accounts/(\d+)$').firstMatch(path);
    if (acc != null) {
      final id = int.parse(acc[1]!);
      final m = o.data as Map;
      await server.saveAccount(
        id,
        DuesAccountInput(
          bankName: m['bankName'] as String,
          accountNumber: m['accountNumber'] as String,
          accountHolder: m['accountHolder'] as String,
        ),
      );
      return ok(account(server.accounts.firstWhere((a) => a.groupId == id)));
    }
    if (path.endsWith('/admin/free-periods')) {
      if (o.method == 'POST') {
        final m = o.data as Map;
        final made = FreePeriod(
          id: 9,
          start: parseServerDay(m['startDate'] as String)!,
          end: parseServerDay(m['endDate'] as String)!,
        );
        server.freePeriods = [...server.freePeriods, made];
        return ok(period(made.id, made.start, made.end));
      }
      return ok([
        for (final f in server.freePeriods) period(f.id, f.start, f.end),
      ]);
    }
    if (path.endsWith('/admin/semesters')) {
      return ok([
        {
          ...period(1, DateTime(2026, 9, 1), DateTime(2026, 12, 31)),
          'status': 'ONGOING',
        },
      ]);
    }
    if (path.endsWith('/me/activities/today')) return ok(<Object>[]);
    return jsonResponse(500);
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    server = FakeDuesAdminRemote(
      rounds: [fakeDuesRounds()[2]],
      accounts: fakeDuesAccounts(registered: 0),
      freePeriods: [],
      members: 20,
      checked: 3,
    );
    adapter = FakeHttpAdapter(handle);
    ApiClient.instance.httpClientAdapter = adapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  group('ApiDuesAdminRemote (실제 ApiClient)', () {
    const api = ApiDuesAdminRemote();

    test('목록과 상세: 서버의 오늘과 인원, 납부 표시 합계를 읽는다', () async {
      final list = await api.fetchRounds();
      expect(list.serverToday, DateTime(2026, 12, 23));
      expect(list.rounds.single.name, '11월 회비');
      expect(adapter.requests.last.path, '/admin/dues/rounds');
      final r = await api.fetchDetail(1);
      expect(adapter.requests.last.path, '/admin/dues/rounds/1');
      expect(r.detail.totalExpected, 260000);
      expect(r.detail.memberCount, 20);
      expect(r.detail.checkedCount, 3);
      expect(r.detail.checkedAmount, 39000);
      expect(r.detail.groups.map((g) => g.label).take(3), [
        '월 1-3시',
        '월 3-5시',
        '화 1-3시',
      ]);
      expect(r.detail.members.first.name, '부원001');
      expect(r.detail.round.payStart, DateTime(2026, 11, 2));
      expect(r.detail.round.collectionStarted, isTrue);
      expect(r.detail.round.amounts.first.amount, 13000);
    });

    test('미리보기: 쿼리 이름과 값', () async {
      final p = await api.preview(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 31),
        baseFee: 5000,
        perSessionFee: 2000,
      );
      final o = adapter.requests.last;
      expect(o.method, 'GET');
      expect(o.path, '/admin/dues/rounds/preview');
      expect(o.queryParameters, {
        'startDate': '2026-12-01',
        'endDate': '2026-12-31',
        'baseFee': '5000',
        'perSessionFee': '2000',
      });
      expect(p.days.first.dates.first, DateTime(2026, 12, 7));
    });

    test('만들기, 수정, 삭제: 방법과 경로와 본문', () async {
      final draft = DuesRoundDraft(
        name: '12월 회비',
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 31),
        due: DateTime(2026, 12, 28),
        payStart: DateTime(2026, 12, 24),
        baseFee: 5000,
        perSessionFee: 2000,
        amounts: const {DuesDay.fri: 9000, DuesDay.mon: 8000},
      );
      final body = {
        'name': '12월 회비',
        'startDate': '2026-12-01',
        'endDate': '2026-12-31',
        'dueDate': '2026-12-28',
        'payStartDate': '2026-12-24',
        'baseFee': 5000,
        'perSessionFee': 2000,
        'amounts': [
          {'dayOfWeek': 'MON', 'amount': 8000},
          {'dayOfWeek': 'FRI', 'amount': 9000},
        ],
      };
      final made = await api.create(draft);
      var o = adapter.requests.last;
      expect((o.method, o.path), ('POST', '/admin/dues/rounds'));
      expect(o.data, body);
      await api.update(made.id, draft);
      o = adapter.requests.last;
      expect((o.method, o.path), ('PUT', '/admin/dues/rounds/${made.id}'));
      expect(o.data, body);
      await api.delete(made.id);
      o = adapter.requests.last;
      expect((o.method, o.path), ('DELETE', '/admin/dues/rounds/${made.id}'));
    });

    test('체크와 되돌리기, 독촉: 방법과 경로와 본문', () async {
      expect(await api.setPayment(1, 5, true), MyDuesLevel.confirmed);
      var o = adapter.requests.last;
      expect(
        (o.method, o.path),
        ('PUT', '/admin/dues/rounds/1/members/5/payment'),
      );
      expect(o.data, {'checked': true});
      expect(await api.setPayment(1, 5, false), MyDuesLevel.none);
      expect(adapter.requests.last.data, {'checked': false});

      await api.remind(1, 3);
      o = adapter.requests.last;
      expect((o.method, o.path), ('POST', '/admin/dues/rounds/1/reminders'));
      expect(o.data, {'groupId': 3});
      await api.remind(1, null);
      expect(adapter.requests.last.data, isEmpty, reason: '없으면 전체다');
      await expectLater(
        api.remind(1, 3),
        throwsA(
          isA<DioException>().having(
            duesErrorKindOf,
            '종류',
            DuesErrorKind.alreadySent,
          ),
        ),
      );
    });

    test('계좌: 등록 전은 null이고, 저장은 PUT이다', () async {
      final list = await api.fetchAccounts();
      expect(list.length, 10);
      expect(list.first.registered, isFalse);
      expect(list.first.groupLabel, '월 1-3시');
      await api.saveAccount(
        1,
        const DuesAccountInput(
          bankName: fakeDuesBank,
          accountNumber: fakeDuesNumber,
          accountHolder: fakeDuesHolder,
        ),
      );
      final o = adapter.requests.last;
      expect((o.method, o.path), ('PUT', '/admin/dues/accounts/1'));
      expect(o.data, {
        'bankName': fakeDuesBank,
        'accountNumber': fakeDuesNumber,
        'accountHolder': fakeDuesHolder,
      });
    });

    test('모양이 어긋난 응답은 오류이고, 오류 글자에 응답 내용이 없다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => ok({'accountNumber': fakeDuesNumber}),
      );
      for (final call in [
        api.fetchRounds,
        api.fetchAccounts,
        () => api.fetchDetail(1),
        () => api.setPayment(1, 5, true),
      ]) {
        await expectLater(
          call(),
          throwsA(
            isA<FormatException>().having(
              (e) => '$e',
              '글자',
              isNot(contains(fakeDuesNumber)),
            ),
          ),
        );
      }
    });
  });

  group('실제 routerProvider: 운영 → 회비 관리', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pumpAndSettle();
    }

    Future<void> tap(WidgetTester t, String label) async {
      final f = find.widgetWithText(SmashButton, label).last;
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await settle(t);
    }

    Future<void> pick(WidgetTester t, String field, int day) async {
      await t.tap(find.bySemanticsLabel(RegExp('^$field, ')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(SmashPressable, '$day').first);
      await t.pump();
      await t.tap(find.widgetWithText(SmashButton, '선택'));
      await settle(t);
    }

    Future<void> startHome(WidgetTester t) async {
      t.view.physicalSize = const Size(402, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (r) => FakeAuthNotifier(
                initial: AuthState(user: FakeAuthNotifier.fakeAdmin),
              ),
            ),
          ],
          child: Consumer(
            builder: (context, r, _) => MaterialApp.router(
              locale: const Locale('ko', 'KR'),
              routerConfig: r.watch(routerProvider),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> startApp(WidgetTester t) async {
      await startHome(t);
      await t.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('회비 관리'));
      await t.pump();
      await t.tap(find.text('회비 관리'));
      await settle(t);
      expect(find.byType(DuesAdminPage), findsOneWidget);
    }

    testWidgets('회차 만들기 → 자유활동 다녀오기 → 만들기 → 상세 → 수정 → 삭제', (t) async {
      await startApp(t);
      await tap(t, M.createLabel);
      await pick(t, M.startLabel, 24);
      await pick(t, M.endLabel, 31);
      await pick(t, M.dueLabel, 28);
      expect(find.text('12월 회비'), findsOneWidget);
      await tap(t, M.nextLabel);
      expect(find.text(M.freeEmpty), findsOneWidget);

      // 자유활동 화면에서 12월 25일을 실제로 등록하고 돌아온다
      await tap(t, M.openFreePeriods);
      expect(find.byType(FreePeriodAdminPage), findsOneWidget);
      await t.tap(find.bySemanticsLabel('기간 추가').first);
      await t.pumpAndSettle();
      await pick(t, '시작일', 25);
      await pick(t, '종료일', 25);
      await tap(t, '추가하기');
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await settle(t);
      expect(find.text(M.freeEmpty), findsNothing);

      await tap(t, M.freeConfirm);
      // 목요일 2회(24, 31일), 금요일은 자유활동이라 0회
      expect(find.text('9,000원'), findsOneWidget);
      expect(find.text('0회'), findsOneWidget);
      await tap(t, M.createLabel);
      expect(find.text(M.createPush), findsOneWidget);
      expect(server.count('create'), 0);
      await tap(t, M.createSubmit);
      expect(server.count('create'), 1);
      expect(
        adapter.requests.where((r) => r.method == 'POST').last.data,
        containsPair('amounts', isEmpty),
      );

      await t.tap(find.text('12월 회비'));
      await settle(t);
      expect(find.byType(DuesRoundPage), findsOneWidget);
      expect(find.text('260,000원'), findsOneWidget);

      await tap(t, M.editLabel);
      await t.enterText(find.byType(TextField), '연말 회비');
      await t.pump();
      await tap(t, M.nextLabel);
      await tap(t, M.freeConfirm);
      await tap(t, M.saveLabel);
      await tap(t, M.saveLabel);
      expect(server.count('update'), 1);
      expect(find.text('연말 회비'), findsOneWidget);

      await tap(t, M.deleteLabel);
      await tap(t, M.deleteConfirm);
      expect(server.count('delete'), 1);
      expect(find.byType(DuesRoundPage), findsNothing);
      expect(find.text('연말 회비'), findsNothing);
      expect(find.text('11월 회비'), findsOneWidget);
    });

    testWidgets('일정 탭을 본 뒤 회차를 만들고 지우면 일정 탭의 기간과 횟수가 새 값이다', (t) async {
      // 서버 규칙 흉내: 회차가 있으면 12월이 앞 구간과 회차로 갈린다
      ApiClient.instance.httpClientAdapter = adapter = FakeHttpAdapter((
        o,
      ) async {
        if (!o.path.endsWith('/me/participations')) return handle(o);
        final made = server.rounds.where((r) => r.start.month == 12);
        return ok({
          'today': '2026-12-23',
          'items': <Object>[],
          'periods': [
            periodJson(
              '2026-12-01',
              made.isEmpty ? '2026-12-31' : '2026-12-23',
              guaranteed: made.isEmpty ? 5 : 3,
              done: 2,
            ),
            for (final r in made)
              periodJson(
                day(r.start),
                day(r.end),
                round: r.name,
                guaranteed: 2,
                done: 0,
              ),
          ],
        });
      });
      int asked() => adapter.count('/me/participations');
      Future<void> tab(String name) async {
        await t.tap(find.bySemanticsLabel(RegExp('^$name, ')));
        await settle(t);
      }

      await startHome(t);
      await tab('일정');
      expect(find.text('2/5회 참여'), findsOneWidget);
      await tab('운영');
      await t.ensureVisible(find.text('회비 관리'));
      await t.pump();
      await t.tap(find.text('회비 관리'));
      await settle(t);

      await tap(t, M.createLabel);
      await pick(t, M.startLabel, 24);
      await pick(t, M.endLabel, 31);
      await pick(t, M.dueLabel, 28);
      await tap(t, M.nextLabel);
      await tap(t, M.freeConfirm);
      await tap(t, M.createLabel);
      final before = asked();
      await tap(t, M.createSubmit);
      expect(server.count('create'), 1);
      expect(asked(), before + 1, reason: '일정 탭으로 가기 전에 이미 다시 받는다');

      await t.tap(find.bySemanticsLabel('뒤로').last);
      await settle(t);
      await tab('일정');
      expect(find.text('2/5회 참여'), findsNothing);
      expect(find.text('2/3회 참여'), findsOneWidget);
      expect(find.text('12월 회비'), findsOneWidget);
      expect(find.text('12월 24일 ~ 12월 31일'), findsOneWidget);
      expect(find.text('시작 전 · 보장 2회'), findsOneWidget);
    });

    testWidgets('미래 납부 시작일로 만들기 → 상세 → 조 줄 → 납부 확인 → 체크 → 되돌리기, 시작된 뒤 독촉', (
      t,
    ) async {
      await startApp(t);
      await tap(t, M.createLabel);
      await pick(t, M.startLabel, 24);
      await pick(t, M.endLabel, 31);
      await pick(t, M.payStartLabel, 26);
      await pick(t, M.dueLabel, 28);
      await tap(t, M.nextLabel);
      await tap(t, M.freeConfirm);
      await tap(t, M.createLabel);
      expect(find.text('12월 26일부터 부원에게 보이고, 오전 9시에 알림이 가요.'), findsOneWidget);
      expect(find.text(M.createPush), findsNothing);
      await tap(t, M.createSubmit);
      final body =
          adapter.requests.where((r) => r.method == 'POST').last.data as Map;
      expect(body['payStartDate'], '2026-12-26');

      await t.tap(find.text('12월 회비'));
      await settle(t);
      expect(find.text('납부 예정'), findsOneWidget);
      await t.tap(find.bySemanticsLabel(RegExp('^월 1-3시, 2명 중 1명 체크')));
      await settle(t);
      expect(find.byType(DuesCheckPage), findsOneWidget);
      expect(find.text('1명 × 13,000원 = 13,000원'), findsOneWidget);
      expect(find.text(M.remindNotStarted), findsOneWidget);
      await t.tap(find.text('부원011'));
      await settle(t);
      expect(find.text('2명 × 13,000원 = 26,000원'), findsOneWidget);
      await t.tap(find.text('부원011'));
      await settle(t);
      await t.tap(find.text(M.revert));
      await settle(t);
      final id = server.rounds.first.id;
      expect(server.calls.where((c) => c.startsWith('payment')), [
        'payment $id 11 true',
        'payment $id 11 false',
      ]);
      await t.tap(find.text('부원011'));
      await settle(t);
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await settle(t);
      expect(
        find.bySemanticsLabel(RegExp('^월 1-3시, 2명 중 2명 체크')),
        findsOneWidget,
        reason: '조별 현황을 다시 받았다',
      );
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await settle(t);

      // 이미 걷는 회차에서는 고른 조의 미납 부원에게 알림을 보낸다
      await t.tap(find.text('11월 회비'));
      await settle(t);
      await t.tap(find.bySemanticsLabel(RegExp('^화 1-3시, ')));
      await settle(t);
      await tap(t, M.remindLabel(1));
      expect(server.count('remind'), 0);
      await tap(t, M.remindConfirm);
      expect(server.calls.last, 'remind 1 3');
      expect(find.text(M.reminded), findsOneWidget);
      expect(find.text(M.remindSentToday), findsOneWidget);
      expect(await const FlutterSecureStorage().readAll(), {
        'dues_group_filter': '3',
      });
    });

    testWidgets('임원 홈 카드 → 회차 만들기 → 만들면 카드가 사라진다', (t) async {
      await startHome(t);
      expect(find.text(M.nextRoundTitle), findsOneWidget);
      await t.ensureVisible(find.text(M.nextRoundTitle));
      await t.pump();
      await t.tap(find.text(M.nextRoundTitle));
      await settle(t);
      expect(find.byType(DuesRoundFormPage), findsOneWidget);
      await pick(t, M.startLabel, 24);
      await pick(t, M.endLabel, 31);
      await pick(t, M.dueLabel, 28);
      await tap(t, M.nextLabel);
      await tap(t, M.freeConfirm);
      await tap(t, M.createLabel);
      await tap(t, M.createSubmit);
      expect(server.count('create'), 1);
      expect(find.byType(DuesRoundFormPage), findsNothing);
      expect(find.byType(HomeNextRoundCard), findsOneWidget);
      // 12월 31일 뒤로 남은 학기 날짜가 없다
      expect(find.text(M.nextRoundTitle), findsNothing);
    });

    testWidgets('조 계좌 등록: 안내 → 입력 → 확인 → 저장하면 첫 화면의 수가 줄어든다', (t) async {
      await startApp(t);
      expect(find.text(M.missingAccounts(10)), findsOneWidget);
      await tap(t, M.openAccounts);
      expect(find.byType(DuesAccountsPage), findsOneWidget);
      await t.tap(find.bySemanticsLabel(RegExp('월요일 1-3시')));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^은행, ')));
      await t.pumpAndSettle();
      await t.tap(find.text(fakeDuesBank));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, fakeDuesNumber);
      await t.enterText(find.byType(TextField).last, fakeDuesHolder);
      await tap(t, M.accountReview);
      expect(server.count('account '), 0);
      await tap(t, M.accountSubmit);
      expect(server.count('account '), 1);
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await settle(t);
      expect(find.text(M.missingAccounts(9)), findsOneWidget);
    });
  });
}
