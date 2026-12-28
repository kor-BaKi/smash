import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/groups/group_models.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 조 관리: 서버 호출의 경로와 값, 쓰기 뒤 다시 받기, 오류 종류, 부원 목록 기준의 계산
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok([Object? data]) => ResponseBody.fromString(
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

  DioException response(int status, String code) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'error': {'code': code, 'message': '서버 문구'},
      },
    ),
  );

  group('오류 종류', () {
    test('서버 오류 코드로 가른다 (서버 문구는 쓰지 않는다)', () {
      expect(
        groupErrorKindOf(response(409, 'MEMBER_NOT_ACTIVE')),
        GroupErrorKind.notActive,
      );
      expect(
        groupErrorKindOf(response(409, 'ASSIGNMENT_CONFLICT')),
        GroupErrorKind.conflict,
      );
      expect(
        groupErrorKindOf(response(404, 'RESOURCE_NOT_FOUND')),
        GroupErrorKind.notFound,
      );
      expect(
        groupErrorKindOf(response(400, 'INVALID_REQUEST')),
        GroupErrorKind.invalid,
      );
      expect(groupErrorKindOf(response(500, 'X')), GroupErrorKind.failed);
      expect(groupErrorKindOf(response(400, 'OTHER')), GroupErrorKind.failed);
    });

    test('응답 없이 끊기면 결과를 알 수 없다 (unknownOutcome)', () {
      expect(
        groupErrorKindOf(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
        GroupErrorKind.unknownOutcome,
      );
      expect(
        groupErrorKindOf(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.receiveTimeout,
          ),
        ),
        GroupErrorKind.unknownOutcome,
      );
      expect(groupErrorKindOf(StateError('x')), GroupErrorKind.failed);
    });

    test('문구는 코드별 해요체이다', () {
      expect(
        GroupMessages.forWrite(GroupErrorKind.notActive),
        '활동 중인 부원만 지정할 수 있어요.',
      );
      expect(
        GroupMessages.forWrite(GroupErrorKind.invalid),
        '임원이 아니거나 같은 사람이에요. 다른 임원을 골라 주세요.',
      );
      expect(
        GroupMessages.forWrite(GroupErrorKind.notFound),
        '부원이나 조를 찾을 수 없어요. 새로고침해 주세요.',
      );
      expect(
        GroupMessages.forWrite(GroupErrorKind.failed),
        '저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        GroupMessages.forWrite(GroupErrorKind.unknownOutcome),
        GroupMessages.saveFailed,
      );
    });
  });

  group('서버 호출', () {
    late FakeHttpAdapter http;
    late int refreshes;
    late GroupActions actions;

    void serve({int status = 200, String code = 'X', bool network = false}) {
      http = FakeHttpAdapter((o) async {
        if (network) {
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        }
        return status == 200 ? ok() : err(status, code);
      });
      ApiClient.instance.httpClientAdapter = http;
      refreshes = 0;
      actions = GroupActions(() async {
        refreshes++;
        return true;
      });
    }

    String call(int i) =>
        '${http.requests[i].method} ${path(http.requests[i])}';

    test('조 만들기: POST /admin/groups {groups:[{dayOfWeek,timeSlot}]}', () async {
      serve();
      final r = await actions.createGroups(const [
        GroupSlot('MON', 'SLOT_13_15'),
        GroupSlot('FRI', 'SLOT_15_17'),
      ]);
      expect(r.ok, isTrue);
      expect(call(0), 'POST /admin/groups');
      expect(http.requests[0].data, {
        'groups': [
          {'dayOfWeek': 'MON', 'timeSlot': 'SLOT_13_15'},
          {'dayOfWeek': 'FRI', 'timeSlot': 'SLOT_15_17'},
        ],
      });
    });

    test('조장 지정과 해제: PATCH/DELETE /admin/groups/{id}/leader', () async {
      serve();
      await actions.setLeader(3, 9);
      expect(call(0), 'PATCH /admin/groups/3/leader');
      expect(http.requests[0].data, {'leaderUserId': 9});
      await actions.clearLeader(3);
      expect(call(1), 'DELETE /admin/groups/3/leader');
    });

    test('부조장 지정과 해제: PATCH/DELETE /admin/groups/{id}/vice-leader', () async {
      serve();
      await actions.setViceLeader(3, 9);
      expect(call(0), 'PATCH /admin/groups/3/vice-leader');
      expect(http.requests[0].data, {'viceLeaderUserId': 9});
      await actions.clearViceLeader(3);
      expect(call(1), 'DELETE /admin/groups/3/vice-leader');
    });

    group('이 조로 옮기고 지정', () {
      late List<int> moved;

      /// [assignOk], [moveOk]: 서버가 각 요청을 받아들이는가. 다시 받은 값에는 받아들인 것만 들어 있다
      GroupActions server({
        bool assignOk = true,
        bool moveOk = true,
        bool refreshOk = true,
        bool vice = false,
      }) {
        var leader = false;
        var inGroup = false;
        moved = [];
        http = FakeHttpAdapter((o) async {
          final move = path(o).endsWith('/members/9/group');
          if (move ? !moveOk : !assignOk) return err(409, 'MEMBER_NOT_ACTIVE');
          move ? inGroup = true : leader = true;
          return ok();
        });
        ApiClient.instance.httpClientAdapter = http;
        return GroupActions(
          () async => refreshOk,
          read: () => MembersState(
            phase: MembersPhase.ready,
            members: [
              MemberSummary(
                id: 9,
                name: '임원',
                studentNo: '1',
                status: 'ACTIVE',
                isAdmin: true,
                groupId: inGroup ? 3 : 5,
              ),
            ],
            groups: [
              MemberGroup(
                id: 3,
                label: '월 1-3시',
                leaderUserId: leader && !vice ? 9 : null,
                viceLeaderUserId: leader && vice ? 9 : null,
              ),
            ],
          ),
          onMoved: moved.add,
        );
      }

      for (final vice in [false, true]) {
        test('${vice ? '부조장' : '조장'}: 지정한 다음 옮긴다', () async {
          final r = await server(vice: vice).setLeaderAndMove(3, 9, vice: vice);
          expect(r.ok, isTrue);
          expect(call(0), 'PATCH /admin/groups/3/${vice ? 'vice-' : ''}leader');
          expect(call(1), 'PATCH /admin/members/9/group');
          expect(http.requests[1].data, {'groupId': 3});
          expect(moved, [9]);
        });
      }

      test('지정이 거절되면 옮기지 않는다', () async {
        final r = await server(
          assignOk: false,
        ).setLeaderAndMove(3, 9, vice: false);
        expect(r.ok, isFalse);
        expect(r.partly, isNull);
        expect(http.requests, hasLength(1));
        expect(moved, isEmpty);
      });

      for (final refreshOk in [true, false]) {
        test(
          '지정만 되고 옮기지 못하면 성공이 아니다 (다시 받기 ${refreshOk ? '성공' : '실패'})',
          () async {
            final r = await server(
              moveOk: false,
              refreshOk: refreshOk,
            ).setLeaderAndMove(3, 9, vice: false);
            expect(r.ok, isFalse);
            expect(r.partly, LeaderMoveDone.assigned);
            expect(moved, isEmpty);
          },
        );
      }

      test('문구: 무엇이 됐고 무엇이 안 됐는지', () {
        String text(GroupErrorKind k, {bool a = false, bool m = false}) =>
            GroupMessages.forLeaderMove(k, role: '조장', assigned: a, moved: m);
        expect(text(GroupErrorKind.failed), contains('조도 옮기지 않았어요'));
        expect(text(GroupErrorKind.unknownOutcome), GroupMessages.moveUnknown);
        expect(text(GroupErrorKind.failed, a: true), contains('지정했지만'));
        expect(text(GroupErrorKind.failed, m: true), contains('옮겼지만'));
      });
    });

    test('조에서 빼기: DELETE /admin/members/{id}/group', () async {
      serve();
      await actions.releaseMember(7);
      expect(call(0), 'DELETE /admin/members/7/group');
    });

    test('쓰기가 끝나면 성공이든 실패든 서버 값을 다시 받는다', () async {
      serve();
      await actions.setLeader(1, 2);
      expect(refreshes, 1);
      serve(status: 400, code: 'INVALID_REQUEST');
      final r = await actions.setLeader(1, 2);
      expect(r.error, GroupErrorKind.invalid);
      expect(refreshes, 1);
    });

    test('요청이 나갔는지 알 수 없는 네트워크 오류 뒤에도 다시 받는다', () async {
      serve(network: true);
      final r = await actions.releaseMember(7);
      expect(r.error, GroupErrorKind.unknownOutcome);
      expect(refreshes, 1);
    });

    for (final (status, code, kind) in [
      (409, 'MEMBER_NOT_ACTIVE', GroupErrorKind.notActive),
      (400, 'INVALID_REQUEST', GroupErrorKind.invalid),
      (404, 'RESOURCE_NOT_FOUND', GroupErrorKind.notFound),
      (500, 'X', GroupErrorKind.failed),
    ]) {
      test('조장 지정 오류 $status $code → $kind', () async {
        serve(status: status, code: code);
        expect((await actions.setLeader(1, 2)).error, kind);
      });
    }
  });

  group('부원 목록 기준 계산', () {
    MemberSummary m(
      int id,
      String name, {
      int? group,
      bool admin = false,
      String status = 'ACTIVE',
    }) => MemberSummary(
      id: id,
      name: name,
      studentNo: '2026$id',
      status: status,
      isAdmin: admin,
      groupId: group,
    );

    test('조별 조원, 요약 숫자, 조장/부조장 이름, 임원 목록을 활동 중인 부원에서 센다 (가입 전 계정은 세지 않는다)', () {
      final state = MembersState(
        phase: MembersPhase.ready,
        members: [
          m(1, '나', group: 10, admin: true),
          m(2, '가', group: 10),
          m(3, '다', group: 20),
          m(4, '라'),
          m(5, '가입전', group: 10, status: 'PENDING'),
          m(6, '불합격', group: 20, status: 'REJECTED'),
        ],
        groups: const [
          MemberGroup(
            id: 10,
            label: '월 1-3시',
            leaderUserId: 1,
            viceLeaderUserId: 2,
          ),
          MemberGroup(id: 20, label: '화 1-3시'),
        ],
      );

      final v = buildGroupsView(state);

      expect(v.activeCount, 4);
      expect(v.assignedCount, 3);
      expect(v.unassignedCount, 1);
      final g10 = v.summaryOf(10)!;
      expect(g10.members.map((x) => x.name), [
        '가',
        '나',
      ], reason: '가나다순, 가입 전 제외');
      expect(g10.count, 2);
      expect(g10.leaderName, '나');
      expect(g10.viceLeaderName, '가');
      expect(v.summaryOf(20)!.count, 1);
      expect(v.summaryOf(20)!.hasLeader, isFalse);
      expect(v.admins.map((x) => x.name), ['나']);
    });

    test('조장이 활동 중인 부원 목록에 없으면 이름을 알 수 없다 (지정은 되어 있음)', () {
      final state = MembersState(
        phase: MembersPhase.ready,
        members: [m(1, '가')],
        groups: const [MemberGroup(id: 10, label: '월 1-3시', leaderUserId: 99)],
      );
      final g = buildGroupsView(state).summaryOf(10)!;
      expect(g.hasLeader, isTrue);
      expect(g.leaderName, isNull);
    });
  });

  group('조 만들기 선택지', () {
    test('요일 5 × 시간대 2 = 10가지이고 이름은 "월 1-3시" 모양이다', () {
      expect(GroupChoices.all.length, 10);
      expect(
        GroupChoices.labelOf(const GroupSlot('MON', 'SLOT_13_15')),
        '월 1-3시',
      );
      expect(
        GroupChoices.labelOf(const GroupSlot('FRI', 'SLOT_15_17')),
        '금 3-5시',
      );
    });
  });
}
