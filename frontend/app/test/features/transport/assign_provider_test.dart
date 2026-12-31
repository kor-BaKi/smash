import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/transport/assign_model.dart';
import 'package:app/features/transport/assign_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출 5개의 경로, 값, 순서와 실패별 동작 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  late TransportAssignNotifier notifier;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    notifier = TransportAssignNotifier();
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    notifier.dispose();
  });

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code, [String message = '서버 문구']) =>
      jsonResponse(status, {
        'success': false,
        'error': {'code': code, 'message': message},
      });

  Map<String, Object?> today(
    int id, {
    bool mine = false,
    String label = '목 1-3시',
  }) => {
    'activityId': id,
    'activityDate': '2026-12-10',
    'groupId': 1,
    'groupLabel': label,
    'activityType': 'REGULAR',
    'isMyGroup': mine,
    'availableButtons': <String>[],
    'myParticipation': null,
    'voteClosed': false,
  };

  Map<String, Object?> person(
    int id,
    String name,
    String? travel, {
    String type = 'REGULAR',
  }) => {
    'userId': id,
    'name': name,
    'studentNo': '2026${id.toString().padLeft(4, '0')}',
    'participationType': type,
    'travelType': travel,
  };

  Map<String, Object?> taxi(int id, int number, List<int> members) => {
    'groupId': id,
    'groupNumber': number,
    'members': [
      for (final m in members)
        {'userId': m, 'name': '이름$m', 'travelType': null},
    ],
  };

  List<Map<String, Object?>> people([int n = 8]) => [
    for (var i = 1; i <= n; i++) person(i, '이름$i', 'TOGETHER'),
  ];

  /// 서버 흉내. [groups]는 서버가 가진 배정이고 POST가 오면 바뀐다
  late List<Map<String, Object?>> serverGroups;
  late List<Map<String, Object?>> participants;
  late List<Map<String, Object?>> todayList;

  FakeHttpAdapter serve({
    Future<ResponseBody> Function(RequestOptions o)? onPost,
    Future<ResponseBody> Function(RequestOptions o)? onDelete,
    Future<ResponseBody> Function(RequestOptions o)? onGetGroups,
  }) {
    final adapter = FakeHttpAdapter((o) async {
      final path = o.path.split('/api/v1').last;
      if (path == '/me/activities/today') return ok(todayList);
      if (path == '/activities/1/transport-groups' && o.method == 'GET') {
        return onGetGroups != null ? onGetGroups(o) : ok(serverGroups);
      }
      if (path == '/admin/activities/1/participants') return ok(participants);
      if (path == '/admin/activities/1/transport-groups') {
        if (o.method == 'POST') {
          if (onPost != null) return onPost(o);
          final body = o.data as Map;
          serverGroups = [
            for (var i = 0; i < (body['groups'] as List).length; i++)
              taxi(100 + i, i + 1, [
                for (final m
                    in (body['groups'] as List)[i]['memberIds'] as List)
                  m as int,
              ]),
          ];
          return ok(serverGroups);
        }
        if (o.method == 'DELETE') {
          if (onDelete != null) return onDelete(o);
          serverGroups = [];
          return ok(null);
        }
      }
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    ApiClient.instance.httpClientAdapter = adapter;
    return adapter;
  }

  setUp(() {
    serverGroups = [];
    participants = people();
    todayList = [today(1, mine: true)];
  });

  List<String> calls(FakeHttpAdapter http) => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  Future<void> loaded() async {
    await notifier.load();
    expect(notifier.state.phase, AssignPhase.ready);
  }

  void fillSix() {
    for (final id in [1, 2, 3, 4]) {
      notifier.addPerson(id);
    }
    notifier.addGroup();
    for (final id in [5, 6]) {
      notifier.addPerson(id);
    }
  }

  group('불러오기', () {
    test('오늘 활동(서버가 정한 오늘)과 그 활동의 호차, 응답자를 이 순서로 받는다', () async {
      final http = serve();
      await loaded();
      final c = calls(http);
      expect(c.first, 'GET /me/activities/today');
      expect(c.skip(1).toSet(), {
        'GET /activities/1/transport-groups',
        'GET /admin/activities/1/participants',
      });
      expect(notifier.state.activityId, 1);
      expect(notifier.state.activity!.title, '12월 10일 목 1-3시');
      expect(notifier.state.pool.candidates, hasLength(8));
    });

    test('오늘 활동이 여럿이면 내 조의 활동을 고른다', () async {
      todayList = [today(2, label: '목 3-5시'), today(1, mine: true)];
      serve();
      await notifier.load();
      expect(notifier.state.activityId, 1);
      expect(notifier.state.activities, hasLength(2));
    });

    test('내 조 활동이 없으면 첫 활동을 고른다', () async {
      todayList = [today(1, label: '목 3-5시')];
      serve();
      await notifier.load();
      expect(notifier.state.activityId, 1);
    });

    test('오늘 활동이 없으면 noActivity이고 호차는 부르지 않는다', () async {
      todayList = [];
      final http = serve();
      await notifier.load();
      expect(notifier.state.phase, AssignPhase.noActivity);
      expect(calls(http), ['GET /me/activities/today']);
    });

    test('정해 준 활동(initialActivityId)은 오늘 목록에 없어도 연다', () async {
      todayList = [];
      final http = serve();
      await notifier.load(initialActivityId: 1, initialLabel: '목 1-3시');
      expect(notifier.state.phase, AssignPhase.ready);
      expect(notifier.state.activity!.label, '목 1-3시');
      expect(calls(http), contains('GET /admin/activities/1/participants'));
    });

    test('서버에 배정이 있으면 화면의 배정으로 보이고 바뀐 것은 없다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2, 3, 4]),
        taxi(11, 2, [5, 6]),
      ];
      serve();
      await loaded();
      expect(notifier.state.draft.groups, [
        [1, 2, 3, 4],
        [5, 6],
      ]);
      expect(notifier.state.dirty, isFalse);
      expect(notifier.state.blocker, AssignBlocker.unchanged);
    });

    test('서버에 배정이 없으면 호차 하나가 비어 있는 채로 시작한다 (바뀐 것은 없다)', () async {
      serve();
      await loaded();
      expect(notifier.state.draft.groups, [<int>[]]);
      expect(notifier.state.dirty, isFalse);
    });

    test('404(활동 없음)는 gone, 그 밖의 실패는 failed이고 다시 시도하면 불러온다', () async {
      serve(onGetGroups: (o) async => err(404, 'RESOURCE_NOT_FOUND'));
      await notifier.load();
      expect(notifier.state.phase, AssignPhase.gone);

      var fail = true;
      serve(onGetGroups: (o) async => fail ? err(500, 'SERVER_ERROR') : ok([]));
      await notifier.load();
      expect(notifier.state.phase, AssignPhase.failed);
      fail = false;
      await notifier.retry();
      expect(notifier.state.phase, AssignPhase.ready);
    });

    test('응답자 불러오기가 실패해도 failed이다 (후보가 없는 채로 배정하게 두지 않는다)', () async {
      serve();
      participants = [];
      final adapter = FakeHttpAdapter((o) async {
        final path = o.path.split('/api/v1').last;
        if (path == '/me/activities/today') return ok(todayList);
        if (path.endsWith('/participants')) return err(500, 'SERVER_ERROR');
        return ok([]);
      });
      ApiClient.instance.httpClientAdapter = adapter;
      await notifier.load();
      expect(notifier.state.phase, AssignPhase.failed);
    });
  });

  group('후보와 기존 배정의 차이', () {
    test('호차에 있는데 후보가 아닌 사람은 응답이 바뀐 사람, 탈퇴한 회원은 따로 알아본다', () async {
      participants = [
        person(1, '이름1', 'TOGETHER'),
        person(2, '이름2', 'ALONE'), // 혼자 이동으로 바꿈
      ];
      serverGroups = [
        {
          'groupId': 10,
          'groupNumber': 1,
          'members': [
            {'userId': 1, 'name': '이름1', 'travelType': null},
            {'userId': 2, 'name': '이름2', 'travelType': null},
            {
              'userId': 3,
              'name': '이름3',
              'travelType': null,
            }, // 불참으로 바꿈 (응답자 목록에 없음)
            {'userId': 4, 'name': '탈퇴한 회원', 'travelType': null},
          ],
        },
      ];
      serve();
      await loaded();
      final s = notifier.state;
      expect(s.statusOf(1), AssignMemberStatus.candidate);
      expect(s.statusOf(2), AssignMemberStatus.changed);
      expect(s.statusOf(3), AssignMemberStatus.changed);
      expect(s.statusOf(4), AssignMemberStatus.withdrawn);
      expect(s.staleMembers, [2, 3, 4]);
      // 이름은 서버의 호차에서 가져온다 (응답자 목록에 없어도 보인다)
      expect(s.known[3]!.name, '이름3');
    });
  });

  group('배정 편집', () {
    test('사람을 누르면 넣을 호차에 들어가고, 4명이 되면 비어 있는 다음 호차로 옮겨 간다', () async {
      serve();
      await loaded();
      notifier.addGroup();
      notifier.selectGroup(0);
      for (final id in [1, 2, 3]) {
        notifier.addPerson(id);
      }
      expect(notifier.state.activeGroup, 0);
      notifier.addPerson(4);
      expect(notifier.state.draft.groups[0], [1, 2, 3, 4]);
      expect(notifier.state.activeGroup, 1, reason: '가득 찬 호차 다음의 빈 호차');
    });

    test('가득 찬 호차에 넣으려 하면 full이고 배정은 그대로이다', () async {
      serve();
      await loaded();
      for (final id in [1, 2, 3, 4]) {
        notifier.addPerson(id);
      }
      notifier.selectGroup(0);
      expect(notifier.addPerson(5), AssignAddResult.full);
      expect(notifier.state.draft.groups, [
        [1, 2, 3, 4],
      ]);
    });

    test('후보가 아닌 사람(혼자 이동, 이동 방법 미선택)은 넣을 수 없다', () async {
      participants = [
        person(1, 'a', 'TOGETHER'),
        person(2, 'b', 'ALONE'),
        person(3, 'c', null),
      ];
      serve();
      await loaded();
      expect(notifier.addPerson(2), AssignAddResult.notCandidate);
      expect(notifier.addPerson(3), AssignAddResult.notCandidate);
      expect(notifier.addPerson(99), AssignAddResult.notCandidate);
      expect(notifier.addPerson(1), AssignAddResult.added);
    });

    test('한 사람은 한 호차에만: 이미 들어간 사람을 다시 넣을 수 없다', () async {
      serve();
      await loaded();
      notifier.addPerson(1);
      notifier.addGroup();
      expect(notifier.addPerson(1), AssignAddResult.duplicate);
    });

    test('남은 사람은 호차에 넣지 않은 후보이고 빼면 다시 남는다', () async {
      serve();
      await loaded();
      expect(notifier.state.unassigned, hasLength(8));
      notifier.addPerson(1);
      notifier.addPerson(2);
      expect(notifier.state.unassigned, hasLength(6));
      notifier.removePerson(1);
      expect(notifier.state.unassigned, hasLength(7));
      expect(notifier.state.activeGroup, 0, reason: '뺀 사람의 호차가 넣을 호차이다');
    });

    test('빈 호차와 변경 없음, 배정된 사람 없음이 저장하지 못하는 이유이다', () async {
      serve();
      await loaded();
      expect(notifier.state.blocker, AssignBlocker.unchanged);
      notifier.addPerson(1);
      expect(notifier.state.blocker, isNull);
      notifier.addGroup();
      expect(notifier.state.blocker, AssignBlocker.emptyGroup);
      notifier.removeGroup(1);
      expect(notifier.state.blocker, isNull);
    });

    test('서버에 배정이 있는데 모두 비우면 저장할 수 없다 (전체 초기화를 쓰게 한다)', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve();
      await loaded();
      notifier.removePerson(1);
      notifier.removePerson(2);
      expect(notifier.state.dirty, isTrue);
      expect(notifier.state.blocker, AssignBlocker.nothingAssigned);
      notifier.removeGroup(0);
      expect(notifier.state.draft.groups, [<int>[]]);
      expect(notifier.state.blocker, AssignBlocker.nothingAssigned);
    });

    test('남은 사람 채우기는 앞 호차의 빈 자리부터 채우고 모자라면 새 호차를 만든다', () async {
      serve();
      await loaded();
      notifier.addPerson(1);
      notifier.fillRemaining();
      expect(notifier.state.draft.groups.map((g) => g.length), [4, 4]);
      expect(notifier.state.draft.groups[0].first, 1);
      expect(notifier.state.unassigned, isEmpty);
    });
  });

  group('저장 POST', () {
    test('저장 본문은 호차 순서대로 {groups:[{memberIds:[...]}]}이고 빈 호차는 없다', () async {
      final http = serve();
      await loaded();
      fillSix();
      http.requests.clear();
      expect(await notifier.save(), AssignSaveResult.saved);
      final post = http.requests.single;
      expect(post.method, 'POST');
      expect(post.path, endsWith('/admin/activities/1/transport-groups'));
      expect(post.data, {
        'groups': [
          {
            'memberIds': [1, 2, 3, 4],
          },
          {
            'memberIds': [5, 6],
          },
        ],
      });
    });

    test('저장하면 서버가 돌려준 배정이 화면과 기준이 된다 (바뀐 것 없음, 저장 중 해제)', () async {
      serve();
      await loaded();
      fillSix();
      expect(notifier.state.dirty, isTrue);
      await notifier.save();
      expect(notifier.state.saving, isFalse);
      expect(notifier.state.dirty, isFalse);
      expect(notifier.state.server.groups, [
        [1, 2, 3, 4],
        [5, 6],
      ]);
    });

    test('저장하지 못하는 상태에서는 아무것도 보내지 않는다', () async {
      final http = serve();
      await loaded();
      http.requests.clear();
      expect(
        await notifier.save(),
        AssignSaveResult.ignored,
        reason: '바뀐 것 없음',
      );
      notifier.addGroup();
      notifier.addPerson(1);
      expect(await notifier.save(), AssignSaveResult.ignored, reason: '빈 호차');
      expect(http.requests, isEmpty);
    });

    test('저장 중에는 연타해도 한 번만 보낸다', () async {
      final gate = Completer<void>();
      final http = serve(
        onPost: (o) async {
          await gate.future;
          return ok([
            taxi(1, 1, [1]),
          ]);
        },
      );
      await loaded();
      notifier.addPerson(1);
      final first = notifier.save();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifier.state.saving, isTrue);
      expect(await notifier.save(), AssignSaveResult.ignored);
      notifier.addPerson(2);
      expect(notifier.state.draft.groups, [
        [1],
      ], reason: '저장 중에는 편집이 잠긴다');
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'POST'), hasLength(1));
    });

    test('409(정산이 있음)면 conflict이고 서버 문구를 담고 내 배정은 그대로 남는다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve(
        onPost: (o) async => err(
          409,
          'SETTLEMENT_EXISTS',
          '정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.',
        ),
      );
      await loaded();
      notifier.addPerson(3);
      final before = notifier.state.draft.groups.map((g) => [...g]).toList();
      expect(await notifier.save(), AssignSaveResult.conflict);
      expect(notifier.state.conflict, isTrue);
      expect(notifier.state.conflictMessage, contains('정산이 등록된 호차가 있어서'));
      expect(notifier.state.draft.groups, before);
      expect(notifier.state.saving, isFalse);
      expect(notifier.state.dirty, isTrue);
    });

    test('에러 코드 문자열이 아니라 HTTP 409로 판단한다', () async {
      serve(onPost: (o) async => err(409, 'SOMETHING_ELSE', '다른 문구예요'));
      await loaded();
      notifier.addPerson(1);
      expect(await notifier.save(), AssignSaveResult.conflict);
    });

    test('409 뒤에 배정을 바꾸면 안내가 사라진다', () async {
      serve(onPost: (o) async => err(409, 'SETTLEMENT_EXISTS'));
      await loaded();
      notifier.addPerson(1);
      await notifier.save();
      notifier.addPerson(2);
      expect(notifier.state.conflict, isFalse);
    });

    test('400이나 404는 rejected이고 서버 문구가 남고 내 배정은 그대로이며 후보를 다시 받는다', () async {
      var posts = 0;
      final http = serve(
        onPost: (o) async {
          posts++;
          return err(404, 'RESOURCE_NOT_FOUND', '존재하지 않는 부원입니다.');
        },
      );
      await loaded();
      notifier.addPerson(1);
      http.requests.clear();
      expect(await notifier.save(), AssignSaveResult.rejected);
      expect(notifier.state.lastMessage, '존재하지 않는 부원입니다.');
      expect(notifier.state.draft.groups, [
        [1],
      ]);
      expect(posts, 1);
      expect(
        calls(http).where((c) => c.startsWith('GET')),
        isNotEmpty,
        reason: '후보를 다시 받는다',
      );
    });
  });

  group('저장이 네트워크로 실패했을 때: 서버의 실제 상태를 다시 받는다', () {
    DioException timeout(RequestOptions o) =>
        DioException(requestOptions: o, type: DioExceptionType.receiveTimeout);

    test('서버에는 저장돼 있었으면(응답만 놓침) 저장된 것으로 맞춘다', () async {
      serve(
        onPost: (o) async {
          final body = o.data as Map;
          serverGroups = [
            taxi(100, 1, [
              for (final m in (body['groups'] as List)[0]['memberIds'] as List)
                m as int,
            ]),
          ];
          throw timeout(o);
        },
      );
      await loaded();
      notifier.addPerson(1);
      notifier.addPerson(2);
      expect(await notifier.save(), AssignSaveResult.savedDespiteError);
      expect(notifier.state.dirty, isFalse);
      expect(notifier.state.server.groups, [
        [1, 2],
      ]);
      expect(notifier.state.saving, isFalse);
    });

    test('서버에는 저장되지 않았으면 notSaved이고 내 배정은 남고 서버의 배정이 기준이 된다', () async {
      serverGroups = [
        taxi(10, 1, [7]),
      ];
      final http = serve(onPost: (o) async => throw timeout(o));
      await loaded();
      notifier.removePerson(7);
      notifier.addPerson(1);
      http.requests.clear();
      expect(await notifier.save(), AssignSaveResult.notSaved);
      expect(calls(http), contains('GET /activities/1/transport-groups'));
      expect(notifier.state.server.groups, [
        [7],
      ], reason: '서버의 실제 배정');
      expect(notifier.state.draft.groups, [
        [1],
      ], reason: '내 배정은 지우지 않는다');
      expect(notifier.state.dirty, isTrue);
      expect(notifier.state.saving, isFalse);
    });

    test('서버 상태도 확인하지 못하면 unverified이고 내 배정은 남는다', () async {
      var failGets = false;
      serve(
        onPost: (o) async {
          failGets = true;
          throw timeout(o);
        },
        onGetGroups: (o) async =>
            failGets ? err(500, 'SERVER_ERROR') : ok(serverGroups),
      );
      await loaded();
      notifier.addPerson(1);
      expect(await notifier.save(), AssignSaveResult.unverified);
      expect(notifier.state.draft.groups, [
        [1],
      ]);
      expect(notifier.state.saving, isFalse);
    });

    test('서버 오류(500)도 같은 방식으로 서버를 다시 받는다 (재시도는 전체 교체라 안전하다)', () async {
      final http = serve(onPost: (o) async => err(500, 'SERVER_ERROR'));
      await loaded();
      notifier.addPerson(1);
      http.requests.clear();
      expect(await notifier.save(), AssignSaveResult.notSaved);
      expect(calls(http).where((c) => c.startsWith('GET')), isNotEmpty);
    });
  });

  group('전체 초기화 DELETE', () {
    test('경로가 맞고 성공하면 서버와 화면이 비어 있다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      final http = serve();
      await loaded();
      http.requests.clear();
      expect(await notifier.resetAll(), AssignResetResult.done);
      expect(calls(http), ['DELETE /admin/activities/1/transport-groups']);
      expect(notifier.state.server.groupCount, 0);
      expect(notifier.state.draft.groups, [<int>[]]);
      expect(notifier.state.dirty, isFalse);
    });

    test('409면 conflict이고 배정은 그대로 남는다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve(onDelete: (o) async => err(409, 'SETTLEMENT_EXISTS'));
      await loaded();
      notifier.addPerson(3);
      expect(await notifier.resetAll(), AssignResetResult.conflict);
      expect(notifier.state.conflict, isTrue);
      expect(notifier.state.draft.groups, [
        [1, 2, 3],
      ]);
    });

    test('네트워크로 실패해도 서버가 비었으면 done, 남아 있으면 failed', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve(
        onDelete: (o) async {
          serverGroups = [];
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      await loaded();
      expect(await notifier.resetAll(), AssignResetResult.done);

      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve(
        onDelete: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      await notifier.load();
      expect(await notifier.resetAll(), AssignResetResult.failed);
      expect(notifier.state.server.groups, [
        [1, 2],
      ]);
    });
  });

  group('다시 받기 (앱 복귀, 당겨서 새로고침)', () {
    test('바뀐 것이 없으면 서버 값으로 맞춘다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve();
      await loaded();
      serverGroups = [
        taxi(10, 1, [1, 2, 3]),
      ];
      await notifier.refresh();
      expect(notifier.state.draft.groups, [
        [1, 2, 3],
      ]);
      expect(notifier.state.serverChanged, isFalse);
    });

    test('바뀐 것이 있으면 내 배정을 지우지 않고, 서버가 바뀌었다면 알린다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve();
      await loaded();
      notifier.addPerson(5);
      serverGroups = [
        taxi(10, 1, [1, 2, 3]),
      ];
      await notifier.refresh();
      expect(notifier.state.draft.groups, [
        [1, 2, 5],
      ], reason: '내 배정은 그대로');
      expect(notifier.state.server.groups, [
        [1, 2, 3],
      ]);
      expect(notifier.state.serverChanged, isTrue);
      notifier.adoptServer();
      expect(notifier.state.draft.groups, [
        [1, 2, 3],
      ]);
      expect(notifier.state.serverChanged, isFalse);
    });

    test('서버가 그대로면 바뀐 것이 있어도 알리지 않는다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve();
      await loaded();
      notifier.addPerson(5);
      await notifier.refresh();
      expect(notifier.state.serverChanged, isFalse);
    });

    test('다시 받기가 실패하면 보이던 내용을 그대로 둔다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      var fail = false;
      serve(
        onGetGroups: (o) async =>
            fail ? err(500, 'SERVER_ERROR') : ok(serverGroups),
      );
      await loaded();
      fail = true;
      await notifier.refresh();
      expect(notifier.state.phase, AssignPhase.ready);
      expect(notifier.state.draft.groups, [
        [1, 2],
      ]);
    });

    test('다시 받는 동안 후보가 바뀌어도(불참) 호차에 있는 사람은 응답이 바뀐 사람으로 보인다', () async {
      serverGroups = [
        taxi(10, 1, [1, 2]),
      ];
      serve();
      await loaded();
      participants = [person(1, '이름1', 'TOGETHER')];
      await notifier.refresh();
      expect(notifier.state.statusOf(2), AssignMemberStatus.changed);
      expect(notifier.state.known[2]!.name, '이름2');
    });
  });
}
