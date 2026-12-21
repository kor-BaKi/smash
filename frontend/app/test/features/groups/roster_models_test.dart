import 'package:app/features/groups/roster_models.dart';
import 'package:app/features/groups/semester_models.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// 조 편성표 계산: 총원, 조장/부조장 중복 제거, 다른 조 소속, 조 없음 열, 미리보기의 배정 예정
void main() {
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

  const g1 = MemberGroup(
    id: 1,
    label: '월 1-3시',
    leaderUserId: 1,
    viceLeaderUserId: 2,
  );
  const g2 = MemberGroup(id: 2, label: '월 3-5시', leaderUserId: 3);
  const g3 = MemberGroup(id: 3, label: '화 1-3시');

  MembersState state(List<MemberSummary> list, [List<MemberGroup>? groups]) =>
      MembersState(
        phase: MembersPhase.ready,
        members: list,
        groups: groups ?? const [g1, g2, g3],
      );

  group('조 관리용 표', () {
    test('총원은 그 조에 소속된 활동 중 부원 수이고, 조장과 부조장은 조원 목록에서 중복으로 나오지 않는다', () {
      final d = buildManagedRoster(
        state([
          m(1, '조장', group: 1, admin: true),
          m(2, '부조장', group: 1, admin: true),
          m(10, '다은', group: 1),
          m(11, '가은', group: 1),
        ]),
      );
      final c = d.columns.first;
      expect(c.total, 4, reason: '조장과 부조장도 이 조 소속이라 총원에 든다');
      expect(c.members.map((p) => p.name), [
        '가은',
        '다은',
      ], reason: '가나다순, 조장·부조장 제외');
      expect(c.leader!.shownName, '조장');
      expect(c.leader!.note, isNull);
      expect(c.vice!.shownName, '부조장');
    });

    test('조장이 다른 조 소속이면 이름만 보이고 총원에 넣지 않으며 "다른 조 소속"이 붙는다', () {
      final d = buildManagedRoster(
        state([
          m(1, '조장', group: 2, admin: true),
          m(2, '부조장', group: 1, admin: true),
          m(10, '가은', group: 1),
        ]),
      );
      final c = d.columns.first;
      expect(c.total, 2, reason: '조장은 2조 소속이라 1조 총원에 넣지 않는다');
      expect(c.leader!.shownName, '조장');
      expect(c.leader!.note, '다른 조 소속');
      expect(c.members.map((p) => p.name), ['가은']);
    });

    test('조장이 조가 없는 부원이면 "조 없음" 보조 표시', () {
      final d = buildManagedRoster(state([m(1, '조장', admin: true)]));
      expect(d.columns.first.leader!.note, '조 없음');
    });

    test('지정이 없으면 "미지정", 지정은 있는데 활동 중인 부원 목록에 없으면 이름을 확인할 수 없다', () {
      final d = buildManagedRoster(state([m(10, '가은', group: 3)]));
      final c1 = d.columns[0];
      expect(c1.leader!.set, isTrue);
      expect(c1.leader!.shownName, '이름을 확인할 수 없어요');
      expect(c1.leader!.userId, 1);
      final c3 = d.columns[2];
      expect(c3.leader!.set, isFalse);
      expect(c3.leader!.shownName, '미지정');
      expect(c3.vice!.shownName, '미지정');
    });

    test('인원이 0인 조도 열로 보인다. 조가 10개 미만이면 있는 조만 열이 된다', () {
      final d = buildManagedRoster(state(const []));
      expect(d.columns.length, 3);
      expect([for (final c in d.columns) c.total], [0, 0, 0]);
      expect(d.totalCount, 0);
    });

    test('조가 없는 활동 중 부원이 있을 때만 맨 오른쪽에 "조 없음" 열이 생긴다', () {
      final none = buildManagedRoster(state([m(10, '가은', group: 1)]));
      expect(none.columns.any((c) => c.isNoGroup), isFalse);
      final d = buildManagedRoster(
        state([
          m(10, '가은', group: 1),
          m(11, '나은'),
          m(12, '다은'),
          m(13, '가입전', status: 'PENDING'),
        ]),
      );
      expect(d.columns.last.isNoGroup, isTrue);
      expect(d.columns.last.title, '조 없음');
      expect(d.columns.last.total, 2);
      expect(d.columns.last.members.map((p) => p.name), ['나은', '다은']);
      expect(d.totalCount, 3, reason: '활동 중인 부원만: 부원 관리의 전체 N명과 같다');
    });

    test('조원은 가나다순이다', () {
      final d = buildManagedRoster(
        state([
          m(10, '하준', group: 3),
          m(11, '가은', group: 3),
          m(12, '나은', group: 3),
        ]),
      );
      expect(d.columns[2].members.map((p) => p.name), ['가은', '나은', '하준']);
    });
  });

  group('미리보기용 표', () {
    final preview = AssignmentPreview(
      previewToken: 't',
      basedOnMemberIds: const [20, 21, 22],
      assignments: const [
        PreviewAssignment(
          userId: 20,
          name: '새부원가',
          assignedGroupId: 2,
          availableGroupIds: [2, 3],
        ),
        PreviewAssignment(
          userId: 21,
          name: '새부원나',
          assignedGroupId: 3,
          availableGroupIds: [3],
        ),
      ],
      unassigned: const [
        PreviewUnassigned(userId: 22, name: '미제출', reason: 'NO_AVAILABILITY'),
      ],
      distribution: const [],
    );

    MembersState members() => state([
      m(1, '조장', group: 1, admin: true),
      m(10, '기존', group: 1),
      m(20, '새부원가'),
      m(21, '새부원나'),
      m(22, '미제출'),
    ]);

    SemesterState sem({
      Map<int, int> edits = const {},
      List<DirectAssignment> direct = const [],
    }) => SemesterState(
      previewPhase: LoadPhase.ready,
      preview: preview,
      edits: edits,
      direct: direct,
    );

    test('이미 조가 있는 부원은 그대로, 배정 예정인 부원은 planned이고 총원에 든다', () {
      final d = buildPreviewRoster(members(), sem());
      final c1 = d.columns[0];
      expect(c1.members.map((p) => (p.name, p.planned)), [('기존', false)]);
      final c2 = d.columns[1];
      expect(c2.members.map((p) => (p.name, p.planned)), [('새부원가', true)]);
      expect(c2.total, 1);
      final c3 = d.columns[2];
      expect(c3.members.single.planned, isTrue);
    });

    test('조 바꾸기가 즉시 반영된다', () {
      final d = buildPreviewRoster(members(), sem(edits: {20: 3}));
      expect(d.columns[1].total, 0);
      expect(d.columns[2].members.map((p) => p.name), ['새부원가', '새부원나']);
    });

    test('가능 요일을 안 낸 부원은 "조 없음" 열에 있고, 직접 정하면 그 열에서 빠진다', () {
      final d = buildPreviewRoster(members(), sem());
      expect(d.columns.last.isNoGroup, isTrue);
      expect(d.columns.last.members.map((p) => p.name), ['미제출']);
      // 직접 정하면 서버에서 다시 받은 부원 목록에서 조가 있다
      final after = state([
        m(1, '조장', group: 1, admin: true),
        m(10, '기존', group: 1),
        m(20, '새부원가'),
        m(21, '새부원나'),
        m(22, '미제출', group: 3),
      ]);
      final d2 = buildPreviewRoster(
        after,
        sem(
          direct: const [DirectAssignment(userId: 22, name: '미제출', groupId: 3)],
        ),
      );
      expect(d2.columns.any((c) => c.isNoGroup), isFalse);
      expect(
        d2.columns[2].members.map((p) => (p.name, p.planned)).toList()
          ..sort((a, b) => a.$1.compareTo(b.$1)),
        [('미제출', false), ('새부원나', true)],
        reason: '직접 정한 부원은 이미 저장된 것이라 배정 예정이 아니다',
      );
    });

    test('직접 정한 부원도 아직 저장되지 않았으므로 배정 예정으로 구분된다 (조 없음 열에는 없다)', () {
      final d = buildPreviewRoster(
        members(),
        sem(
          direct: const [DirectAssignment(userId: 22, name: '미제출', groupId: 3)],
        ),
      );
      expect(d.columns.any((c) => c.isNoGroup), isFalse);
      final c3 = d.columns[2];
      expect(
        c3.members.map((p) => (p.name, p.planned)).toList()
          ..sort((a, b) => a.$1.compareTo(b.$1)),
        [('미제출', true), ('새부원나', true)],
      );
    });

    test('배정 예정인 임원이 이 조의 조장이면 조원 목록에서 빠지고 "다른 조 소속"도 붙지 않는다', () {
      final p = AssignmentPreview(
        previewToken: 't',
        basedOnMemberIds: const [1],
        assignments: const [
          PreviewAssignment(
            userId: 1,
            name: '조장',
            assignedGroupId: 1,
            availableGroupIds: [1],
          ),
        ],
        unassigned: const [],
        distribution: const [],
      );
      final d = buildPreviewRoster(
        state([m(1, '조장', admin: true)]),
        SemesterState(previewPhase: LoadPhase.ready, preview: p),
      );
      expect(d.columns[0].members, isEmpty);
      expect(d.columns[0].total, 1);
      expect(d.columns[0].leader!.note, isNull);
    });
  });
}
