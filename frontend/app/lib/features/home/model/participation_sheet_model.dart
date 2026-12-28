import 'activity_detail_model.dart';
import 'member_register_model.dart';

/// 활동 응답의 종류 (참여 현황 시트의 구역). 미응답은 임원에게만 보인다
enum ResponseKind {
  regular('참여'),
  carryover('이월'),
  otherGroup('타조참'),
  freeAttend('자유참석'),
  absent('불참'),
  noResponse('미응답');

  const ResponseKind(this.label);

  final String label;

  /// "참여" 칩에 들어가는 종류인가 (참여, 이월, 타조참, 자유참석). 불참과 미응답은 아니다
  bool get isParticipating =>
      this == regular ||
      this == carryover ||
      this == otherGroup ||
      this == freeAttend;
}

/// 목록의 한 줄: 사람과 그 사람의 응답 종류
class ResponseRow {
  const ResponseRow(this.person, this.kind);

  final ParticipantInfo person;
  final ResponseKind kind;
}

/// 이름 정렬 (한글 가나다 순). 앱이 정하는 순서이고 서버가 준 순서는 쓰지 않는다.
/// 한글은 완성형 글자의 유니코드 순서가 곧 가나다 순이다. 영문이 섞이면 대소문자를 구분하지 않고 비교한 뒤(영문이 한글보다 앞),
/// 같으면 원래 글자, 그래도 같으면 userId로 정해서 순서가 흔들리지 않는다.
int compareNames(ParticipantInfo a, ParticipantInfo b) {
  final an = a.name.trim();
  final bn = b.name.trim();
  var c = an.toLowerCase().compareTo(bn.toLowerCase());
  if (c != 0) return c;
  c = an.compareTo(bn);
  if (c != 0) return c;
  return a.userId.compareTo(b.userId);
}

List<ResponseRow> _sorted(Iterable<ResponseRow> rows) =>
    [...rows]..sort((a, b) => compareNames(a.person, b.person));

/// "참여" 쪽 사람들: 참여, 이월, 타조참, 자유참석을 모두 합쳐 이름 가나다 순으로. 줄마다 자기 응답 종류가 붙는다.
/// 칩의 숫자는 이 목록의 길이이다 (서버 summary를 더하지 않는다: 보이는 이름과 항상 같다)
List<ResponseRow> participatingRows(ActivityDetail detail) => _sorted([
  for (final kind in ResponseKind.values.where((k) => k.isParticipating))
    for (final p in responsesOf(detail, kind)) ResponseRow(p, kind),
]);

/// 불참한 사람들 (이름 가나다 순)
List<ResponseRow> absentRows(ActivityDetail detail) => _sorted([
  for (final p in detail.participants.absent)
    ResponseRow(p, ResponseKind.absent),
]);

/// 미응답 사람들을 줄로 (이미 가나다 순이다)
List<ResponseRow> noResponseRows(List<ParticipantInfo> people) => [
  for (final p in people) ResponseRow(p, ResponseKind.noResponse),
];

/// 서버의 이동 방법 값 → 화면의 말 (모르거나 없으면 null: 표시하지 않는다)
String? travelLabel(String? travelType) => switch (travelType) {
  'TOGETHER' => '함께 이동',
  'ALONE' => '혼자 이동',
  _ => null,
};

/// 활동 중인 조 부원의 상태 값 (서버 `Status.ACTIVE`)
const String activeMemberStatus = 'ACTIVE';

/// 응답 종류별 이름 목록 (서버가 준 순서 그대로)
List<ParticipantInfo> responsesOf(ActivityDetail detail, ResponseKind kind) =>
    switch (kind) {
      ResponseKind.regular => detail.participants.regular,
      ResponseKind.carryover => detail.participants.carryover,
      ResponseKind.otherGroup => detail.participants.otherGroup,
      ResponseKind.freeAttend => detail.participants.freeAttend,
      ResponseKind.absent => detail.participants.absent,
      ResponseKind.noResponse => const [],
    };

/// 이 활동에 아직 응답하지 않은 부원 (앱 계산, 임원 전용).
///
/// 활동의 조 전체 부원에서 **응답한 조원만** 뺀다. 이월과 타조참으로 다른 조에서 온 응답자는 조 목록에 없으니 영향이 없고,
/// 불참으로 응답한 사람도 응답한 것이라 미응답이 아니다. 활동 중이 아닌 사람(승인 대기, 불합격 등)은 뺀다.
/// 이름 순으로 정렬한다.
List<ParticipantInfo> computeNoResponse({
  required List<RegisteredMember> members,
  required ActivityDetail detail,
}) {
  final responded = <int>{
    for (final kind in ResponseKind.values)
      for (final p in responsesOf(detail, kind)) p.userId,
  };
  final seen = <int>{};
  final result = [
    for (final m in members)
      if (m.status == activeMemberStatus &&
          !responded.contains(m.id) &&
          seen.add(m.id))
        ParticipantInfo(
          userId: m.id,
          name: m.name,
          distinctName: m.distinctName,
        ),
  ];
  result.sort(compareNames);
  return result;
}

/// 목록의 묶음: 이동 방법(함께 이동, 혼자 이동, 이동 방법 미선택)으로 나눈 참여 쪽 사람들, 불참, 미응답
enum SheetSection {
  together('함께 이동'),
  alone('혼자 이동'),
  undecided('이동 방법 미선택'),
  absent('불참'),
  noResponse('미응답');

  const SheetSection(this.title);

  final String title;
}

/// 제목이 붙는 묶음 하나 (사람이 없는 묶음은 만들지 않는다)
class SectionRows {
  const SectionRows(this.section, this.rows);

  final SheetSection section;
  final List<ResponseRow> rows;

  /// "함께 이동 5명"
  String get heading => '${section.title} ${rows.length}명';
}

/// 참여 쪽 사람들을 이동 방법으로 묶는다: 함께 이동(TOGETHER), 혼자 이동(ALONE), 이동 방법 미선택(그 밖). 묶음 순서가 이 순서이고
/// 묶음 안은 이름 가나다 순이다. 사람이 없는 묶음은 빠진다
List<SectionRows> participatingSections(ActivityDetail detail) {
  final rows = participatingRows(detail);
  List<ResponseRow> pick(bool Function(String?) test) => [
    for (final r in rows)
      if (test(r.person.travelType)) r,
  ];
  final groups = [
    SectionRows(SheetSection.together, pick((t) => t == 'TOGETHER')),
    SectionRows(SheetSection.alone, pick((t) => t == 'ALONE')),
    SectionRows(
      SheetSection.undecided,
      pick((t) => t != 'TOGETHER' && t != 'ALONE'),
    ),
  ];
  return [
    for (final g in groups)
      if (g.rows.isNotEmpty) g,
  ];
}

/// 불참 묶음 (사람이 없으면 null)
SectionRows? absentSection(ActivityDetail detail) {
  final rows = absentRows(detail);
  return rows.isEmpty ? null : SectionRows(SheetSection.absent, rows);
}
