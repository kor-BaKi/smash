import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 투표 바꾸기(`PollNotifier.changeVote`)와 투표 만들기 실패 코드: 호출 순서(DELETE 다음 POST), 경로와 값,
/// 실패별 동작, 연타, 모든 목록에 반영 (진짜 PollNotifier + 가짜 서버).
void main() {
  late HttpClientAdapter original;
  late PollNotifier notifier;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    notifier = PollNotifier();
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

  /// 선택지 id는 10, 11. [voted]는 내 선택지 id
  Map<String, Object?> poll({
    int? voted,
    bool expired = false,
    List<String> voters0 = const [],
    List<String> voters1 = const [],
  }) {
    final c0 = voters0.length + (voted == 10 ? 1 : 0);
    final c1 = voters1.length + (voted == 11 ? 1 : 0);
    return {
      'id': 1,
      'title': '투표 1',
      'description': null,
      'isAnonymous': false,
      'isClosed': false,
      'isExpired': expired,
      'closedAt': '2026-12-20T14:00:00',
      'createdAt': '2026-12-01T10:00:00',
      'myVotedOptionId': voted,
      'options': [
        {
          'id': 10,
          'content': '토요일',
          'orderIndex': 0,
          'voteCount': c0,
          'voters': voters0,
        },
        {
          'id': 11,
          'content': '일요일',
          'orderIndex': 1,
          'voteCount': c1,
          'voters': voters1,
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

  void seed({int? voted = 10}) {
    final p = PollInfo.fromJson(poll(voted: voted));
    notifier.state = notifier.state.copyWith(
      selectedPoll: p,
      polls: [p],
      openPolls: [p],
    );
  }

  List<String> calls(FakeHttpAdapter http) => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  group('투표 바꾸기: 호출', () {
    test(
      'DELETE /polls/1/vote 다음 POST /polls/1/vote {optionId} 순서로 부른다',
      () async {
        seed();
        final http = serve((o) async {
          if (o.method == 'DELETE') return ok(poll());
          return ok(poll(voted: 11));
        });
        final result = await notifier.changeVote(1, 11);
        expect(result, PollChangeResult.success);
        expect(calls(http), ['DELETE /polls/1/vote', 'POST /polls/1/vote']);
        expect(http.requests[0].data, isNull);
        expect(http.requests[1].data, {'optionId': 11});
      },
    );

    test('성공하면 상세, 전체 목록, 열린 투표 목록 모두 새 투표를 반영한다', () async {
      seed();
      serve(
        (o) async => o.method == 'DELETE' ? ok(poll()) : ok(poll(voted: 11)),
      );
      await notifier.changeVote(1, 11);
      expect(notifier.state.selectedPoll!.myVotedOptionId, 11);
      expect(notifier.state.polls.single.myVotedOptionId, 11);
      expect(notifier.state.openPolls.single.myVotedOptionId, 11);
      expect(notifier.state.isSubmitting, isFalse);
      expect(notifier.state.errorMessage, isNull);
    });

    test('두 호출 사이에 화면의 내 투표가 비는 순간이 없다 (투표 안 한 상태가 깜박이지 않는다)', () async {
      seed();
      final gate = Completer<void>();
      serve((o) async {
        if (o.method == 'DELETE') return ok(poll());
        await gate.future;
        return ok(poll(voted: 11));
      });
      final seen = <int?>[];
      final remove = notifier.addListener((s) {
        seen.add(s.selectedPoll?.myVotedOptionId);
      });
      final future = notifier.changeVote(1, 11);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // POST를 기다리는 동안에도 내 기존 투표가 그대로 보인다
      expect(notifier.state.selectedPoll!.myVotedOptionId, 10);
      expect(notifier.state.isSubmitting, isTrue);
      gate.complete();
      await future;
      remove();
      expect(seen.contains(null), isFalse);
      expect(seen.last, 11);
    });

    test('기명 투표: 바뀐 선택을 반영한 투표자 이름이 상세와 목록에 들어온다', () async {
      final before = PollInfo.fromJson(poll(voted: 10, voters0: ['나', '하늘']));
      notifier.state = notifier.state.copyWith(
        selectedPoll: before,
        polls: [before],
        openPolls: [before],
      );
      serve(
        (o) async => o.method == 'DELETE'
            ? ok(poll(voters0: ['하늘']))
            : ok(poll(voted: 11, voters0: ['하늘'], voters1: ['나'])),
      );
      await notifier.changeVote(1, 11);
      final p = notifier.state.selectedPoll!;
      expect(p.options[0].voters, ['하늘']);
      expect(p.options[1].voters, ['나']);
      expect(notifier.state.openPolls.single.options[1].voters, ['나']);
    });
  });

  group('투표 바꾸기: 실패', () {
    test('DELETE가 실패하면 POST를 부르지 않고 내 기존 투표가 그대로이다', () async {
      seed();
      final http = serve((o) async => err(500, 'SERVER_ERROR'));
      final result = await notifier.changeVote(1, 11);
      expect(result, PollChangeResult.deleteFailed);
      expect(calls(http), ['DELETE /polls/1/vote']);
      expect(notifier.state.selectedPoll!.myVotedOptionId, 10);
      expect(notifier.state.polls.single.myVotedOptionId, 10);
      expect(notifier.state.isSubmitting, isFalse);
    });

    test('네트워크가 끊겨 DELETE가 실패해도 같다', () async {
      seed();
      final http = serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(await notifier.changeVote(1, 11), PollChangeResult.deleteFailed);
      expect(calls(http), hasLength(1));
      expect(notifier.state.selectedPoll!.myVotedOptionId, 10);
    });

    test('DELETE를 서버가 마감으로 거절하면 closed이고 상세를 다시 받아 마감으로 보인다', () async {
      seed();
      final http = serve((o) async {
        if (o.method == 'DELETE') return err(400, 'POLL_CLOSED');
        return ok(poll(voted: 10, expired: true));
      });
      final result = await notifier.changeVote(1, 11);
      expect(result, PollChangeResult.closed);
      expect(calls(http), ['DELETE /polls/1/vote', 'GET /polls/1']);
      expect(notifier.state.selectedPoll!.isExpired, isTrue);
      expect(notifier.state.selectedPoll!.myVotedOptionId, 10);
    });

    test('DELETE는 됐는데 POST가 실패하면 서버에서 다시 받아 투표 없는 상태로 보인다', () async {
      seed();
      final http = serve((o) async {
        if (o.method == 'DELETE') return ok(poll());
        if (o.method == 'POST') return err(500, 'SERVER_ERROR');
        return ok(poll()); // GET /polls/1: 서버에는 내 투표가 없다
      });
      final result = await notifier.changeVote(1, 11);
      expect(result, PollChangeResult.voteFailed);
      expect(calls(http), [
        'DELETE /polls/1/vote',
        'POST /polls/1/vote',
        'GET /polls/1',
      ]);
      expect(notifier.state.selectedPoll!.myVotedOptionId, isNull);
      expect(notifier.state.polls.single.myVotedOptionId, isNull);
      expect(notifier.state.openPolls.single.myVotedOptionId, isNull);
      expect(notifier.state.selectedPoll!.totalVotes, 0, reason: '지운 뒤의 득표 수');
      expect(notifier.state.isSubmitting, isFalse);
    });

    test('POST가 실패하고 다시 받기도 실패해도 지운 결과(투표 없음)를 보인다', () async {
      seed();
      serve((o) async {
        if (o.method == 'DELETE') return ok(poll());
        return err(500, 'SERVER_ERROR');
      });
      final result = await notifier.changeVote(1, 11);
      expect(result, PollChangeResult.voteFailed);
      expect(notifier.state.selectedPoll!.myVotedOptionId, isNull);
      expect(notifier.state.errorMessage, isNull);
    });

    test('POST를 서버가 마감으로 거절하면(그 사이에 마감) voteFailedClosed', () async {
      seed();
      serve((o) async {
        if (o.method == 'DELETE') return ok(poll());
        if (o.method == 'POST') return err(400, 'POLL_CLOSED');
        return ok(poll(expired: true));
      });
      final result = await notifier.changeVote(1, 11);
      expect(result, PollChangeResult.voteFailedClosed);
      expect(notifier.state.selectedPoll!.myVotedOptionId, isNull);
      expect(notifier.state.selectedPoll!.isExpired, isTrue);
    });
  });

  group('투표 바꾸기: 연타', () {
    test('진행 중에 다시 부르면 아무것도 하지 않는다 (busy)', () async {
      seed();
      final gate = Completer<void>();
      final http = serve((o) async {
        if (o.method == 'DELETE') {
          await gate.future;
          return ok(poll());
        }
        return ok(poll(voted: 11));
      });
      final first = notifier.changeVote(1, 11);
      final second = await notifier.changeVote(1, 10);
      expect(second, PollChangeResult.busy);
      gate.complete();
      expect(await first, PollChangeResult.success);
      expect(calls(http), ['DELETE /polls/1/vote', 'POST /polls/1/vote']);
      expect(http.requests[1].data, {'optionId': 11});
    });

    test('끝난 뒤에는 다시 바꿀 수 있다', () async {
      seed();
      var voted = 10;
      serve((o) async {
        if (o.method == 'DELETE') return ok(poll());
        voted = (o.data as Map)['optionId'] as int;
        return ok(poll(voted: voted));
      });
      expect(await notifier.changeVote(1, 11), PollChangeResult.success);
      expect(await notifier.changeVote(1, 10), PollChangeResult.success);
      expect(voted, 10);
    });
  });

  group('투표 만들기 실패 코드', () {
    Future<bool> create() => notifier.create(
      title: 'MT',
      isAnonymous: false,
      closedAt: '2026-12-01T10:00:00',
      options: const ['가', '나'],
    );

    test('INVALID_CLOSE_TIME을 서버가 주면 그 코드를 담는다', () async {
      serve((o) async => err(400, 'INVALID_CLOSE_TIME'));
      expect(await create(), isFalse);
      expect(notifier.state.createErrorCode, 'INVALID_CLOSE_TIME');
      expect(notifier.state.errorMessage, isNotNull);
    });

    test('다른 코드나 코드가 없는 실패는 그 값을 담는다 (네트워크 오류는 null)', () async {
      serve((o) async => err(400, 'INVALID_INPUT'));
      await create();
      expect(notifier.state.createErrorCode, 'INVALID_INPUT');
      serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      await create();
      expect(notifier.state.createErrorCode, isNull);
    });

    test('다시 만들기를 시작하면 이전 코드가 지워지고, 성공하면 남지 않는다', () async {
      serve((o) async => err(400, 'INVALID_CLOSE_TIME'));
      await create();
      expect(notifier.state.createErrorCode, isNotNull);
      serve((o) async => o.method == 'POST' ? ok(poll()) : ok([poll()]));
      expect(await create(), isTrue);
      expect(notifier.state.createErrorCode, isNull);
    });

    test('다른 상태 변경(목록 불러오기)으로는 코드가 지워지지 않는다', () async {
      serve((o) async => err(400, 'INVALID_CLOSE_TIME'));
      await create();
      serve((o) async => ok([poll()]));
      await notifier.loadPolls();
      expect(notifier.state.createErrorCode, 'INVALID_CLOSE_TIME');
    });

    test('서버로 보내는 값은 그대로이다 (경로, 마감 시각, 선택지)', () async {
      final http = serve((o) async => err(400, 'INVALID_CLOSE_TIME'));
      await create();
      final r = http.requests.single;
      expect(r.method, 'POST');
      expect(r.path, endsWith('/admin/polls'));
      expect((r.data as Map)['closedAt'], '2026-12-01T10:00:00');
      expect((r.data as Map)['options'], ['가', '나']);
    });
  });

  group('serverErrorCodeOf', () {
    test('응답의 error.code를 읽고 없으면 null', () {
      DioException e(Object? data) => DioException(
        requestOptions: RequestOptions(path: '/x'),
        response: Response(
          requestOptions: RequestOptions(path: '/x'),
          statusCode: 400,
          data: data,
        ),
      );
      expect(
        serverErrorCodeOf(
          e({
            'success': false,
            'error': {'code': 'POLL_CLOSED'},
          }),
        ),
        'POLL_CLOSED',
      );
      expect(serverErrorCodeOf(e('text')), isNull);
      expect(serverErrorCodeOf(e({'error': 'x'})), isNull);
      expect(serverErrorCodeOf(Exception('x')), isNull);
      expect(serverErrorCodeOf(null), isNull);
    });
  });
}
