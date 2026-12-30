import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 부원 목록(활동 중만, 필터와 검색)과 부원 상세의 서버 호출 경로와 값, 오류 코드별 결과 (진짜 notifier + 가짜 서버)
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

  String path(RequestOptions o) => o.path.split('/api/v1').last;
  List<String> calls(FakeHttpAdapter h) => [
    for (final r in h.requests) '${r.method} ${path(r)}',
  ];

  Map<String, Object?> person(
    int id,
    String name,
    String studentNo, {
    String status = 'ACTIVE',
    String role = 'MEMBER',
    int? groupId,
  }) => {
    'id': id,
    'name': name,
    'studentNo': studentNo,
    'status': status,
    'role': role,
    'groupId': groupId,
  };

  Map<String, Object?> detail({
    int id = 4,
    String role = 'MEMBER',
    String? department = '디지털보안학과',
    String? phone = '010-1234-5678',
  }) => {
    'id': id,
    'name': '김서연',
    'studentNo': '2026102002',
    'department': department,
    'phone': phone,
    'role': role,
    'status': 'ACTIVE',
    'groupId': 2,
    'groupLabel': '화요일 저녁 조',
    'notes': [
      {'id': 7, 'content': '메모', 'createdAt': '2026-12-01T09:05'},
    ],
  };

  group('목록', () {
    test('GET /admin/members와 GET /groups를 받고, 활동 중인 사람만 목록에 낸다', () async {
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        if (p == '/admin/members') {
          return ok([
            person(1, '가', '1', groupId: 1),
            person(2, '나', '2', status: 'PENDING'),
            person(3, '다', '3', status: 'REJECTED'),
            person(4, '라', '4', role: 'ADMIN'),
            person(5, '마', '5', status: 'SUSPENDED'),
          ]);
        }
        if (p == '/groups') {
          return ok([
            {'id': 1, 'label': '월요일 오후 조'},
          ]);
        }
        return err(404);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = MembersNotifier();
      await n.load();
      expect(calls(http).toSet(), {'GET /admin/members', 'GET /groups'});
      expect(n.state.phase, MembersPhase.ready);
      expect(n.state.activeMembers.map((m) => m.id), [1, 4]);
      expect(n.state.activeMembers.last.isAdmin, isTrue);
      expect(n.state.unknownStatusCount, 1, reason: '모르는 상태는 세어서 알린다');
      expect(n.state.groupLabels, {1: '월요일 오후 조'});
    });

    test('둘 중 하나라도 못 받으면 실패이고, 새로고침이 실패하면 보이던 목록을 그대로 둔다', () async {
      var fail = true;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (fail) return err(500);
        return path(o) == '/groups' ? ok([]) : ok([person(1, '가', '1')]);
      });
      final n = MembersNotifier();
      await n.load();
      expect(n.state.phase, MembersPhase.failed);
      fail = false;
      await n.load();
      expect(n.state.phase, MembersPhase.ready);
      fail = true;
      expect(await n.refresh(), isFalse);
      expect(n.state.phase, MembersPhase.ready, reason: '보이던 목록 유지');
      expect(n.state.activeMembers.length, 1);
    });
  });

  group('필터와 검색', () {
    const all = [
      MemberSummary(
        id: 1,
        name: '김서연',
        studentNo: '2026001',
        status: 'ACTIVE',
        isAdmin: true,
        groupId: 1,
      ),
      MemberSummary(
        id: 2,
        name: '박지후',
        studentNo: '2026002',
        status: 'ACTIVE',
        isAdmin: false,
        groupId: 2,
      ),
      MemberSummary(
        id: 3,
        name: '김민수',
        studentNo: '2025003',
        status: 'ACTIVE',
        isAdmin: false,
      ),
      MemberSummary(
        id: 4,
        name: '가입전',
        studentNo: '2026004',
        status: 'PENDING',
        isAdmin: false,
      ),
      MemberSummary(
        id: 5,
        name: '불합격',
        studentNo: '2026005',
        status: 'REJECTED',
        isAdmin: false,
        groupId: 1,
      ),
    ];
    List<int> ids(String q, MemberFilter f) =>
        filterMembers(all, query: q, filter: f).map((m) => m.id).toList();

    test('가입 전과 불합격은 어떤 조건에서도 나오지 않는다', () {
      expect(ids('', const MemberFilter.all()), [
        3,
        1,
        2,
      ], reason: '이름순: 김민수, 김서연, 박지후');
      expect(ids('', const MemberFilter.group(1)), [1]);
      expect(ids('불합격', const MemberFilter.all()), isEmpty);
    });

    test('이름 또는 학번 부분 일치, 필터와 함께 적용된다', () {
      expect(ids('김', const MemberFilter.all()), [3, 1]);
      expect(ids('2026', const MemberFilter.all()), [1, 2]);
      expect(ids('김', const MemberFilter.admin()), [1]);
      expect(ids('김', const MemberFilter.unassigned()), [3]);
      expect(ids('김', const MemberFilter.group(2)), isEmpty);
      expect(ids('  김  ', const MemberFilter.all()), [
        3,
        1,
      ], reason: '앞뒤 공백 무시');
    });

    test('필터 칩 하나의 의미: 임원, 미배정, 조', () {
      expect(ids('', const MemberFilter.admin()), [1]);
      expect(ids('', const MemberFilter.unassigned()), [3]);
      expect(ids('', const MemberFilter.group(2)), [2]);
    });
  });

  group('정렬', () {
    MemberSummary m(int id, String name, String no) => MemberSummary(
      id: id,
      name: name,
      studentNo: no,
      status: 'ACTIVE',
      isAdmin: false,
    );

    test('이름 가나다순, 영문은 대소문자 구분 없이, 이름이 같으면 학번순이다 (서버 순서에 기대지 않는다)', () {
      final shuffled = [
        m(1, '이서연', '2026002'),
        m(2, '가나다', '2026009'),
        m(3, 'Bob', '2026003'),
        m(4, 'alice', '2026002'),
        m(5, 'Alice', '2026001'),
        m(6, '이서연', '2026001'),
        m(7, '나', '2026005'),
      ];
      final ids = filterMembers(shuffled).map((x) => x.id).toList();
      expect(ids, [5, 4, 3, 2, 7, 6, 1]);
    });

    test('검색과 필터 결과도 같은 순서이다', () {
      final list = [
        m(1, '이서연', '2026002'),
        m(2, '이서연', '2026001'),
        m(3, '박', '1'),
      ];
      expect(filterMembers(list, query: '이서').map((x) => x.id), [
        2,
        1,
      ], reason: '동명이인은 학번 오름차순');
    });

    test('목록 상태의 activeMembers도 정렬되어 있다', () {
      final state = MembersState(
        phase: MembersPhase.ready,
        members: [m(1, '하', '1'), m(2, '가', '2')],
      );
      expect(state.activeMembers.map((x) => x.id), [2, 1]);
    });

    test('조는 요일(월→일), 같은 요일은 시간 순서이고 모르는 조는 뒤로 간다 (받은 순서 유지)', () {
      const groups = [
        MemberGroup(
          id: 1,
          label: '화1',
          dayOfWeek: 'TUE',
          timeSlot: 'SLOT_13_15',
        ),
        MemberGroup(
          id: 2,
          label: '월2',
          dayOfWeek: 'MON',
          timeSlot: 'SLOT_15_17',
        ),
        MemberGroup(
          id: 3,
          label: '월1',
          dayOfWeek: 'MON',
          timeSlot: 'SLOT_13_15',
        ),
        MemberGroup(
          id: 4,
          label: '금1',
          dayOfWeek: 'FRI',
          timeSlot: 'SLOT_13_15',
        ),
        MemberGroup(id: 5, label: '모름a'),
        MemberGroup(id: 6, label: '모름b'),
        MemberGroup(
          id: 7,
          label: '목2',
          dayOfWeek: 'THU',
          timeSlot: 'SLOT_15_17',
        ),
        MemberGroup(id: 8, label: '월시간모름', dayOfWeek: 'MON'),
      ];
      expect(sortGroups(groups).map((g) => g.id), [3, 2, 8, 1, 7, 4, 5, 6]);
    });

    test('서버에서 받은 조는 정렬해서 상태에 담는다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (path(o) == '/groups') {
          return ok([
            {
              'id': 1,
              'label': '화',
              'dayOfWeek': 'TUE',
              'timeSlot': 'SLOT_13_15',
            },
            {
              'id': 2,
              'label': '월',
              'dayOfWeek': 'MON',
              'timeSlot': 'SLOT_13_15',
            },
          ]);
        }
        return ok([person(1, '가', '1')]);
      });
      final n = MembersNotifier();
      await n.load();
      expect(n.state.groups.map((g) => g.id), [2, 1]);
    });
  });

  group('상세의 서버 호출', () {
    FakeHttpAdapter serve({
      Future<ResponseBody> Function(RequestOptions)? onWrite,
      Map<String, Object?> Function()? onDetail,
    }) {
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        if (o.method == 'GET' && p == '/admin/members/4') {
          return ok((onDetail ?? detail)());
        }
        if (onWrite != null) return onWrite(o);
        return ok(null);
      });
      ApiClient.instance.httpClientAdapter = http;
      return http;
    }

    MemberDetailNotifier make({
      int? selfId,
      Future<bool> Function()? reloadList,
      bool Function(int)? listHas,
    }) => MemberDetailNotifier(
      4,
      selfId: selfId,
      reloadList: reloadList,
      listHas: listHas,
    );

    test('불러오기: GET /admin/members/4, 404는 gone, 그 밖의 오류는 failed', () async {
      var http = serve();
      var n = make();
      await n.load();
      expect(calls(http), ['GET /admin/members/4']);
      expect(n.state.phase, MemberDetailPhase.ready);
      expect(n.state.detail!.notes.single.createdLabel, '2026-12-01 09:05');
      http = serve(onDetail: () => throw StateError('x'));
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => err(404, 'RESOURCE_NOT_FOUND'),
      );
      n = make();
      await n.load();
      expect(n.state.phase, MemberDetailPhase.gone);
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => err(500),
      );
      n = make();
      await n.load();
      expect(n.state.phase, MemberDetailPhase.failed);
    });

    test('정보 수정: 바꾼 칸만 보낸다. null은 보내지 않고, 빈 글자는 지우라고 보낸다', () async {
      final http = serve();
      final n = make();
      await n.load();
      http.requests.clear();
      expect(await n.saveInfo(department: '체육교육과'), MemberActionResult.done);
      var patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(path(patch), '/admin/members/4/info');
      expect(patch.data, {
        'department': '체육교육과',
      }, reason: 'phone은 null이라 보내지 않는다');
      http.requests.clear();
      await n.saveInfo(phone: '');
      patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(patch.data, {'phone': ''}, reason: '빈 글자는 그대로 보낸다 (서버가 지운다)');
      http.requests.clear();
      expect(await n.saveInfo(), MemberActionResult.ignored);
      expect(http.requests, isEmpty, reason: '둘 다 null이면 아무것도 보내지 않는다');
      expect(calls(http), isEmpty);
    });

    test('정보 수정 저장 뒤 상세를 다시 받고, 목록도 다시 받게 한다', () async {
      final http = serve();
      var listReloads = 0;
      final n = make(reloadList: () async => ++listReloads > 0);
      await n.load();
      http.requests.clear();
      await n.saveInfo(phone: '010-0000-0000');
      expect(calls(http), [
        'PATCH /admin/members/4/info',
        'GET /admin/members/4',
      ]);
      expect(listReloads, 1);
    });

    test('조 바꾸기: PATCH /admin/members/4/group {groupId}', () async {
      final http = serve();
      final n = make();
      await n.load();
      http.requests.clear();
      expect(await n.changeGroup(3), MemberActionResult.done);
      final patch = http.requests.first;
      expect(patch.method, 'PATCH');
      expect(path(patch), '/admin/members/4/group');
      expect(patch.data, {'groupId': 3});
    });

    test(
      '권한 바꾸기: PATCH /admin/members/4/role?role=ADMIN 또는 MEMBER, 이미 그 권한이면 보내지 않는다',
      () async {
        final http = serve();
        final n = make();
        await n.load();
        http.requests.clear();
        expect(await n.setAdmin(true), MemberActionResult.done);
        var patch = http.requests.firstWhere((r) => r.method == 'PATCH');
        expect(path(patch), '/admin/members/4/role');
        expect(patch.queryParameters, {'role': 'ADMIN'});
        expect(
          await n.setAdmin(false),
          MemberActionResult.ignored,
          reason: '다시 받은 상세가 일반 부원이라 이미 그 권한',
        );
      },
    );

    test('권한 바꾸기: 임원을 부원으로 보낼 때 MEMBER', () async {
      final http = serve(onDetail: () => detail(role: 'ADMIN'));
      final n = make();
      await n.load();
      http.requests.clear();
      await n.setAdmin(false);
      final patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(patch.queryParameters, {'role': 'MEMBER'});
    });

    test('권한 바꾸기: 400 LAST_ADMIN은 lastAdmin, 404는 gone, 그 밖은 failed', () async {
      for (final (status, code, expected) in [
        (400, 'LAST_ADMIN', MemberActionResult.lastAdmin),
        (404, 'RESOURCE_NOT_FOUND', MemberActionResult.gone),
        (500, 'X', MemberActionResult.failed),
      ]) {
        serve(
          onDetail: () => detail(role: 'ADMIN'),
          onWrite: (o) async => err(status, code),
        );
        final n = make();
        await n.load();
        expect(await n.setAdmin(false), expected, reason: '$status $code');
      }
    });

    test('내 계정은 권한 바꾸기와 삭제를 서버로 보내지 않는다', () async {
      final http = serve();
      final n = make(selfId: 4);
      await n.load();
      http.requests.clear();
      expect(await n.setAdmin(true), MemberActionResult.self);
      expect(await n.deleteMember(), MemberDeleteResult.self);
      expect(http.requests, isEmpty);
    });

    test(
      '메모 추가: POST /admin/members/4/notes 본문 {content}, 빈 글은 보내지 않는다. 삭제: DELETE /admin/members/notes/7',
      () async {
        final http = serve();
        final n = make();
        await n.load();
        http.requests.clear();
        expect(await n.addNote('   '), MemberActionResult.ignored);
        expect(http.requests, isEmpty);
        expect(await n.addNote(' 안녕 '), MemberActionResult.done);
        final post = http.requests.firstWhere((r) => r.method == 'POST');
        expect(path(post), '/admin/members/4/notes');
        expect(post.data, {'content': '안녕'});
        expect(post.uri.query, isEmpty);
        http.requests.clear();
        expect(await n.deleteNote(7), MemberActionResult.done);
        final del = http.requests.firstWhere((r) => r.method == 'DELETE');
        expect(path(del), '/admin/members/notes/7');
      },
    );

    test('메모 추가가 실패하면 failed를 돌려준다', () async {
      serve(onWrite: (o) async => err(500));
      final n = make();
      await n.load();
      expect(await n.addNote('글'), MemberActionResult.failed);
      expect(n.state.addingNote, isFalse);
    });

    test('삭제: DELETE /admin/members/4 → 목록을 다시 받아 사라진 것을 확인하면 done', () async {
      final http = serve();
      var listed = true;
      final n = make(reloadList: () async => true, listHas: (id) => !listed);
      await n.load();
      http.requests.clear();
      expect(await n.deleteMember(), MemberDeleteResult.done);
      final del = http.requests.firstWhere((r) => r.method == 'DELETE');
      expect(path(del), '/admin/members/4');
    });

    test('삭제 성공 응답인데 다시 받은 목록에 그대로 있으면 notRemoved', () async {
      serve();
      final n = make(reloadList: () async => true, listHas: (id) => true);
      await n.load();
      expect(await n.deleteMember(), MemberDeleteResult.notRemoved);
    });

    test('삭제 오류: 400 LAST_ADMIN, 400 INVALID_REQUEST(본인), 404, 그 밖', () async {
      for (final (status, code, expected) in [
        (400, 'LAST_ADMIN', MemberDeleteResult.lastAdmin),
        (400, 'INVALID_REQUEST', MemberDeleteResult.self),
        (404, 'RESOURCE_NOT_FOUND', MemberDeleteResult.notFound),
        (500, 'X', MemberDeleteResult.failed),
        (400, 'OTHER', MemberDeleteResult.failed),
      ]) {
        serve(onWrite: (o) async => err(status, code));
        final n = make(reloadList: () async => true, listHas: (id) => false);
        await n.load();
        expect(await n.deleteMember(), expected, reason: '$status $code');
      }
    });

    test('처리 중에는 다른 처리를 시작하지 않는다 (이중 실행 방지)', () async {
      serve();
      final n = make();
      await n.load();
      final first = n.changeGroup(1);
      expect(await n.changeGroup(2), MemberActionResult.ignored);
      await first;
    });
  });
}
