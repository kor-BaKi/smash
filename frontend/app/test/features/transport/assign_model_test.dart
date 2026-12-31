import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/transport/assign_model.dart';
import 'package:flutter_test/flutter_test.dart';

ActivityParticipant p(
  int id,
  String name,
  String? travel, {
  String no = '20260101',
}) => ActivityParticipant(
  userId: id,
  name: name,
  studentNo: no,
  participationType: 'REGULAR',
  travelType: travel,
);

void main() {
  test('참여자 응답의 구분 이름이 배정 화면의 이름까지 이어진다', () {
    final pool = AssignPool.fromParticipants([
      ActivityParticipant.fromJson(const {
        'userId': 4,
        'name': '김민준',
        'distinctName': '키 큰',
        'studentNo': '20260104',
        'participationType': 'REGULAR',
        'travelType': 'TOGETHER',
      }),
    ]);
    expect(pool.candidates.single.shownName, '김민준 (키 큰)');
  });

  group('후보 만들기', () {
    test('함께 이동(TOGETHER)만 후보이고, 고르지 않은 사람과 혼자 이동하는 사람은 따로 나뉜다', () {
      final pool = AssignPool.fromParticipants([
        p(1, '가', 'TOGETHER'),
        p(2, '나', 'ALONE'),
        p(3, '다', null),
        p(4, '라', 'TOGETHER'),
      ]);
      expect(pool.candidates.map((e) => e.userId), [1, 4]);
      expect(pool.undecided.map((e) => e.userId), [3]);
      expect(pool.alone.map((e) => e.userId), [2]);
      expect(pool.isCandidate(1), isTrue);
      expect(pool.isCandidate(2), isFalse);
      expect(pool.isCandidate(3), isFalse, reason: '이동 방법을 안 고른 사람은 후보가 아니다');
    });

    test('알 수 없는 이동 방법 값도 후보가 되지 않는다 (고르지 않은 사람으로 본다)', () {
      final pool = AssignPool.fromParticipants([p(1, '가', 'SOMETHING')]);
      expect(pool.candidates, isEmpty);
      expect(pool.undecided, hasLength(1));
    });

    test('임원 본인도 응답했으면 후보에 들어간다 (서버가 따로 빼지 않는다)', () {
      final pool = AssignPool.fromParticipants([
        p(2, '임원', 'TOGETHER'),
        p(3, '김하늘', 'TOGETHER'),
      ]);
      expect(pool.candidates.map((e) => e.userId), containsAll([2, 3]));
    });

    test('같은 사람이 두 번 오면 한 번만, 이름 순으로 정렬한다', () {
      final pool = AssignPool.fromParticipants([
        p(5, '하', 'TOGETHER'),
        p(1, '가', 'TOGETHER'),
        p(5, '하', 'TOGETHER'),
      ]);
      expect(pool.candidates.map((e) => e.userId), [1, 5]);
    });

    test('학번은 끝 4자리만 보인다 (짧으면 그대로, 없으면 없음)', () {
      expect(
        const AssignPerson(
          userId: 1,
          name: 'a',
          studentNo: '20260123',
        ).studentNoTail,
        '0123',
      );
      expect(
        const AssignPerson(
          userId: 1,
          name: 'a',
          studentNo: '123',
        ).studentNoTail,
        '123',
      );
      expect(
        const AssignPerson(userId: 1, name: 'a', studentNo: '').studentNoTail,
        isNull,
      );
      expect(const AssignPerson(userId: 1, name: 'a').studentNoTail, isNull);
    });

    test('탈퇴한 회원은 이름으로 알아본다', () {
      expect(const AssignPerson(userId: 9, name: '탈퇴한 회원').isWithdrawn, isTrue);
      expect(const AssignPerson(userId: 9, name: '김하늘').isWithdrawn, isFalse);
    });
  });

  group('배정 규칙', () {
    test('호차당 최대 4명: 5번째는 들어가지 않고 이유만 알린다', () {
      var d = const AssignDraft([[]]);
      for (var i = 1; i <= 4; i++) {
        final r = d.add(0, i);
        expect(r.$2, AssignAddResult.added);
        d = r.$1;
      }
      expect(d.isFull(0), isTrue);
      final r = d.add(0, 5);
      expect(r.$2, AssignAddResult.full);
      expect(r.$1.groups, [
        [1, 2, 3, 4],
      ]);
      expect(r.$1, same(d), reason: '바뀌지 않는다');
    });

    test('한 사람은 한 호차에만: 이미 어느 호차에 있으면 다시 넣을 수 없다', () {
      final d = const AssignDraft([
        [1],
        [],
      ]);
      expect(d.add(1, 1).$2, AssignAddResult.duplicate);
      expect(d.add(0, 1).$2, AssignAddResult.duplicate);
    });

    test('없는 호차에는 넣을 수 없다', () {
      expect(const AssignDraft([[]]).add(3, 1).$2, AssignAddResult.noGroup);
      expect(const AssignDraft([[]]).add(-1, 1).$2, AssignAddResult.noGroup);
    });

    test('사람을 빼면 배정 안 된 사람으로 돌아가고, 다른 호차에 다시 넣을 수 있다', () {
      var d = const AssignDraft([
        [1, 2],
        [],
      ]);
      d = d.remove(2);
      expect(d.groups, [
        [1],
        [],
      ]);
      expect(d.add(1, 2).$1.groups, [
        [1],
        [2],
      ]);
    });

    test('호차를 더하면 맨 뒤에 비어 있는 호차가 생기고 번호는 순서대로다', () {
      final d = const AssignDraft([
        [1],
      ]).addGroup().addGroup();
      expect(d.groupCount, 3);
      expect(d.emptyGroupIndexes, [1, 2]);
    });

    test('빈 호차만 지울 수 있고, 지우면 뒤 호차 번호가 당겨진다', () {
      final d = const AssignDraft([
        [1],
        [],
        [3],
      ]);
      expect(d.removeGroup(0), same(d), reason: '사람이 있으면 지워지지 않는다');
      expect(d.removeGroup(1).groups, [
        [1],
        [3],
      ]);
    });

    test('빈 호차는 저장 본문에서 빠지고, 호차 순서와 멤버 id 목록이 그대로다', () {
      const d = AssignDraft([
        [7, 3],
        [],
        [9],
      ]);
      expect(d.toRequest(), [
        [7, 3],
        [9],
      ]);
      expect(d.assignedCount, 3);
    });

    test('빠른 채우기: 앞 호차의 빈 자리부터 채우고 모자라면 4명씩 새 호차를 만든다', () {
      const d = AssignDraft([
        [1, 2],
        [],
      ]);
      final filled = d.fill([3, 4, 5, 6, 7, 8, 9, 10, 11]);
      expect(filled.groups, [
        [1, 2, 3, 4],
        [5, 6, 7, 8],
        [9, 10, 11],
      ]);
      for (final g in filled.groups) {
        expect(g.length, lessThanOrEqualTo(maxPeoplePerGroup));
      }
    });

    test('빠른 채우기는 이미 배정된 사람을 다시 넣지 않는다', () {
      const d = AssignDraft([
        [1],
      ]);
      expect(d.fill([1, 2]).groups, [
        [1, 2],
      ]);
    });

    test('16명을 빠른 채우기하면 4명씩 4개 호차가 된다', () {
      final filled = const AssignDraft([
        [],
      ]).fill([for (var i = 1; i <= 16; i++) i]);
      expect(filled.groups.map((g) => g.length), [4, 4, 4, 4]);
      expect(filled.assignedCount, 16);
    });
  });

  group('서버 배정과 비교', () {
    TransportGroupInfo g(int id, int number, List<int> members) =>
        TransportGroupInfo(
          groupId: id,
          groupNumber: number,
          members: [
            for (final m in members)
              TransportMemberInfo(userId: m, name: 'n$m'),
          ],
        );

    test('서버의 호차는 번호 순서로 읽는다', () {
      final d = AssignDraft.fromServer([
        g(20, 2, [3, 4]),
        g(10, 1, [1, 2]),
      ]);
      expect(d.groups, [
        [1, 2],
        [3, 4],
      ]);
    });

    test('같은 배정인가: 호차 안의 순서와 빈 호차는 보지 않고 호차 순서는 본다', () {
      const a = AssignDraft([
        [1, 2],
        [3],
      ]);
      expect(
        a.sameAs(
          const AssignDraft([
            [2, 1],
            [3],
            [],
          ]),
        ),
        isTrue,
      );
      expect(
        a.sameAs(
          const AssignDraft([
            [3],
            [1, 2],
          ]),
        ),
        isFalse,
        reason: '호차 순서가 다르다',
      );
      expect(
        a.sameAs(
          const AssignDraft([
            [1, 2],
            [3, 4],
          ]),
        ),
        isFalse,
      );
      const b = AssignDraft([
        [1, 2],
        [3, 4],
      ]);
      expect(
        b.sameAs(
          const AssignDraft([
            [3, 4],
            [1, 2],
          ]),
        ),
        isFalse,
        reason: '크기가 같아도 호차 번호가 바뀌면 다른 배정이다',
      );
      expect(const AssignDraft([[]]).sameAs(AssignDraft.empty), isTrue);
    });
  });
}
