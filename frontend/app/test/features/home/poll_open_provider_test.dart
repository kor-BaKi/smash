import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 홈의 열린 투표 조회(`GET /polls?status=open`): 요청, 응답 해석, 실패 때의 동작, 옛 목록과 섞이지 않음 (진짜 PollNotifier + 가짜 서버).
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

  Map<String, Object?> poll(
    int id, {
    bool expired = false,
    int? voted,
    String createdAt = '2026-12-01T10:00:00',
  }) => {
    'id': id,
    'title': '투표 $id',
    'description': null,
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': expired,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': createdAt,
    'myVotedOptionId': voted,
    'options': [
      {
        'id': id * 10,
        'content': '가',
        'orderIndex': 0,
        'voteCount': 1,
        'voters': [],
      },
      {
        'id': id * 10 + 1,
        'content': '나',
        'orderIndex': 1,
        'voteCount': 0,
        'voters': [],
      },
    ],
  };

  ResponseBody list(List<Map<String, Object?>> items) =>
      jsonResponse(200, {'success': true, 'data': items});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  group('요청과 응답 해석', () {
    test('GET /polls에 쿼리 status=open을 붙여 부른다', () async {
      final http = serve((o) async => list([poll(1)]));
      await notifier.loadOpenPolls();
      final r = http.requests.single;
      expect(r.method, 'GET');
      expect(r.path, endsWith('/polls'));
      expect(r.queryParameters, {'status': 'open'});
      expect(r.uri.query, 'status=open');
    });

    test('응답을 받은 순서 그대로 열린 투표로 담는다 (정렬은 서버가 최신순으로 준다)', () async {
      serve((o) async => list([poll(3), poll(2), poll(1)]));
      await notifier.loadOpenPolls();
      expect(notifier.state.openPolls.map((p) => p.id), [3, 2, 1]);
      expect(notifier.state.openLoaded, isTrue);
      expect(notifier.state.openLoading, isFalse);
      expect(notifier.state.openFailed, isFalse);
    });

    test(
      '내 선택(myVotedOptionId), 선택지별 득표 수, 마감 시각을 그대로 읽는다 (전체 목록 응답과 같은 모양)',
      () async {
        serve((o) async => list([poll(5, voted: 51)]));
        await notifier.loadOpenPolls();
        final p = notifier.state.openPolls.single;
        expect(p.myVotedOptionId, 51);
        expect(p.options.map((o) => o.voteCount), [1, 0]);
        expect(p.closedAt, '2026-12-20T14:00:00');
        expect(p.isExpired, isFalse);
      },
    );

    test('빈 응답이면 "받았고 비어 있음"이다 (자리 표시가 아니다)', () async {
      serve((o) async => list([]));
      await notifier.loadOpenPolls();
      expect(notifier.state.openLoaded, isTrue);
      expect(notifier.state.openPolls, isEmpty);
      expect(notifier.state.openFailed, isFalse);
    });

    test(
      '응답에 마감된 투표(isExpired)가 섞여 있어도 목록에는 담긴다 (홈이 isExpired를 보고 거른다)',
      () async {
        serve((o) async => list([poll(2, expired: true), poll(1)]));
        await notifier.loadOpenPolls();
        expect(notifier.state.openPolls.length, 2);
      },
    );
  });

  group('불러오는 중과 실패', () {
    test('처음 불러오는 동안은 openLoading이 켜지고 끝나면 꺼진다', () async {
      final gate = Completer<void>();
      serve((o) async {
        await gate.future;
        return list([poll(1)]);
      });
      final f = notifier.loadOpenPolls();
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.openLoading, isTrue);
      expect(notifier.state.openLoaded, isFalse);
      gate.complete();
      await f;
      expect(notifier.state.openLoading, isFalse);
    });

    test('조용한 불러오기는 불러오는 중으로 바꾸지 않는다', () async {
      final gate = Completer<void>();
      serve((o) async {
        await gate.future;
        return list([poll(1)]);
      });
      final f = notifier.loadOpenPolls(silent: true);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state.openLoading, isFalse);
      gate.complete();
      await f;
      expect(notifier.state.openLoaded, isTrue);
    });

    test('처음 받다가 실패하면 openFailed가 켜진다 (받은 적이 없다)', () async {
      serve((o) async => err(500, 'SERVER_ERROR'));
      await notifier.loadOpenPolls();
      expect(notifier.state.openFailed, isTrue);
      expect(notifier.state.openLoaded, isFalse);
      expect(notifier.state.openLoading, isFalse);
    });

    test('연결이 끊겨도(응답 없음) 처음 불러오기 실패로 다룬다', () async {
      serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      await notifier.loadOpenPolls();
      expect(notifier.state.openFailed, isTrue);
    });

    test('다시 시도해서 성공하면 실패 표시가 꺼지고 목록이 담긴다', () async {
      var fail = true;
      serve((o) async => fail ? err(500, 'SERVER_ERROR') : list([poll(1)]));
      await notifier.loadOpenPolls();
      fail = false;
      await notifier.loadOpenPolls();
      expect(notifier.state.openFailed, isFalse);
      expect(notifier.state.openPolls.length, 1);
    });

    test('이미 받은 뒤의 실패(새로고침 실패)는 보이던 투표를 그대로 두고 실패 표시를 켜지 않는다', () async {
      var fail = false;
      serve(
        (o) async => fail ? err(500, 'SERVER_ERROR') : list([poll(1), poll(2)]),
      );
      await notifier.loadOpenPolls();
      fail = true;
      await notifier.loadOpenPolls(silent: true);
      expect(notifier.state.openPolls.length, 2);
      expect(notifier.state.openLoaded, isTrue);
      expect(notifier.state.openFailed, isFalse);
      await notifier.loadOpenPolls();
      expect(
        notifier.state.openPolls.length,
        2,
        reason: '조용하지 않은 불러오기가 실패해도 그대로',
      );
      expect(notifier.state.openFailed, isFalse);
    });

    test('늦게 온 옛 응답이 더 나중에 시작한 불러오기의 결과를 덮어쓰지 않는다', () async {
      final first = Completer<void>();
      var call = 0;
      serve((o) async {
        call++;
        if (call == 1) {
          await first.future;
          return list([poll(1)]);
        }
        return list([poll(2)]);
      });
      final a = notifier.loadOpenPolls(silent: true);
      await Future<void>.delayed(Duration.zero);
      await notifier.loadOpenPolls(silent: true);
      expect(notifier.state.openPolls.single.id, 2);
      first.complete();
      await a;
      expect(notifier.state.openPolls.single.id, 2, reason: '옛 응답은 버려진다');
    });

    test('열린 투표 불러오기는 투표 응답 실패를 알리는 errorMessage를 건드리지 않는다', () async {
      serve((o) async => list([poll(1)]));
      notifier.state = notifier.state.copyWith(errorMessage: '투표에 실패했습니다.');
      await notifier.loadOpenPolls();
      expect(notifier.state.errorMessage, '투표에 실패했습니다.');
    });
  });

  group('옛 투표 목록과 섞이지 않는다', () {
    test('전체 목록(loadPolls)은 쿼리 없이 부르고 열린 투표(openPolls)를 바꾸지 않는다', () async {
      final http = serve((o) async {
        return o.queryParameters.containsKey('status')
            ? list([poll(1)])
            : list([poll(1), poll(2, expired: true)]);
      });
      await notifier.loadOpenPolls();
      await notifier.loadPolls();
      expect(http.requests.last.queryParameters, isEmpty);
      expect(notifier.state.polls.length, 2, reason: '옛 화면은 마감된 투표도 본다');
      expect(notifier.state.openPolls.length, 1, reason: '홈의 열린 투표는 그대로');
    });

    test('열린 투표 불러오기는 전체 목록(polls)을 바꾸지 않는다', () async {
      serve(
        (o) async => o.queryParameters.containsKey('status')
            ? list([poll(1)])
            : list([poll(1), poll(2, expired: true)]),
      );
      await notifier.loadPolls();
      await notifier.loadOpenPolls();
      expect(
        notifier.state.polls.length,
        2,
        reason: '옛 목록 화면의 마감 구역이 사라지지 않는다',
      );
    });
  });

  group('투표 응답, 다시 투표, 만들기, 종료 뒤의 갱신', () {
    test(
      '투표하면 POST /polls/{id}/vote {optionId}를 보내고 응답의 투표로 목록(전체, 열린)이 바뀐다',
      () async {
        final http = serve((o) async {
          if (o.method == 'POST') {
            return jsonResponse(200, {
              'success': true,
              'data': poll(1, voted: 10),
            });
          }
          return list([poll(1), poll(2)]);
        });
        await notifier.loadPolls();
        await notifier.loadOpenPolls();
        http.requests.clear();
        await notifier.vote(1, 10);
        final post = http.requests.single;
        expect(post.method, 'POST');
        expect(post.path, endsWith('/polls/1/vote'));
        expect(post.data, {'optionId': 10});
        expect(
          notifier.state.openPolls.firstWhere((p) => p.id == 1).myVotedOptionId,
          10,
        );
        expect(
          notifier.state.polls.firstWhere((p) => p.id == 1).myVotedOptionId,
          10,
        );
        expect(
          notifier.state.openPolls.firstWhere((p) => p.id == 2).myVotedOptionId,
          isNull,
        );
      },
    );

    test(
      '다시 투표(cancelVote)는 DELETE /polls/{id}/vote이고 응답으로 목록이 바뀐다 (삭제 뒤 다시 등록은 사용자가 한다)',
      () async {
        final http = serve((o) async {
          if (o.method == 'DELETE') {
            return jsonResponse(200, {'success': true, 'data': poll(1)});
          }
          return list([poll(1, voted: 10)]);
        });
        await notifier.loadOpenPolls();
        expect(notifier.state.openPolls.single.myVotedOptionId, 10);
        http.requests.clear();
        await notifier.cancelVote(1);
        expect(http.requests.single.method, 'DELETE');
        expect(http.requests.single.path, endsWith('/polls/1/vote'));
        expect(notifier.state.openPolls.single.myVotedOptionId, isNull);
      },
    );

    test('투표 뒤에 열린 투표를 다시 받으면 서버 값으로 맞는다', () async {
      var voted = false;
      serve((o) async {
        if (o.method == 'POST') {
          voted = true;
          return jsonResponse(200, {
            'success': true,
            'data': poll(1, voted: 10),
          });
        }
        return list([poll(1, voted: voted ? 10 : null)]);
      });
      await notifier.loadOpenPolls();
      await notifier.vote(1, 10);
      await notifier.loadOpenPolls(silent: true);
      expect(notifier.state.openPolls.single.myVotedOptionId, 10);
    });

    test('투표가 실패하면 목록은 그대로이고 errorMessage가 켜진다', () async {
      serve(
        (o) async =>
            o.method == 'POST' ? err(400, 'POLL_CLOSED') : list([poll(1)]),
      );
      await notifier.loadOpenPolls();
      await notifier.vote(1, 10);
      expect(notifier.state.openPolls.single.myVotedOptionId, isNull);
      expect(notifier.state.errorMessage, '투표에 실패했습니다.');
    });

    test('투표를 만들면 전체 목록과 열린 투표를 모두 다시 받는다 (새 투표가 홈에 바로 보인다)', () async {
      final http = serve((o) async {
        if (o.method == 'POST') {
          return jsonResponse(200, {'success': true, 'data': poll(9)});
        }
        return list([poll(9)]);
      });
      final ok = await notifier.create(
        title: '새 투표',
        isAnonymous: false,
        options: const ['가', '나'],
      );
      expect(ok, isTrue);
      final gets = http.requests.where((r) => r.method == 'GET').toList();
      expect(gets.length, 2);
      expect(gets.any((r) => r.queryParameters['status'] == 'open'), isTrue);
      expect(gets.any((r) => r.queryParameters.isEmpty), isTrue);
      expect(notifier.state.openPolls.single.id, 9);
    });

    test('투표를 종료하면 열린 투표도 다시 받는다 (닫힌 투표가 홈에서 사라진다)', () async {
      var closed = false;
      final http = serve((o) async {
        if (o.method == 'PATCH') {
          closed = true;
          return jsonResponse(200, {'success': true});
        }
        if (o.queryParameters['status'] == 'open') {
          return list(closed ? [] : [poll(1)]);
        }
        return list([poll(1, expired: closed)]);
      });
      await notifier.loadOpenPolls();
      expect(notifier.state.openPolls.length, 1);
      await notifier.close(1);
      expect(
        http.requests
            .where((r) => r.queryParameters['status'] == 'open')
            .length,
        2,
      );
      expect(notifier.state.openPolls, isEmpty);
    });
  });
}
