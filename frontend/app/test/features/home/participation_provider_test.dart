import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/model/calendar_event_model.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/fake_http.dart';

/// 내 참여 기록 조회(`GET /me/participations`)와 달력 행사: 요청 경로와 기간, 응답 해석, 오류, 캐시, 중복 요청,
/// 늦게 온 응답 (진짜 notifier + 가짜 서버).
void main() {
  late HttpClientAdapter original;
  late ParticipationNotifier notifier;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    notifier = ParticipationNotifier();
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    notifier.dispose();
  });

  FakeHttpAdapter serve(Future<ResponseBody> Function(RequestOptions o) h) {
    final adapter = FakeHttpAdapter(h);
    ApiClient.instance.httpClientAdapter = adapter;
    return adapter;
  }

  Map<String, Object?> item(
    int id,
    String date,
    String type, {
    String? target,
    bool free = false,
  }) => {
    'activityId': id,
    'activityDate': date,
    'groupId': 3,
    'groupLabel': '수 1-3시',
    'timeSlot': 'SLOT_13_15',
    'timeSlotLabel': '1-3시',
    'type': type,
    'carryoverTargetActivityId': target == null ? null : 99,
    'carryoverTargetDate': target,
    'isFree': free,
  };

  ResponseBody ok(
    List<Map<String, Object?>> items,
    List<Map<String, Object?>> periods,
  ) => jsonResponse(200, {
    'success': true,
    'data': {
      'from': '2026-12-01',
      'to': '2026-12-31',
      'items': items,
      'periods': periods,
      'today': '2026-12-09',
      // 옛 필드도 아직 온다. 앱은 읽지 않는다
      'months': [
        {
          'year': 2026,
          'month': 12,
          'guaranteedCount': 77,
          'participatedCount': 66,
        },
      ],
    },
  });

  /// 회차가 없는 달의 기간 하나
  Map<String, Object?> summary(int y, int m, int g, int n) => periodJson(
    serverDate(DateTime(y, m, 1)),
    serverDate(DateTime(y, m + 1, 0)),
    guaranteed: g,
    done: n,
  );

  final dec = DateTime(2026, 12, 1);

  group('요청: 경로와 기간', () {
    test('GET /me/participations에 앞 달 1일과 그 달 말일을 from, to로 보낸다', () async {
      final http = serve((o) async => ok([], [summary(2026, 12, 4, 0)]));
      await notifier.loadMonth(DateTime(2026, 12, 15));
      final r = http.requests.single;
      expect(r.method, 'GET');
      expect(r.path, endsWith('/me/participations'));
      expect(r.queryParameters, {'from': '2026-11-01', 'to': '2026-12-31'});
    });

    for (final (month, from, to) in [
      (DateTime(2028, 2, 20), '2028-01-01', '2028-02-29'), // 윤년
      (DateTime(2026, 2, 3), '2026-01-01', '2026-02-28'),
      (DateTime(2026, 1, 31), '2025-12-01', '2026-01-31'), // 해의 처음
      (DateTime(2026, 12, 1), '2026-11-01', '2026-12-31'), // 해의 끝
      (DateTime(2026, 4, 30), '2026-03-01', '2026-04-30'),
    ]) {
      test('${month.year}년 ${month.month}월은 $from ~ $to로 부른다', () async {
        final http = serve((o) async => ok([], []));
        await notifier.loadMonth(month);
        expect(http.requests.single.queryParameters, {'from': from, 'to': to});
      });
    }

    test('요청 기간은 서버 최대(양 끝을 넣어 62일)를 넘지 않는다', () async {
      for (final year in [2026, 2027, 2028]) {
        for (var m = 1; m <= 12; m++) {
          final http = serve((o) async => ok([], []));
          await notifier.loadMonth(DateTime(year, m, 1));
          final q = http.requests.single.queryParameters;
          final from = DateTime.parse('${q['from']}T00:00:00Z');
          final to = DateTime.parse('${q['to']}T00:00:00Z');
          expect(to.difference(from).inDays + 1, lessThanOrEqualTo(62));
        }
      }
    });
  });

  group('미리 이월에 쓴 날', () {
    test('앞 달 활동에 이 달의 날짜를 쓴 기록도 찾고, 앞 달 기록은 이 달 기록에 섞이지 않는다', () async {
      serve(
        (o) async => ok(
          [
            item(1, '2026-11-26', 'CARRYOVER', target: '2026-12-03'),
            item(2, '2026-12-09', 'CARRYOVER', target: '2026-12-18'),
            // 지난 날을 뒤에 쓴 것과 다른 달의 날짜는 "미리 쓴 날"이 아니다
            item(3, '2026-12-10', 'CARRYOVER', target: '2026-12-04'),
            item(4, '2026-12-16', 'CARRYOVER', target: '2027-01-08'),
            item(5, '2026-11-12', 'REGULAR'),
          ],
          [summary(2026, 11, 4, 4), summary(2026, 12, 4, 3)],
        ),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.items.map((i) => i.activityId), unorderedEquals([2, 3, 4]));
      expect(data.usedAhead.map((i) => i.activityId), [1, 2]);
      expect(data.usedAheadOn(DateTime(2026, 12, 3))!.activityId, 1);
      expect(data.usedAheadOn(DateTime(2026, 12, 18))!.activityId, 2);
      expect(data.usedAheadOn(DateTime(2026, 12, 4)), isNull);
      expect(data.periods, hasLength(1), reason: '앞 달의 기간은 보이지 않는다');
    });
  });

  group('응답 해석', () {
    test('항목과 요약을 읽는다 (요약은 서버 값 그대로)', () async {
      serve(
        (o) async => ok(
          [
            item(1, '2026-12-02', 'REGULAR'),
            item(2, '2026-12-10', 'CARRYOVER', target: '2026-12-11'),
            item(3, '2026-12-09', 'OTHER_GROUP'),
          ],
          [summary(2026, 12, 5, 2)],
        ),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.items, hasLength(3));
      expect(data.periods.single.guaranteedCount, 5);
      expect(data.periods.single.participatedCount, 2);
      final carry = data.items.firstWhere((e) => e.activityId == 2);
      expect(carry.kind, ParticipationKind.carryover);
      expect(carry.date, DateTime(2026, 12, 10));
      expect(carry.carryoverTargetDate, DateTime(2026, 12, 11));
      expect(carry.groupLabel, '수 1-3시');
      expect(carry.timeSlotLabel, '1-3시');
    });

    test('불참과 자유활동 참석은 받아도 달력에 보이는 목록에서는 빠진다', () async {
      serve(
        (o) async => ok(
          [
            item(1, '2026-12-02', 'REGULAR'),
            item(2, '2026-12-03', 'ABSENT'),
            item(3, '2026-12-04', 'FREE_ATTEND', free: true),
            item(4, '2026-12-05', 'OTHER_GROUP'),
            item(5, '2026-12-06', 'CARRYOVER', target: '2026-12-01'),
          ],
          [summary(2026, 12, 4, 2)],
        ),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.items, hasLength(5));
      expect(data.shown.map((e) => e.activityId), [1, 4, 5]);
      expect(data.shownOn(DateTime(2026, 12, 3)), isEmpty);
      expect(data.shownOn(DateTime(2026, 12, 4)), isEmpty);
    });

    test('서버가 모르는 종류를 주면 그 항목만 건너뛴다', () async {
      serve(
        (o) async => ok(
          [
            item(1, '2026-12-02', 'REGULAR'),
            item(2, '2026-12-03', 'SOMETHING_NEW'),
          ],
          [summary(2026, 12, 4, 1)],
        ),
      );
      await notifier.loadMonth(dec);
      expect(notifier.state.of(dec)!.items.map((e) => e.activityId), [1]);
    });

    test('보는 달과 겹치는 기간만, 시작일 순서로 쓴다 (달을 넘기는 회차는 들어간다)', () async {
      serve(
        (o) async => ok([], [
          periodJson(
            '2026-12-31',
            '2027-02-10',
            round: '2차 회비',
            id: 2,
            guaranteed: 6,
            done: 0,
          ),
          summary(2027, 2, 9, 9),
          periodJson(
            '2026-11-09',
            '2026-12-01',
            round: '1차 회비',
            guaranteed: 4,
            done: 3,
          ),
          summary(2026, 11, 8, 8),
          periodJson('2026-12-02', '2026-12-30', guaranteed: 4, done: 1),
        ]),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.periods.map((p) => p.period.label), [
        '1차 회비',
        '12월',
        '2차 회비',
      ]);
      final first = data.periods.first;
      expect(first.period.isRound, isTrue);
      expect(first.period.roundId, 1);
      expect(first.period.end, DateTime(2026, 12, 1));
      expect((first.guaranteedCount, first.participatedCount), (4, 3));
      expect(data.periods[1].period.isRound, isFalse);
    });

    test('횟수가 모두 0인 기간은 보이지 않는다 (하나라도 있으면 보인다)', () async {
      serve(
        (o) async => ok([], [
          periodJson('2026-12-01', '2026-12-05', guaranteed: 0, done: 0),
          periodJson('2026-12-06', '2026-12-10', guaranteed: 0, done: 1),
          periodJson('2026-12-11', '2026-12-31', guaranteed: 2, done: 0),
        ]),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.periods, hasLength(3));
      expect(data.shownPeriods.map((p) => p.period.start.day), [6, 11]);
    });

    test('서버의 오늘을 담는다', () async {
      expect(notifier.state.today, isNull);
      serve((o) async => ok([], []));
      await notifier.loadMonth(dec);
      expect(notifier.state.today, DateTime(2026, 12, 9));
    });

    test('periods가 없으면 기간도 없다 (옛 months로 대신하지 않는다)', () async {
      serve(
        (o) async => jsonResponse(200, {
          'success': true,
          'data': {
            'items': [],
            'months': [
              {
                'year': 2026,
                'month': 12,
                'guaranteedCount': 4,
                'participatedCount': 4,
              },
            ],
          },
        }),
      );
      await notifier.loadMonth(dec);
      expect(notifier.state.of(dec)!.periods, isEmpty);
    });

    test('보는 달 밖의 날짜 항목은 버린다', () async {
      serve(
        (o) async => ok(
          [item(1, '2026-12-02', 'REGULAR'), item(2, '2027-01-02', 'REGULAR')],
          [summary(2026, 12, 4, 1)],
        ),
      );
      await notifier.loadMonth(dec);
      expect(notifier.state.of(dec)!.items.map((e) => e.activityId), [1]);
    });

    test('이월은 가는 날(activityDate)에 있고 대신한 날은 설명용으로만 들고 있다', () async {
      serve(
        (o) async => ok(
          [item(2, '2026-12-10', 'CARRYOVER', target: '2026-12-18')],
          [summary(2026, 12, 4, 1)],
        ),
      );
      await notifier.loadMonth(dec);
      final data = notifier.state.of(dec)!;
      expect(data.shownOn(DateTime(2026, 12, 10)), hasLength(1));
      expect(data.shownOn(DateTime(2026, 12, 18)), isEmpty);
    });
  });

  group('오류', () {
    for (final status in [400, 401, 404, 500]) {
      test('$status 오류: 처음 받는 달이면 오류를 담고 기록은 없다', () async {
        // 401은 토큰 갱신을 시도하지만 토큰이 없어서 그대로 오류가 된다 (인증 만료 처리는 ApiClient가 한다)
        serve(
          (o) async => jsonResponse(status, {
            'success': false,
            'error': {'code': 'X', 'message': '서버 문구'},
          }),
        );
        await notifier.loadMonth(dec);
        expect(notifier.state.of(dec), isNull);
        expect(notifier.state.errorOf(dec), isA<DioException>());
        expect(notifier.state.isLoading(dec), isFalse);
      });
    }

    test('네트워크가 끊겨도 오류를 담는다', () async {
      serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      await notifier.loadMonth(dec);
      expect(notifier.state.errorOf(dec), isNotNull);
    });

    test('실패한 뒤 다시 시도하면(refresh) 성공하고 오류가 지워진다', () async {
      var fail = true;
      serve(
        (o) async => fail
            ? jsonResponse(500)
            : ok([item(1, '2026-12-02', 'REGULAR')], [summary(2026, 12, 4, 1)]),
      );
      await notifier.loadMonth(dec);
      expect(notifier.state.errorOf(dec), isNotNull);
      fail = false;
      await notifier.loadMonth(dec, refresh: true);
      expect(notifier.state.errorOf(dec), isNull);
      expect(notifier.state.of(dec)!.items, hasLength(1));
    });

    test('이미 받은 달의 갱신이 실패해도 받아 둔 기록은 그대로이고 오류는 켜지지 않는다', () async {
      var fail = false;
      serve(
        (o) async => fail
            ? jsonResponse(500)
            : ok([item(1, '2026-12-02', 'REGULAR')], [summary(2026, 12, 4, 1)]),
      );
      await notifier.loadMonth(dec);
      fail = true;
      await notifier.loadMonth(dec, refresh: true);
      expect(notifier.state.of(dec)!.items, hasLength(1));
      expect(notifier.state.errorOf(dec), isNull);
    });
  });

  group('캐시와 중복 요청', () {
    test('받아 둔 달은 다시 요청하지 않는다', () async {
      final http = serve((o) async => ok([], [summary(2026, 12, 4, 0)]));
      await notifier.loadMonth(dec);
      await notifier.loadMonth(dec);
      await notifier.loadMonth(DateTime(2026, 12, 20));
      expect(http.requests, hasLength(1));
    });

    test('달마다 따로 캐시한다 (다른 달로 갔다 와도 두 번 받지 않는다)', () async {
      final http = serve((o) async => ok([], []));
      await notifier.loadMonth(dec);
      await notifier.loadMonth(DateTime(2027, 1, 1));
      await notifier.loadMonth(dec);
      await notifier.loadMonth(DateTime(2027, 1, 1));
      expect(http.requests, hasLength(2));
      expect(http.requests[0].queryParameters['to'], '2026-12-31');
      expect(http.requests[1].queryParameters['to'], '2027-01-31');
    });

    test('같은 달을 받는 중에 또 부르면 요청을 만들지 않는다', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        await gate.future;
        return ok([], [summary(2026, 12, 4, 0)]);
      });
      final a = notifier.loadMonth(dec);
      final b = notifier.loadMonth(dec);
      final c = notifier.loadMonth(DateTime(2026, 12, 9));
      expect(notifier.state.isLoading(dec), isTrue);
      gate.complete();
      await Future.wait([a, b, c]);
      expect(http.requests, hasLength(1));
      expect(notifier.state.isLoading(dec), isFalse);
    });

    test('refresh는 받는 중이어도 새로 요청한다', () async {
      final http = serve((o) async => ok([], []));
      await notifier.loadMonth(dec);
      await notifier.loadMonth(dec, refresh: true);
      expect(http.requests, hasLength(2));
    });

    test('keepOnly는 보는 달만 남기고 다른 달의 캐시를 버린다 (그 달로 가면 새로 받는다)', () async {
      final http = serve((o) async => ok([], []));
      await notifier.loadMonth(dec);
      await notifier.loadMonth(DateTime(2027, 1, 1));
      notifier.keepOnly(dec);
      expect(notifier.state.of(dec), isNotNull);
      expect(notifier.state.of(DateTime(2027, 1, 1)), isNull);
      await notifier.loadMonth(DateTime(2027, 1, 1));
      expect(http.requests, hasLength(3));
    });
  });

  group('늦게 온 응답', () {
    test('같은 달을 다시 요청했을 때 먼저 보낸 요청의 늦은 응답은 무시한다', () async {
      final first = Completer<ResponseBody>();
      final second = Completer<ResponseBody>();
      var n = 0;
      serve((o) => (++n == 1 ? first : second).future);

      final a = notifier.loadMonth(dec);
      final b = notifier.loadMonth(dec, refresh: true);
      // 나중 요청이 먼저 도착한다
      second.complete(
        ok([item(2, '2026-12-09', 'REGULAR')], [summary(2026, 12, 4, 1)]),
      );
      await b;
      expect(notifier.state.of(dec)!.items.single.activityId, 2);
      // 먼저 보낸 요청이 늦게 도착해도 덮어쓰지 않는다
      first.complete(
        ok([item(1, '2026-12-02', 'REGULAR')], [summary(2026, 12, 4, 9)]),
      );
      await a;
      expect(notifier.state.of(dec)!.items.single.activityId, 2);
      expect(notifier.state.of(dec)!.periods.single.participatedCount, 1);
    });

    test('늦은 응답이 실패여도 나중 요청의 성공을 지우지 않는다', () async {
      final first = Completer<ResponseBody>();
      final second = Completer<ResponseBody>();
      var n = 0;
      serve((o) => (++n == 1 ? first : second).future);
      final a = notifier.loadMonth(dec);
      final b = notifier.loadMonth(dec, refresh: true);
      second.complete(ok([], [summary(2026, 12, 4, 1)]));
      await b;
      first.complete(jsonResponse(500));
      await a;
      expect(notifier.state.of(dec), isNotNull);
      expect(notifier.state.errorOf(dec), isNull);
    });

    test('다른 달의 응답은 서로 덮어쓰지 않는다 (월 이동 중 늦게 온 응답)', () async {
      final decGate = Completer<ResponseBody>();
      final janGate = Completer<ResponseBody>();
      serve(
        (o) => o.queryParameters['to'] == '2026-12-31'
            ? decGate.future
            : janGate.future,
      );
      final a = notifier.loadMonth(dec);
      final b = notifier.loadMonth(DateTime(2027, 1, 1));
      janGate.complete(
        ok([item(7, '2027-01-05', 'REGULAR')], [summary(2027, 1, 4, 1)]),
      );
      await b;
      decGate.complete(
        ok([item(1, '2026-12-02', 'REGULAR')], [summary(2026, 12, 5, 1)]),
      );
      await a;
      expect(notifier.state.of(dec)!.items.single.activityId, 1);
      expect(
        notifier.state.of(DateTime(2027, 1, 1))!.items.single.activityId,
        7,
      );
    });
  });

  group('달 키와 날짜 글자', () {
    test('monthKey는 달 두 자리, serverDate는 yyyy-MM-dd', () {
      expect(monthKey(DateTime(2026, 3, 9)), '2026-03');
      expect(monthKey(DateTime(2026, 12, 31)), '2026-12');
      expect(serverDate(DateTime(2026, 3, 9)), '2026-03-09');
      expect(serverDate(DateTime(2027, 1, 1)), '2027-01-01');
    });

    test('parseServerDate는 시각 없는 날짜이다', () {
      final d = parseServerDate('2026-12-09');
      expect(d, DateTime(2026, 12, 9));
      expect(d.hour, 0);
    });
  });

  group('행사 (GET /calendar)', () {
    late CalendarEventsNotifier events;
    setUp(() => events = CalendarEventsNotifier());
    tearDown(() => events.dispose());

    ResponseBody list(List<Map<String, Object?>> items) =>
        jsonResponse(200, {'success': true, 'data': items});

    test('예전 달력과 같은 호출이다: GET /calendar?year&month', () async {
      final http = serve(
        (o) async => list([
          {'id': 1, 'title': '송년회', 'date': '2026-12-19', 'memo': '저녁'},
        ]),
      );
      await events.loadMonth(DateTime(2026, 12, 9));
      final r = http.requests.single;
      expect(r.method, 'GET');
      expect(r.path, endsWith('/calendar'));
      expect(r.queryParameters, {'year': 2026, 'month': 12});
      final e = events.state.of(dec)!.single;
      expect(e.title, '송년회');
      expect(e.date, DateTime(2026, 12, 19));
      expect(e.memo, '저녁');
      expect(e.isOn(DateTime(2026, 12, 19)), isTrue);
      expect(e.isOn(DateTime(2026, 12, 18)), isFalse);
    });

    test('날짜에 시각이 붙어 와도 날짜만 쓴다', () {
      final e = CalendarEvent.fromJson({
        'id': 1,
        'title': 'x',
        'date': '2026-12-19T00:00:00',
      });
      expect(e.date, DateTime(2026, 12, 19));
    });

    test('캐시, 중복 요청, 늦은 응답 규칙이 참여 기록과 같다', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        await gate.future;
        return list([]);
      });
      final a = events.loadMonth(dec);
      final b = events.loadMonth(dec);
      gate.complete();
      await Future.wait([a, b]);
      await events.loadMonth(dec);
      expect(http.requests, hasLength(1));
    });

    test('행사 추가는 POST /admin/calendar에 제목, 날짜, 메모를 보내고 그 달을 다시 받는다', () async {
      final http = serve((o) async {
        if (o.method == 'POST') {
          return jsonResponse(200, {
            'success': true,
            'data': {'id': 5},
          });
        }
        return list([]);
      });
      final ok = await events.create('MT', DateTime(2026, 12, 19), null);
      expect(ok, isTrue);
      final post = http.requests.firstWhere((r) => r.method == 'POST');
      expect(post.path, endsWith('/admin/calendar'));
      expect(post.data, {'title': 'MT', 'date': '2026-12-19', 'memo': null});
      expect(
        http.requests.where((r) => r.method == 'GET'),
        hasLength(1),
        reason: '추가한 뒤 그 달을 다시 받는다',
      );
    });

    test('행사 추가가 실패하면 false이고 다시 받지 않는다', () async {
      final http = serve((o) async => jsonResponse(500));
      expect(await events.create('MT', DateTime(2026, 12, 19), 'm'), isFalse);
      expect(http.requests.where((r) => r.method == 'GET'), isEmpty);
    });

    test('행사 삭제는 DELETE /admin/calendar/{id}이고 그 달을 다시 받는다', () async {
      final http = serve((o) async => list([]));
      final ok = await events.delete(
        CalendarEvent(id: 7, title: 'x', date: DateTime(2026, 12, 19)),
      );
      expect(ok, isTrue);
      final del = http.requests.firstWhere((r) => r.method == 'DELETE');
      expect(del.path, endsWith('/admin/calendar/7'));
      expect(http.requests.where((r) => r.method == 'GET'), hasLength(1));
    });

    test('행사 삭제가 실패하면 false이다', () async {
      serve((o) async => jsonResponse(500));
      expect(
        await events.delete(
          CalendarEvent(id: 7, title: 'x', date: DateTime(2026, 12, 19)),
        ),
        isFalse,
      );
    });
  });
}
