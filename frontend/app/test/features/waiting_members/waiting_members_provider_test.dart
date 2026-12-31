import 'dart:async';
import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/waiting_members/waiting_member_models.dart';
import 'package:app/features/waiting_members/waiting_members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출의 경로와 값(바뀌지 않았음), 삭제 직전 확인, 이중 실행 방지, 실패 뒤 서버 재확인, 오류 종류 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'success': true, 'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  ResponseBody err(int status, [String code = 'X']) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Map<String, Object?> person(
    int id,
    String name,
    String studentNo, [
    String status = 'PENDING',
  ]) => {
    'id': id,
    'name': name,
    'studentNo': studentNo,
    'status': status,
    'role': null,
    'groupId': null,
  };

  String path(RequestOptions o) => o.path.split('/api/v1').last;

  List<String> calls(FakeHttpAdapter h) => [
    for (final r in h.requests) '${r.method} ${path(r)}',
  ];

  /// [people]은 서버의 현재 목록이다 (함수라서 테스트 중에 바꿀 수 있다)
  FakeHttpAdapter serve({
    required List<Map<String, Object?>> Function() people,
    Future<ResponseBody> Function(RequestOptions)? onWrite,
    Future<ResponseBody> Function(RequestOptions)? onList,
  }) {
    final http = FakeHttpAdapter((o) async {
      final p = path(o);
      if (o.method == 'GET' && p == '/admin/members/pending') {
        return onList != null ? onList(o) : ok(people());
      }
      if (p.startsWith('/admin/members')) {
        if (onWrite != null) return onWrite(o);
        return o.method == 'POST' ? ok(person(99, '등록됨', '2026999')) : ok(null);
      }
      return err(404);
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  group('목록', () {
    test(
      'GET /admin/members/pending으로 받고 이름 가나다 순으로 놓는다. 모르는 상태는 건너뛴다',
      () async {
        final http = serve(
          people: () => [
            person(1, '하', '2026001'),
            person(2, '가', '2026002', 'REJECTED'),
            person(3, '나', '2026003'),
            person(4, '다', '2026004', 'ACTIVE'),
          ],
        );
        final n = WaitingMembersNotifier();
        await n.load();
        expect(calls(http), ['GET /admin/members/pending']);
        expect(n.state.items.map((m) => m.name), [
          '가',
          '나',
          '하',
        ], reason: '활동 중인 부원(ACTIVE)은 목록에 두지 않는다');
        expect(n.state.countOf(WaitingStatus.beforeSignup), 2);
        expect(n.state.countOf(WaitingStatus.rejected), 1);
      },
    );

    test('실패하면 failed이고 다시 시도하면 불러온다. 조용한 새로고침 실패는 보이던 목록을 지킨다', () async {
      var fail = true;
      serve(
        people: () => [person(1, '가', '2026001')],
        onList: (o) async => fail ? err(500) : ok([person(1, '가', '2026001')]),
      );
      final n = WaitingMembersNotifier();
      await n.load();
      expect(n.state.phase, WaitingPhase.failed);
      expect(n.state.loadError, isNotNull);
      fail = false;
      await n.load();
      expect(n.state.phase, WaitingPhase.ready);
      fail = true;
      await n.refresh();
      expect(n.state.phase, WaitingPhase.ready);
      expect(n.state.items, hasLength(1));
    });
  });

  group('불합격 처리와 취소', () {
    test(
      '불합격은 PATCH /admin/members/{id}/reject (본문 없음), 끝나면 목록을 다시 받는다',
      () async {
        var status = 'PENDING';
        final http = serve(
          people: () => [person(1, '가', '2026001', status)],
          onWrite: (o) async {
            status = 'REJECTED';
            return ok(null);
          },
        );
        final n = WaitingMembersNotifier();
        await n.load();
        http.requests.clear();
        expect(await n.reject(1), WaitingActionResult.done);
        expect(calls(http), [
          'PATCH /admin/members/1/reject',
          'GET /admin/members/pending',
        ]);
        expect(http.requests.first.data, isNull);
        expect(n.state.byId(1)!.status, WaitingStatus.rejected);
      },
    );

    test('불합격 취소는 PATCH /admin/members/{id}/restore', () async {
      final http = serve(people: () => [person(1, '가', '2026001', 'REJECTED')]);
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      await n.restore(1);
      expect(calls(http).first, 'PATCH /admin/members/1/restore');
    });

    test('상태가 맞지 않는 동작은 보내지 않는다 (불합격 계정의 불합격, 가입 전 계정의 취소, 없는 사람)', () async {
      final http = serve(
        people: () => [
          person(1, '가', '2026001', 'REJECTED'),
          person(2, '나', '2026002'),
        ],
      );
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.reject(1), WaitingActionResult.ignored);
      expect(await n.restore(2), WaitingActionResult.ignored);
      expect(await n.reject(99), WaitingActionResult.ignored);
      expect(http.requests, isEmpty);
    });

    test('처리 중에는 다시 보내지 않는다 (이중 탭 방지)', () async {
      final gate = Completer<void>();
      final http = serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      final first = n.reject(1);
      await Future<void>.delayed(Duration.zero);
      expect(n.state.busyIds, {1});
      expect(await n.reject(1), WaitingActionResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
      expect(n.state.busyIds, isEmpty);
    });

    test(
      '서버가 INVALID_STATUS(400)로 막으면 statusChanged이고 목록을 다시 받아 맞춘다',
      () async {
        var members = [person(1, '가', '2026001')];
        serve(
          people: () => members,
          onWrite: (o) async {
            members = []; // 그 사이에 가입해서 목록에서 사라졌다
            return err(400, 'INVALID_STATUS');
          },
        );
        final n = WaitingMembersNotifier();
        await n.load();
        expect(await n.reject(1), WaitingActionResult.statusChanged);
        expect(n.state.items, isEmpty);
      },
    );

    test(
      '404는 gone, 그 밖의 실패는 서버 목록을 다시 받고 failedRechecked, 다시 못 받으면 failedUnverified',
      () async {
        serve(
          people: () => [person(1, '가', '2026001')],
          onWrite: (o) async => err(404, 'RESOURCE_NOT_FOUND'),
        );
        var n = WaitingMembersNotifier();
        await n.load();
        expect(await n.reject(1), WaitingActionResult.gone);

        serve(
          people: () => [person(1, '가', '2026001')],
          onWrite: (o) async => err(500),
        );
        n = WaitingMembersNotifier();
        await n.load();
        expect(await n.reject(1), WaitingActionResult.failedRechecked);
        expect(n.state.lastError, isNotNull);

        var gets = 0;
        serve(
          people: () => [],
          onList: (o) async {
            gets++;
            if (gets == 1) return ok([person(1, '가', '2026001')]);
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          },
          onWrite: (o) async => throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          ),
        );
        n = WaitingMembersNotifier();
        await n.load();
        expect(await n.reject(1), WaitingActionResult.failedUnverified);
      },
    );
  });

  group('삭제', () {
    test(
      '새 전용 API DELETE /admin/members/pending/{id}를 보내고(기존 /admin/members/{id}는 부르지 않는다) 끝나면 목록을 다시 받는다',
      () async {
        var members = [person(1, '가', '2026001')];
        final http = serve(
          people: () => members,
          onWrite: (o) async {
            members = [];
            return ok(null);
          },
        );
        final n = WaitingMembersNotifier();
        await n.load();
        http.requests.clear();
        expect(await n.delete(1), WaitingDeleteResult.done);
        expect(calls(http), [
          'DELETE /admin/members/pending/1',
          'GET /admin/members/pending',
        ]);
        expect(
          http.requests.any((r) => path(r) == '/admin/members/1'),
          isFalse,
          reason: '기존 삭제 API를 부르지 않는다',
        );
        expect(n.state.items, isEmpty);
      },
    );

    test('삭제 전에 목록을 먼저 받지 않는다 (서버가 활동 중인 부원 삭제를 막는다)', () async {
      final http = serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => ok(null),
      );
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      await n.delete(1);
      expect(calls(http).first, 'DELETE /admin/members/pending/1');
    });

    test('성공 응답인데 다시 받은 목록에 그대로 있으면 notRemoved이고 화면은 서버 목록을 따른다', () async {
      final http = serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => ok(null), // 지운다고 했지만 목록은 그대로 (예전 서버의 버그와 같은 모양)
      );
      final n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.notRemoved);
      expect(n.state.byId(1), isNotNull);
      expect(http.requests.last.method, 'GET');
    });

    test('409 MEMBER_NOT_PENDING: notPending이고 목록을 다시 받아 맞춘다', () async {
      var members = [person(1, '가', '2026001')];
      final http = serve(
        people: () => members,
        onWrite: (o) async {
          members = []; // 그 사이에 가입해서 이 목록에서 사라졌다
          return err(409, 'MEMBER_NOT_PENDING');
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.delete(1), WaitingDeleteResult.notPending);
      expect(http.requests.last.method, 'GET', reason: '목록을 다시 받는다');
      expect(n.state.items, isEmpty);
      expect(n.state.busyIds, isEmpty);
    });

    test('409 ALREADY_DELETED: alreadyDeleted이고 목록을 다시 받는다', () async {
      var members = [person(1, '가', '2026001')];
      final http = serve(
        people: () => members,
        onWrite: (o) async {
          members = [];
          return err(409, 'ALREADY_DELETED');
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.delete(1), WaitingDeleteResult.alreadyDeleted);
      expect(http.requests.last.method, 'GET');
      expect(n.state.items, isEmpty);
    });

    test('404: notFound이고 목록을 다시 받는다 (이전처럼 지운 것으로 보지 않는다)', () async {
      var members = [person(1, '가', '2026001')];
      final http = serve(
        people: () => members,
        onWrite: (o) async {
          members = [];
          return err(404, 'RESOURCE_NOT_FOUND');
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.delete(1), WaitingDeleteResult.notFound);
      expect(http.requests.last.method, 'GET');
      expect(n.state.items, isEmpty);
    });

    test('409라도 코드가 다르거나 없으면 일반 실패로 본다 (코드를 모르면 일반 오류 문구로 폴백)', () async {
      serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => err(409, 'SOMETHING_NEW'),
      );
      var n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.failedRechecked);
      expect(n.state.lastError, isNotNull);

      serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => jsonResponse(409, {'success': false}),
      );
      n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.failedRechecked);
    });

    test('400(본인 계정 등)과 500은 일반 실패이고 목록은 다시 받는다', () async {
      final http = serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => err(400, 'INVALID_REQUEST'),
      );
      var n = WaitingMembersNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.delete(1), WaitingDeleteResult.failedRechecked);
      expect(http.requests.last.method, 'GET');

      serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async => err(500),
      );
      n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.failedRechecked);
    });

    test('요청은 실패했지만 서버 목록에서 사라져 있으면 doneAfterError (응답만 놓침)', () async {
      var members = [person(1, '가', '2026001')];
      serve(
        people: () => members,
        onWrite: (o) async {
          members = [];
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.doneAfterError);
    });

    test('요청도 목록 확인도 못 하면 failedUnverified', () async {
      var down = false;
      serve(
        people: () => [person(1, '가', '2026001')],
        onList: (o) async {
          if (down) {
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          }
          return ok([person(1, '가', '2026001')]);
        },
        onWrite: (o) async {
          down = true;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      expect(await n.delete(1), WaitingDeleteResult.failedUnverified);
      expect(n.state.busyIds, isEmpty);
    });

    test('처리 중에는 다시 보내지 않는다', () async {
      final gate = Completer<void>();
      final http = serve(
        people: () => [person(1, '가', '2026001')],
        onWrite: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = WaitingMembersNotifier();
      await n.load();
      final first = n.delete(1);
      await Future<void>.delayed(Duration.zero);
      expect(await n.delete(1), WaitingDeleteResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'DELETE'), hasLength(1));
    });
  });

  group('직접 등록', () {
    const input = WaitingRegisterInput(
      name: '홍길동',
      studentNo: '2026012345',
      department: '체육교육과',
      phone: '010-1234-5678',
    );

    test(
      'POST /admin/members로 이름, 학번, 학과, 전화번호를 보낸다 (본문은 예전과 같고 비워 둔 칸은 빈 글자)',
      () async {
        final http = serve(people: () => [person(1, '홍길동', '2026012345')]);
        final n = WaitingMembersNotifier();
        final out = await n.register(input);
        expect(out.kind, WaitingRegisterKind.done);
        final post = http.requests.firstWhere((r) => r.method == 'POST');
        expect(path(post), '/admin/members');
        expect(post.data, {
          'name': '홍길동',
          'studentNo': '2026012345',
          'department': '체육교육과',
          'phone': '010-1234-5678',
        });
        expect(
          calls(http).last,
          'GET /admin/members/pending',
          reason: '끝나면 목록을 다시 받는다',
        );

        final http2 = serve(people: () => []);
        await WaitingMembersNotifier().register(
          const WaitingRegisterInput(name: '가', studentNo: '1'),
        );
        expect(http2.requests.firstWhere((r) => r.method == 'POST').data, {
          'name': '가',
          'studentNo': '1',
          'department': '',
          'phone': '',
        });
      },
    );

    test(
      '같은 학번이 있으면(409) alreadyRegistered, 입력이 잘못되면(400) invalidInput',
      () async {
        serve(
          people: () => [],
          onWrite: (o) async => err(409, 'ALREADY_REGISTERED'),
        );
        expect(
          (await WaitingMembersNotifier().register(input)).kind,
          WaitingRegisterKind.alreadyRegistered,
        );
        serve(
          people: () => [],
          onWrite: (o) async => err(400, 'INVALID_INPUT'),
        );
        expect(
          (await WaitingMembersNotifier().register(input)).kind,
          WaitingRegisterKind.invalidInput,
        );
      },
    );

    test('요청이 실패했는데 서버 목록에 그 학번이 있으면 doneAfterError (중복 등록을 막는다)', () async {
      serve(
        people: () => [person(7, '홍길동', '2026012345')],
        onWrite: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      expect(
        (await WaitingMembersNotifier().register(input)).kind,
        WaitingRegisterKind.doneAfterError,
      );
    });

    test('실패하고 목록에도 없으면 failedRechecked, 목록도 못 받으면 failedUnverified', () async {
      serve(people: () => [], onWrite: (o) async => err(500));
      expect(
        (await WaitingMembersNotifier().register(input)).kind,
        WaitingRegisterKind.failedRechecked,
      );
      serve(
        people: () => [],
        onList: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
        onWrite: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(
        (await WaitingMembersNotifier().register(input)).kind,
        WaitingRegisterKind.failedUnverified,
      );
    });

    test('등록 중에는 다시 등록하지 않는다 (이중 탭 방지)', () async {
      final gate = Completer<void>();
      final http = serve(
        people: () => [],
        onWrite: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = WaitingMembersNotifier();
      final first = n.register(input);
      await Future<void>.delayed(Duration.zero);
      expect(n.state.registering, isTrue);
      expect((await n.register(input)).kind, WaitingRegisterKind.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(n.state.registering, isFalse);
    });
  });
}
