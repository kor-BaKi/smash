import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/model/member_register_model.dart';
import 'package:app/features/home/model/participation_sheet_model.dart';
import 'package:flutter_test/flutter_test.dart';

ParticipantInfo p(int id, String name, [String? travel]) =>
    ParticipantInfo(userId: id, name: name, travelType: travel);

RegisteredMember m(int id, String name, {String status = 'ACTIVE'}) =>
    RegisteredMember(id: id, name: name, studentNo: '2026$id', status: status);

ActivityDetail detail({
  List<ParticipantInfo> regular = const [],
  List<ParticipantInfo> carryover = const [],
  List<ParticipantInfo> otherGroup = const [],
  List<ParticipantInfo> freeAttend = const [],
  List<ParticipantInfo> absent = const [],
}) => ActivityDetail(
  activityId: 1,
  activityDate: '2026-12-10',
  groupLabel: '목 1-3시',
  activityType: 'REGULAR',
  isCancelled: false,
  summary: ActivitySummary(
    regular: regular.length,
    carryover: carryover.length,
    otherGroup: otherGroup.length,
    freeAttend: freeAttend.length,
    absent: absent.length,
  ),
  participants: ActivityParticipants(
    regular: regular,
    carryover: carryover,
    otherGroup: otherGroup,
    freeAttend: freeAttend,
    absent: absent,
  ),
);

void main() {
  group('미응답 계산 (조 전체 부원 − 응답한 조원)', () {
    test('응답한 조원은 빠지고 응답하지 않은 조원만 남는다 (이름 순)', () {
      final result = computeNoResponse(
        members: [m(1, '가'), m(2, '나'), m(3, '다'), m(4, '라')],
        detail: detail(regular: [p(1, '가')], absent: [p(3, '다')]),
      );
      expect(result.map((e) => e.userId), [2, 4]);
    });

    test('불참으로 응답한 사람은 응답한 것이라 미응답이 아니다', () {
      final result = computeNoResponse(
        members: [m(1, '가'), m(2, '나')],
        detail: detail(absent: [p(1, '가')]),
      );
      expect(result.map((e) => e.userId), [2]);
    });

    test('다섯 가지 응답(참여, 이월, 타조참, 자유참석, 불참) 모두 응답으로 센다', () {
      final result = computeNoResponse(
        members: [for (var i = 1; i <= 6; i++) m(i, '부원$i')],
        detail: detail(
          regular: [p(1, 'a')],
          carryover: [p(2, 'b')],
          otherGroup: [p(3, 'c')],
          freeAttend: [p(4, 'd')],
          absent: [p(5, 'e')],
        ),
      );
      expect(result.map((e) => e.userId), [6]);
    });

    test('이월과 타조참으로 다른 조에서 온 응답자는 조 목록에 없어도 계산에 영향이 없다', () {
      final result = computeNoResponse(
        members: [m(1, '가'), m(2, '나')],
        detail: detail(
          regular: [p(1, '가')],
          carryover: [p(90, '다른조1')],
          otherGroup: [p(91, '다른조2')],
        ),
      );
      expect(result.map((e) => e.userId), [
        2,
      ], reason: '다른 조 사람이 미응답에 섞이거나 조원이 빠지지 않는다');
    });

    test('활동 중이 아닌 사람(승인 대기, 불합격 등)은 뺀다', () {
      final result = computeNoResponse(
        members: [
          m(1, '가'),
          m(2, '나', status: 'PENDING'),
          m(3, '다', status: 'REJECTED'),
        ],
        detail: detail(),
      );
      expect(result.map((e) => e.userId), [1]);
    });

    test('같은 사람이 두 번 와도 한 번만 나오고, 모두 응답했으면 비어 있다', () {
      expect(
        computeNoResponse(
          members: [m(1, '가'), m(1, '가')],
          detail: detail(),
        ).map((e) => e.userId),
        [1],
      );
      expect(
        computeNoResponse(
          members: [m(1, '가')],
          detail: detail(regular: [p(1, '가')]),
        ),
        isEmpty,
      );
    });

    test('미응답 사람에는 이동 방법이 없다', () {
      final result = computeNoResponse(members: [m(1, '가')], detail: detail());
      expect(result.single.travelType, isNull);
    });
  });

  group('종류별 목록과 말', () {
    test('응답 종류마다 서버의 해당 목록을 그대로 돌려준다', () {
      final d = detail(
        regular: [p(1, 'a')],
        carryover: [p(2, 'b')],
        otherGroup: [p(3, 'c')],
        freeAttend: [p(4, 'd')],
        absent: [p(5, 'e')],
      );
      expect(responsesOf(d, ResponseKind.regular).single.userId, 1);
      expect(responsesOf(d, ResponseKind.carryover).single.userId, 2);
      expect(responsesOf(d, ResponseKind.otherGroup).single.userId, 3);
      expect(responsesOf(d, ResponseKind.freeAttend).single.userId, 4);
      expect(responsesOf(d, ResponseKind.absent).single.userId, 5);
      expect(responsesOf(d, ResponseKind.noResponse), isEmpty);
    });

    test('구역 이름은 용어 사전의 말이다', () {
      expect(ResponseKind.values.map((k) => k.label), [
        '참여',
        '이월',
        '타조참',
        '자유참석',
        '불참',
        '미응답',
      ]);
    });

    test('이동 방법은 함께 이동과 혼자 이동으로 읽고, 없거나 모르면 표시하지 않는다', () {
      expect(travelLabel('TOGETHER'), '함께 이동');
      expect(travelLabel('ALONE'), '혼자 이동');
      expect(travelLabel(null), isNull);
      expect(travelLabel('SOMETHING'), isNull);
    });
  });

  group('참여 쪽 목록과 칩 숫자', () {
    final d = detail(
      regular: [p(1, '하', 'TOGETHER'), p(2, '가')],
      carryover: [p(3, '나', 'TOGETHER')],
      otherGroup: [p(4, '다', 'ALONE')],
      freeAttend: [p(5, '라')],
      absent: [p(6, '마'), p(7, '바')],
    );

    test('참여 N은 참여, 이월, 타조참, 자유참석을 모두 더한 값이고 목록 길이와 같다', () {
      final rows = participatingRows(d);
      expect(rows.length, 5);
      expect(
        rows.length,
        d.participants.regular.length +
            d.participants.carryover.length +
            d.participants.otherGroup.length +
            d.participants.freeAttend.length,
      );
    });

    test('서버 summary가 목록과 어긋나도 칩 숫자는 보이는 목록 길이를 따른다', () {
      final skewed = ActivityDetail(
        activityId: 1,
        activityDate: '2026-12-10',
        groupLabel: '목 1-3시',
        activityType: 'REGULAR',
        isCancelled: false,
        summary: ActivitySummary(
          regular: 99,
          carryover: 99,
          otherGroup: 99,
          freeAttend: 99,
          absent: 99,
        ),
        participants: d.participants,
      );
      expect(participatingRows(skewed).length, 5);
      expect(absentRows(skewed).length, 2);
    });

    test('참여 쪽은 가나다 순이고 줄마다 자기 응답 종류가 붙는다', () {
      final rows = participatingRows(d);
      expect(rows.map((r) => r.person.name), ['가', '나', '다', '라', '하']);
      expect(rows.map((r) => r.kind), [
        ResponseKind.regular,
        ResponseKind.carryover,
        ResponseKind.otherGroup,
        ResponseKind.freeAttend,
        ResponseKind.regular,
      ]);
    });

    test('불참은 따로 모아 가나다 순이고 종류는 불참이다', () {
      final rows = absentRows(d);
      expect(rows.map((r) => r.person.name), ['마', '바']);
      expect(rows.every((r) => r.kind == ResponseKind.absent), isTrue);
    });

    test('자유참석은 참여 쪽에 들어가고 종류 글자는 "자유참석"이다', () {
      expect(ResponseKind.freeAttend.isParticipating, isTrue);
      expect(ResponseKind.freeAttend.label, '자유참석');
      expect(ResponseKind.absent.isParticipating, isFalse);
      expect(ResponseKind.noResponse.isParticipating, isFalse);
      expect(
        participatingRows(
          d,
        ).where((r) => r.kind == ResponseKind.freeAttend).single.person.name,
        '라',
      );
    });

    test('응답이 하나도 없으면 두 목록이 모두 비어 있다', () {
      expect(participatingRows(detail()), isEmpty);
      expect(absentRows(detail()), isEmpty);
    });
  });

  group('이름 정렬 (가나다 순)', () {
    List<String> sortedNames(List<ParticipantInfo> people) =>
        (people.toList()..sort(compareNames)).map((e) => e.name).toList();

    test('한글 이름은 가나다 순이다', () {
      expect(
        sortedNames([
          p(1, '하준'),
          p(2, '김동현'),
          p(3, '강감찬'),
          p(4, '유관순'),
          p(5, '이서연'),
          p(6, '나리'),
          p(7, '박바다'),
        ]),
        ['강감찬', '김동현', '나리', '박바다', '유관순', '이서연', '하준'],
      );
    });

    test('ㄱ부터 ㅎ까지 첫 글자 순서가 맞다 (쌍자음과 받침이 있는 글자도)', () {
      expect(
        sortedNames([
          p(1, '하'),
          p(2, '까'),
          p(3, '가'),
          p(4, '각'),
          p(5, '나'),
          p(6, '타'),
          p(7, '파'),
          p(8, '다'),
        ]),
        ['가', '각', '까', '나', '다', '타', '파', '하'],
      );
    });

    test('같은 이름은 userId 순으로 안정되게 정해진다 (넣은 순서와 상관없다)', () {
      final a = [p(9, '김하늘'), p(3, '김하늘'), p(5, '김하늘')];
      expect((a.toList()..sort(compareNames)).map((e) => e.userId).toList(), [
        3,
        5,
        9,
      ]);
      expect(
        (a.reversed.toList()..sort(compareNames)).map((e) => e.userId).toList(),
        [3, 5, 9],
      );
    });

    test('영문이 섞여도 순서가 흔들리지 않는다 (영문이 한글보다 앞, 대소문자 구분 없이)', () {
      final people = [
        p(1, '가나'),
        p(2, 'bob'),
        p(3, 'Alice'),
        p(4, '나다'),
        p(5, 'alice'),
      ];
      final order = sortedNames(people);
      expect(order, ['Alice', 'alice', 'bob', '가나', '나다']);
      expect(sortedNames(people.reversed.toList()), order);
    });

    test('영문은 대소문자를 구분하지 않고 철자 순이다 (대문자가 항상 앞서지 않는다)', () {
      expect(
        sortedNames([p(1, 'Carol'), p(2, 'bob'), p(3, 'Dave'), p(4, 'amy')]),
        ['amy', 'bob', 'Carol', 'Dave'],
      );
    });

    test('앞뒤 공백은 정렬에 영향을 주지 않는다', () {
      expect(sortedNames([p(1, ' 나'), p(2, '가 ')]), ['가 ', ' 나']);
    });

    test('서버가 준 순서가 아니라 앱이 정한 순서이다', () {
      final d1 = detail(regular: [p(1, '다'), p(2, '가'), p(3, '나')]);
      final d2 = detail(regular: [p(3, '나'), p(1, '다'), p(2, '가')]);
      expect(
        participatingRows(d1).map((r) => r.person.name).toList(),
        participatingRows(d2).map((r) => r.person.name).toList(),
      );
    });

    test('미응답도 같은 정렬이다', () {
      final result = computeNoResponse(
        members: [m(3, '다'), m(1, '가'), m(2, '나')],
        detail: detail(),
      );
      expect(result.map((e) => e.name), ['가', '나', '다']);
    });
  });

  group('이동 방법 묶음', () {
    final d = detail(
      regular: [p(1, '하', 'TOGETHER'), p(2, '가', 'ALONE'), p(3, '라')],
      carryover: [p(4, '나', 'TOGETHER')],
      otherGroup: [p(5, '다', 'ALONE')],
      freeAttend: [p(6, '마', 'TOGETHER')],
      absent: [p(7, '바', 'TOGETHER'), p(8, '사')],
    );

    test('묶음 순서는 함께 이동, 혼자 이동, 이동 방법 미선택이고 묶음 안은 가나다 순이다', () {
      final sections = participatingSections(d);
      expect(sections.map((s) => s.section), [
        SheetSection.together,
        SheetSection.alone,
        SheetSection.undecided,
      ]);
      expect(sections[0].rows.map((r) => r.person.name), ['나', '마', '하']);
      expect(sections[1].rows.map((r) => r.person.name), ['가', '다']);
      expect(sections[2].rows.map((r) => r.person.name), ['라']);
    });

    test('줄마다 자기 응답 종류가 유지된다 (이월, 자유참석 등)', () {
      final together = participatingSections(d).first.rows;
      expect(together.map((r) => r.kind), [
        ResponseKind.carryover,
        ResponseKind.freeAttend,
        ResponseKind.regular,
      ]);
    });

    test('묶음 제목은 "함께 이동 3명"처럼 이름과 인원이다', () {
      final sections = participatingSections(d);
      expect(sections.map((s) => s.heading), [
        '함께 이동 3명',
        '혼자 이동 2명',
        '이동 방법 미선택 1명',
      ]);
      expect(SheetSection.absent.title, '불참');
    });

    test('사람이 없는 묶음은 만들지 않는다', () {
      final onlyTogether = detail(regular: [p(1, '가', 'TOGETHER')]);
      expect(participatingSections(onlyTogether).map((s) => s.section), [
        SheetSection.together,
      ]);
      expect(participatingSections(detail()), isEmpty);
      expect(absentSection(detail()), isNull);
    });

    test('불참 묶음은 이동 방법과 상관없이 한 묶음이고 가나다 순이다', () {
      final a = absentSection(d)!;
      expect(a.section, SheetSection.absent);
      expect(a.rows.map((r) => r.person.name), ['바', '사']);
      expect(a.heading, '불참 2명');
    });

    test('묶음에 나뉘어도 합은 참여 칸 숫자(참여 쪽 이름 수)와 같다', () {
      final total = participatingSections(
        d,
      ).fold<int>(0, (sum, s) => sum + s.rows.length);
      expect(total, participatingRows(d).length);
    });

    test('서버가 준 순서가 달라도 묶음과 순서는 같다', () {
      final shuffled = detail(
        regular: [p(3, '라'), p(2, '가', 'ALONE'), p(1, '하', 'TOGETHER')],
        carryover: [p(4, '나', 'TOGETHER')],
        otherGroup: [p(5, '다', 'ALONE')],
        freeAttend: [p(6, '마', 'TOGETHER')],
      );
      List<String> flat(ActivityDetail x) => [
        for (final s in participatingSections(x))
          for (final r in s.rows) r.person.name,
      ];
      expect(flat(shuffled), flat(d));
    });
  });
}
