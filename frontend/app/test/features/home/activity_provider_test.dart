import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

Map<String, Object?> _activity(
  int id, {
  Map<String, Object?>? mine,
  bool closed = false,
}) => {
  'activityId': id,
  'activityDate': '2026-11-26',
  'groupId': 1,
  'groupLabel': '월 13:30 조',
  'activityType': 'REGULAR',
  'isMyGroup': true,
  'availableButtons': ['ATTEND', 'ABSENT'],
  'myParticipation': mine,
  'voteClosed': closed,
};

ResponseBody _list(List<Map<String, Object?>> items) =>
    jsonResponse(200, {'success': true, 'data': items});

ResponseBody _error(int status, String code) => jsonResponse(status, {
  'success': false,
  'error': {'code': code, 'message': '서버 문구'},
});

/// 활동 상태(진짜 ActivityNotifier + 가짜 서버): 불러오기, 응답, 취소, 이동 방법의 성공과 실패.
void main() {
  late HttpClientAdapter original;
  late ActivityNotifier notifier;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    notifier = ActivityNotifier();
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    notifier.dispose();
  });

  FakeHttpAdapter serve(
    Future<ResponseBody> Function(RequestOptions o) handler,
  ) {
    final adapter = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = adapter;
    return adapter;
  }

  group('이월 후보', () {
    test('열 때마다 앞서 받은 후보를 비우고 불러오는 중으로 바꾼다 (이전 후보가 남아 보이지 않는다)', () async {
      var round = 0;
      final gate = Completer<void>();
      serve((o) async {
        round++;
        if (round == 2) await gate.future;
        return jsonResponse(200, {
          'success': true,
          'data': round == 1
              ? [
                  {
                    'targetActivityId': 7,
                    'date': '2026-11-19',
                    'status': 'PAST_ABSENT',
                  },
                ]
              : [],
        });
      });
      await notifier.loadCarryoverCandidates(1);
      expect(notifier.state.carryoverCandidates.length, 1);

      final second = notifier.loadCarryoverCandidates(1);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.isLoadingCandidates, isTrue);
      expect(
        notifier.state.carryoverCandidates,
        isEmpty,
        reason: '이전 후보는 비워졌다',
      );
      expect(notifier.state.candidatesFailed, isFalse);
      gate.complete();
      await second;
      expect(notifier.state.isLoadingCandidates, isFalse);
      expect(notifier.state.carryoverCandidates, isEmpty);
    });

    test('불러오기가 실패하면 candidatesFailed가 켜지고 다시 불러오면 꺼진다', () async {
      var fail = true;
      serve(
        (o) async => fail
            ? _error(500, 'SERVER_ERROR')
            : jsonResponse(200, {'success': true, 'data': []}),
      );
      await notifier.loadCarryoverCandidates(1);
      expect(notifier.state.candidatesFailed, isTrue);
      expect(notifier.state.isLoadingCandidates, isFalse);
      fail = false;
      await notifier.loadCarryoverCandidates(1);
      expect(notifier.state.candidatesFailed, isFalse);
    });

    test('announce가 false이면 실패를 돌려주되 홈 스낵바 신호(failureSeq)는 올리지 않는다', () async {
      serve((o) async => _error(400, 'INVALID_CARRYOVER_TARGET'));
      final failure = await notifier.participate(
        activityId: 1,
        type: 'CARRYOVER',
        targetActivityId: 7,
        announce: false,
      );
      expect(failure?.code, 'INVALID_CARRYOVER_TARGET');
      expect(notifier.state.failureSeq, 0);
      expect(notifier.state.failure, isNull);
    });

    test('announce 기본값(true)이면 예전처럼 홈 스낵바 신호가 오른다', () async {
      serve((o) async => _error(400, 'INVALID_CARRYOVER_TARGET'));
      await notifier.participate(
        activityId: 1,
        type: 'CARRYOVER',
        targetActivityId: 7,
      );
      expect(notifier.state.failureSeq, 1);
      expect(notifier.state.failure, isNotNull);
    });
  });

  group('불러오기', () {
    test('성공하면 활동과 hasLoaded가 채워지고 오류는 지워진다', () async {
      serve((o) async => _list([_activity(1)]));
      await notifier.loadTodayActivities();
      expect(notifier.state.activities.length, 1);
      expect(notifier.state.hasLoaded, isTrue);
      expect(notifier.state.loadError, isNull);
      expect(notifier.state.isLoading, isFalse);
    });

    test('처음 불러오기가 실패하면 loadError가 남고 hasLoaded는 false다', () async {
      serve((o) async => _error(500, 'SERVER_ERROR'));
      await notifier.loadTodayActivities();
      expect(notifier.state.hasLoaded, isFalse);
      expect(notifier.state.loadError, isNotNull);
      expect(notifier.state.isLoading, isFalse);
    });

    test('조용한 불러오기는 불러오는 중 표시를 켜지 않는다', () async {
      final gate = Completer<void>();
      serve((o) async {
        await gate.future;
        return _list([_activity(1)]);
      });
      final future = notifier.loadTodayActivities(silent: true);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.isLoading, isFalse);
      gate.complete();
      await future;
      expect(notifier.state.activities.length, 1);
    });

    test('불러오는 중 표시는 일반 불러오기에서만 켜진다', () async {
      final gate = Completer<void>();
      serve((o) async {
        await gate.future;
        return _list([]);
      });
      final future = notifier.loadTodayActivities();
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.isLoading, isTrue);
      gate.complete();
      await future;
      expect(notifier.state.isLoading, isFalse);
    });

    test('조용한 불러오기가 실패해도 보이던 활동과 오류 없음이 그대로다', () async {
      var fail = false;
      serve(
        (o) async => fail ? _error(500, 'SERVER_ERROR') : _list([_activity(1)]),
      );
      await notifier.loadTodayActivities();
      fail = true;
      await notifier.loadTodayActivities(silent: true);
      expect(notifier.state.activities.length, 1);
      expect(notifier.state.loadError, isNull);
      expect(notifier.state.hasLoaded, isTrue);
    });

    test('일반 불러오기가 실패하면 보이던 활동은 그대로 두고 오류를 남긴다', () async {
      var fail = false;
      serve(
        (o) async => fail ? _error(500, 'SERVER_ERROR') : _list([_activity(1)]),
      );
      await notifier.loadTodayActivities();
      fail = true;
      await notifier.loadTodayActivities();
      expect(notifier.state.activities.length, 1);
      expect(notifier.state.loadError, isNotNull);
      expect(notifier.state.hasLoaded, isTrue);
    });

    test('늦게 도착한 옛 응답이 새 응답을 덮어쓰지 않는다 (가장 최근에 시작한 불러오기만 반영)', () async {
      final first = Completer<ResponseBody>();
      var calls = 0;
      serve((o) {
        calls++;
        return calls == 1 ? first.future : Future.value(_list([_activity(2)]));
      });
      final a = notifier.loadTodayActivities(silent: true);
      final b = notifier.loadTodayActivities(silent: true);
      await b;
      expect(notifier.state.activities.single.activityId, 2);
      first.complete(_list([_activity(1)]));
      await a;
      expect(
        notifier.state.activities.single.activityId,
        2,
        reason: '옛 응답은 버린다',
      );
    });
  });

  group('응답', () {
    test('성공: 올바른 본문으로 보내고, 서버 값으로 다시 불러오며, null을 돌려주고, 처리 중이 풀린다', () async {
      var answered = false;
      final adapter = serve((o) async {
        if (o.method == 'POST') {
          answered = true;
          return jsonResponse(200, {'success': true});
        }
        return _list([
          _activity(
            1,
            mine: answered ? {'participationId': 5, 'type': 'REGULAR'} : null,
          ),
        ]);
      });
      final result = await notifier.participate(activityId: 1, type: 'REGULAR');
      expect(result, isNull);
      final post = adapter.requests.firstWhere((r) => r.method == 'POST');
      expect(post.path, endsWith('/me/activities/1/participation'));
      expect(post.data, {'type': 'REGULAR'});
      expect(adapter.requests.where((r) => r.method == 'GET').length, 1);
      expect(notifier.state.activities.single.myParticipation?.type, 'REGULAR');
      expect(notifier.state.busyActivityIds, isEmpty);
      expect(notifier.state.failure, isNull);
    });

    test('이월은 대상 활동 id를 함께 보낸다', () async {
      final adapter = serve(
        (o) async => o.method == 'POST' ? jsonResponse(200) : _list([]),
      );
      await notifier.participate(
        activityId: 1,
        type: 'CARRYOVER',
        targetActivityId: 7,
      );
      final post = adapter.requests.firstWhere((r) => r.method == 'POST');
      expect(post.data, {'type': 'CARRYOVER', 'targetActivityId': 7});
    });

    test('서버 응답을 기다리는 동안 화면의 응답은 바뀌지 않고 처리 중으로만 보인다 (미리 바꿔 보이지 않는다)', () async {
      final gate = Completer<ResponseBody>();
      serve(
        (o) => o.method == 'POST'
            ? gate.future
            : Future.value(_list([_activity(1)])),
      );
      await notifier.loadTodayActivities();
      final future = notifier.participate(activityId: 1, type: 'REGULAR');
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.activities.single.myParticipation, isNull);
      expect(notifier.state.busyActivityIds, {1});
      gate.complete(jsonResponse(200));
      await future;
      expect(notifier.state.busyActivityIds, isEmpty);
    });

    test('처리 중인 활동에 다시 누르면 요청이 한 번만 간다', () async {
      final gate = Completer<ResponseBody>();
      final adapter = serve(
        (o) => o.method == 'POST' ? gate.future : Future.value(_list([])),
      );
      final first = notifier.participate(activityId: 1, type: 'REGULAR');
      await Future<void>.delayed(Duration.zero);
      final second = await notifier.participate(activityId: 1, type: 'ABSENT');
      expect(second, isNull);
      gate.complete(jsonResponse(200));
      await first;
      expect(adapter.requests.where((r) => r.method == 'POST').length, 1);
    });

    test('다른 활동은 동시에 처리할 수 있다', () async {
      final gate = Completer<ResponseBody>();
      serve((o) => o.method == 'POST' ? gate.future : Future.value(_list([])));
      final a = notifier.participate(activityId: 1, type: 'REGULAR');
      final b = notifier.participate(activityId: 2, type: 'REGULAR');
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.busyActivityIds, {1, 2});
      gate.complete(jsonResponse(200));
      await Future.wait([a, b]);
      expect(notifier.state.busyActivityIds, isEmpty);
    });

    test(
      'VOTE_CLOSED: 실패를 알리고(seq 증가), 활동을 다시 불러와 서버 상태로 맞추고, 처리 중이 풀린다',
      () async {
        var closed = false;
        final adapter = serve((o) async {
          if (o.method == 'POST') {
            closed = true;
            return _error(400, 'VOTE_CLOSED');
          }
          return _list([_activity(1, closed: closed)]);
        });
        final failure = await notifier.participate(
          activityId: 1,
          type: 'REGULAR',
        );
        expect(failure?.code, 'VOTE_CLOSED');
        expect(failure?.message, '마감됐어요. 응답은 바꿀 수 없어요.');
        expect(notifier.state.failure, same(failure));
        expect(notifier.state.failureSeq, 1);
        expect(
          adapter.requests.where((r) => r.method == 'GET').length,
          1,
          reason: '어긋났으니 다시 불러온다',
        );
        expect(
          notifier.state.activities.single.voteClosed,
          isTrue,
          reason: '마감 상태는 서버가 다시 알려 준 값',
        );
        expect(notifier.state.busyActivityIds, isEmpty);
      },
    );

    test('연결 실패: 실패를 알리지만 다시 불러오지 않고, 고른 응답은 서버에 없으므로 그대로 응답 전이다', () async {
      final adapter = serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      final failure = await notifier.participate(
        activityId: 1,
        type: 'REGULAR',
      );
      expect(failure?.reload, isFalse);
      expect(adapter.requests.where((r) => r.method == 'GET'), isEmpty);
      expect(notifier.state.failureSeq, 1);
      expect(notifier.state.busyActivityIds, isEmpty);
    });

    test('이월 실패(INVALID_CARRYOVER_TARGET)는 이월 문구이고 다시 불러온다', () async {
      final adapter = serve(
        (o) async => o.method == 'POST'
            ? _error(400, 'INVALID_CARRYOVER_TARGET')
            : _list([]),
      );
      final failure = await notifier.participate(
        activityId: 1,
        type: 'CARRYOVER',
        targetActivityId: 3,
      );
      expect(failure?.message, '이월할 수 없는 날짜예요. 다시 골라 주세요.');
      expect(adapter.requests.where((r) => r.method == 'GET').length, 1);
    });

    test('서버에 반영된 뒤 다시 불러오기가 실패해도 응답은 성공이다 (실패로 알리지 않는다)', () async {
      serve(
        (o) async => o.method == 'POST'
            ? jsonResponse(200)
            : _error(500, 'SERVER_ERROR'),
      );
      final result = await notifier.participate(activityId: 1, type: 'REGULAR');
      expect(result, isNull);
      expect(notifier.state.failure, isNull);
      expect(notifier.state.busyActivityIds, isEmpty);
    });
  });

  group('다시 선택(응답 취소)', () {
    test('성공: DELETE 뒤에 다시 불러와 서버 값으로 맞춘다', () async {
      var cancelled = false;
      final adapter = serve((o) async {
        if (o.method == 'DELETE') {
          cancelled = true;
          return jsonResponse(200);
        }
        return _list([
          _activity(
            1,
            mine: cancelled ? null : {'participationId': 5, 'type': 'REGULAR'},
          ),
        ]);
      });
      await notifier.loadTodayActivities();
      expect(notifier.state.activities.single.myParticipation, isNotNull);
      final result = await notifier.cancelParticipation(1);
      expect(result, isNull);
      expect(
        adapter.requests.any(
          (r) =>
              r.method == 'DELETE' &&
              r.path.endsWith('/me/activities/1/participation'),
        ),
        isTrue,
      );
      expect(notifier.state.activities.single.myParticipation, isNull);
      expect(notifier.state.busyActivityIds, isEmpty);
    });

    test('서버를 기다리는 동안 응답은 지워 보이지 않는다', () async {
      final gate = Completer<ResponseBody>();
      serve(
        (o) => o.method == 'DELETE'
            ? gate.future
            : Future.value(
                _list([
                  _activity(1, mine: {'participationId': 5, 'type': 'REGULAR'}),
                ]),
              ),
      );
      await notifier.loadTodayActivities();
      final future = notifier.cancelParticipation(1);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.activities.single.myParticipation, isNotNull);
      expect(notifier.state.busyActivityIds, {1});
      gate.complete(jsonResponse(200));
      await future;
    });

    test('마감 뒤 취소(VOTE_CLOSED)는 실패로 알리고 서버의 마감 상태로 맞춘다', () async {
      serve(
        (o) async => o.method == 'DELETE'
            ? _error(400, 'VOTE_CLOSED')
            : _list([
                _activity(
                  1,
                  mine: {'participationId': 5, 'type': 'REGULAR'},
                  closed: true,
                ),
              ]),
      );
      final failure = await notifier.cancelParticipation(1);
      expect(failure?.code, 'VOTE_CLOSED');
      expect(notifier.state.activities.single.voteClosed, isTrue);
    });

    test('취소가 실패해도 처리 중이 풀려 다시 누를 수 있다', () async {
      serve(
        (o) async =>
            o.method == 'DELETE' ? _error(500, 'SERVER_ERROR') : _list([]),
      );
      final failure = await notifier.cancelParticipation(1);
      expect(failure, isNotNull);
      expect(notifier.state.busyActivityIds, isEmpty);
    });

    test('응답 기록이 없으면(RESOURCE_NOT_FOUND) 취소 문구로 알리고 다시 불러온다', () async {
      serve(
        (o) async => o.method == 'DELETE'
            ? _error(404, 'RESOURCE_NOT_FOUND')
            : _list([_activity(1)]),
      );
      final failure = await notifier.cancelParticipation(1);
      expect(failure?.message, '활동을 찾을 수 없어요. 화면을 새로 불러왔어요.');
      expect(notifier.state.activities.single.myParticipation, isNull);
    });
  });

  group('이동 방법', () {
    Map<String, Object?> mine() => {'participationId': 5, 'type': 'REGULAR'};

    test('성공: 바로 바뀌어 보이고 그대로 남으며 PATCH 본문이 맞다', () async {
      final adapter = serve(
        (o) async => o.method == 'PATCH'
            ? jsonResponse(200)
            : _list([_activity(1, mine: mine())]),
      );
      await notifier.loadTodayActivities();
      final result = await notifier.updateTravelType(1, 'TOGETHER');
      expect(result, isNull);
      final patch = adapter.requests.firstWhere((r) => r.method == 'PATCH');
      expect(patch.path, endsWith('/me/activities/1/travel-type'));
      expect(patch.data, {'travelType': 'TOGETHER'});
      expect(
        notifier.state.activities.single.myParticipation?.travelType,
        'TOGETHER',
      );
    });

    test('실패하면 원래 값으로 되돌리고 실패를 알린다 (NOT_PARTICIPATED는 먼저 응답하라는 문구)', () async {
      serve(
        (o) async => o.method == 'PATCH'
            ? _error(400, 'NOT_PARTICIPATED')
            : _list([_activity(1, mine: mine())]),
      );
      await notifier.loadTodayActivities();
      final failure = await notifier.updateTravelType(1, 'ALONE');
      expect(failure?.message, '먼저 참여를 응답해 주세요.');
      expect(
        notifier.state.activities.single.myParticipation?.travelType,
        isNull,
      );
      expect(notifier.state.failureSeq, 1);
    });

    test('연결 실패도 되돌리고 중앙 문구로 알린다', () async {
      var first = true;
      serve((o) async {
        if (o.method == 'PATCH') {
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        }
        if (first) {
          first = false;
          return _list([_activity(1, mine: mine())]);
        }
        return _list([_activity(1, mine: mine())]);
      });
      await notifier.loadTodayActivities();
      final failure = await notifier.updateTravelType(1, 'TOGETHER');
      expect(failure?.reload, isFalse);
      expect(
        notifier.state.activities.single.myParticipation?.travelType,
        isNull,
      );
    });
  });

  test('clearFailure는 실패를 지우고 seq는 그대로 둔다', () async {
    serve((o) async => _error(400, 'VOTE_CLOSED'));
    await notifier.participate(activityId: 1, type: 'REGULAR');
    expect(notifier.state.failure, isNotNull);
    notifier.clearFailure();
    expect(notifier.state.failure, isNull);
    expect(notifier.state.failureSeq, 1);
  });
}
