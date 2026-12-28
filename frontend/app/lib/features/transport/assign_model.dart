import '../../core/format/person_name.dart';
import '../home/model/activity_detail_model.dart';
import '../home/model/transport_model.dart';

/// 호차 배정에 쓰는 사람 한 명 (이름과 학번은 서버가 준 그대로)
class AssignPerson {
  const AssignPerson({
    required this.userId,
    required this.name,
    this.distinctName,
    this.studentNo,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;
  final String? studentNo;

  String get shownName => personName(name, distinctName);

  /// 탈퇴한 사람은 서버가 이름을 이것으로 바꾼다
  static const String withdrawnName = '탈퇴한 회원';

  bool get isWithdrawn => name == withdrawnName;

  /// 학번 끝 4자리 (학번 전체를 화면에 펼치지 않는다). 언제 보일지는 [AssignState.tailOf]가 정한다
  String? get studentNoTail {
    final no = studentNo;
    if (no == null || no.isEmpty) return null;
    return no.length <= 4 ? no : no.substring(no.length - 4);
  }
}

/// 한 호차에 들어갈 수 있는 사람 수 (서버는 강제하지 않아서 앱이 막는다)
const int maxPeoplePerGroup = 4;

/// 그 활동의 응답자를 이동 방법으로 나눈 것.
///
/// - [candidates]: 함께 이동(TOGETHER)을 고른 사람. 호차에 넣을 수 있는 사람은 이들뿐이다
/// - [undecided]: 이동 방법을 아직 고르지 않은 사람 (서버가 걸러 주지 않아서 앱이 뺀다)
/// - [alone]: 혼자 이동하는 사람 (호차에 넣지 않는다)
class AssignPool {
  const AssignPool({
    this.candidates = const [],
    this.undecided = const [],
    this.alone = const [],
  });

  final List<AssignPerson> candidates;
  final List<AssignPerson> undecided;
  final List<AssignPerson> alone;

  static const AssignPool empty = AssignPool();

  /// 서버의 응답자 목록(불참은 서버가 이미 뺐다)에서 만든다. 같은 사람이 두 번 오면 처음 것만 쓴다
  factory AssignPool.fromParticipants(List<ActivityParticipant> participants) {
    final seen = <int>{};
    final together = <AssignPerson>[];
    final undecided = <AssignPerson>[];
    final alone = <AssignPerson>[];
    for (final p in participants) {
      if (!seen.add(p.userId)) continue;
      final person = AssignPerson(
        userId: p.userId,
        name: p.name,
        distinctName: p.distinctName,
        studentNo: p.studentNo,
      );
      switch (p.travelType) {
        case 'TOGETHER':
          together.add(person);
        case 'ALONE':
          alone.add(person);
        default:
          undecided.add(person);
      }
    }
    int byName(AssignPerson a, AssignPerson b) {
      final c = a.name.compareTo(b.name);
      return c != 0 ? c : a.userId.compareTo(b.userId);
    }

    together.sort(byName);
    undecided.sort(byName);
    alone.sort(byName);
    return AssignPool(candidates: together, undecided: undecided, alone: alone);
  }

  bool isCandidate(int userId) => candidates.any((p) => p.userId == userId);

  AssignPerson? candidate(int userId) {
    for (final p in candidates) {
      if (p.userId == userId) return p;
    }
    return null;
  }
}

/// 호차에 들어 있는 사람이 지금 후보인가
enum AssignMemberStatus {
  /// 함께 이동으로 응답한 후보
  candidate,

  /// 후보가 아니다: 불참이나 혼자 이동으로 응답을 바꿨거나 응답을 취소했다
  changed,

  /// 탈퇴한 회원
  withdrawn,
}

/// 사람을 넣으려 한 결과
enum AssignAddResult { added, full, duplicate, noGroup, notCandidate }

/// 화면에서 만들고 있는 배정: 호차마다 사람 id 목록. 호차 번호는 목록 순서(1부터)이다.
///
/// 규칙 (서버는 강제하지 않아서 앱이 전부 막는다): 호차당 최대 [maxPeoplePerGroup]명, 한 사람은 한 호차에만,
/// 저장할 때 빈 호차 없음. 값은 바뀌지 않고, 바꾸면 새 [AssignDraft]를 돌려준다.
class AssignDraft {
  const AssignDraft(this.groups);

  final List<List<int>> groups;

  static const AssignDraft empty = AssignDraft([]);

  /// 서버의 현재 호차 목록 (호차 번호 순서 그대로)
  factory AssignDraft.fromServer(List<TransportGroupInfo> groups) {
    final sorted = [...groups]
      ..sort((a, b) => a.groupNumber.compareTo(b.groupNumber));
    return AssignDraft([
      for (final g in sorted) [for (final m in g.members) m.userId],
    ]);
  }

  int get groupCount => groups.length;

  Set<int> get assignedIds => {for (final g in groups) ...g};

  int get assignedCount => assignedIds.length;

  bool isFull(int index) => groups[index].length >= maxPeoplePerGroup;

  bool contains(int userId) => groups.any((g) => g.contains(userId));

  /// 사람이 들어 있는 호차의 위치 (없으면 null)
  int? groupOf(int userId) {
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].contains(userId)) return i;
    }
    return null;
  }

  List<int> get emptyGroupIndexes => [
    for (var i = 0; i < groups.length; i++)
      if (groups[i].isEmpty) i,
  ];

  /// 사람 [userId]를 [groupIndex]호차에 넣는다. 못 넣으면 이유만 알린다 ([addResult]가 added가 아니면 [draft]는 그대로)
  (AssignDraft draft, AssignAddResult result) add(int groupIndex, int userId) {
    if (groupIndex < 0 || groupIndex >= groups.length) {
      return (this, AssignAddResult.noGroup);
    }
    if (contains(userId)) return (this, AssignAddResult.duplicate);
    if (isFull(groupIndex)) return (this, AssignAddResult.full);
    return (
      AssignDraft([
        for (var i = 0; i < groups.length; i++)
          if (i == groupIndex) [...groups[i], userId] else groups[i],
      ]),
      AssignAddResult.added,
    );
  }

  /// 사람을 호차에서 뺀다 (배정 안 된 사람으로 돌아간다)
  AssignDraft remove(int userId) => AssignDraft([
    for (final g in groups) [...g.where((id) => id != userId)],
  ]);

  /// 맨 뒤에 빈 호차를 더한다 (번호는 순서대로 이어진다)
  AssignDraft addGroup() => AssignDraft([...groups, <int>[]]);

  /// 빈 호차만 지울 수 있다 (사람이 있으면 그대로). 뒤 호차의 번호가 하나씩 당겨진다
  AssignDraft removeGroup(int index) {
    if (index < 0 || index >= groups.length || groups[index].isNotEmpty) {
      return this;
    }
    return AssignDraft([
      for (var i = 0; i < groups.length; i++)
        if (i != index) groups[i],
    ]);
  }

  /// [unassignedIds]를 순서대로 빈 자리에 채운다. 앞 호차의 빈 자리부터 채우고, 모자라면 새 호차를 4명씩 만든다
  AssignDraft fill(List<int> unassignedIds) {
    final next = [
      for (final g in groups) [...g],
    ];
    for (final id in unassignedIds) {
      if (next.any((g) => g.contains(id))) continue;
      var placed = false;
      for (final g in next) {
        if (g.length < maxPeoplePerGroup) {
          g.add(id);
          placed = true;
          break;
        }
      }
      if (!placed) next.add([id]);
    }
    return AssignDraft(next);
  }

  /// 비어 있지 않은 호차만 남긴다
  AssignDraft withoutEmpty() => AssignDraft([
    for (final g in groups)
      if (g.isNotEmpty) g,
  ]);

  /// 서버에 보낼 본문의 호차 목록: 호차 순서와 사람 id 목록 그대로 (빈 호차는 보내지 않는다)
  List<List<int>> toRequest() => [
    for (final g in groups)
      if (g.isNotEmpty) [...g],
  ];

  /// 같은 배정인가: 빈 호차는 없는 것으로 보고, 한 호차 안의 순서는 보지 않는다 (호차 순서는 본다)
  bool sameAs(AssignDraft other) {
    final a = withoutEmpty().groups;
    final b = other.withoutEmpty().groups;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].length != b[i].length) return false;
      if (!a[i].toSet().containsAll(b[i])) return false;
    }
    return true;
  }
}

/// 배정 활동 한 개 (활동 고르기)
class AssignActivity {
  const AssignActivity({
    required this.activityId,
    required this.label,
    this.dateText,
    this.isMine = false,
    this.isToday = false,
  });

  final int activityId;

  /// 조 이름과 시간 ("목 1-3시" 같은 서버의 조 이름)
  final String label;

  /// "12월 10일" (모르면 null)
  final String? dateText;

  /// 내 조의 활동인가
  final bool isMine;

  /// 서버가 준 오늘 활동인가. 오늘 활동이면 저장할 때 호차가 바뀐 부원에게 알림이 간다
  final bool isToday;

  String get title => dateText == null ? label : '$dateText $label';
}

/// 저장하지 못하는 이유 (없으면 저장할 수 있다)
enum AssignBlocker { unchanged, nothingAssigned, emptyGroup }

/// [AssignBlocker]를 사용자에게 보이는 문구로
String assignBlockerText(AssignBlocker blocker) => switch (blocker) {
  AssignBlocker.unchanged => '바뀐 내용이 없어요.',
  AssignBlocker.nothingAssigned => '배정된 사람이 없어요. 사람을 눌러 호차에 넣어 주세요.',
  AssignBlocker.emptyGroup => '빈 호차가 있어요. 사람을 넣거나 호차를 지워 주세요.',
};
