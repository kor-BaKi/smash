import '../../core/format/person_name.dart';
import '../members/member_models.dart';
import '../members/members_provider.dart';
import 'semester_provider.dart';

/// 조 편성표에 보이는 조원 한 명
class RosterPerson {
  const RosterPerson({
    this.id,
    required this.name,
    this.planned = false,
    this.isMe = false,
  });

  /// 부원용 표에는 없다 (서버가 다른 부원의 id를 주지 않는다)
  final int? id;

  /// 화면에 보일 이름 (구분 이름이 붙어 있다)
  final String name;

  /// 미리보기에서 배정 예정인 부원 (아직 저장되지 않았다)
  final bool planned;

  /// 로그인한 나인가 (부원용 표에서만 쓴다. 서버가 알려 준다)
  final bool isMe;
}

/// 조장 또는 부조장 칸
class RosterLeader {
  const RosterLeader({
    required this.role,
    required this.set,
    this.userId,
    this.name,
    this.note,
    this.isMe = false,
    this.unsetText = unsetName,
  });

  /// '조장' 또는 '부조장'
  final String role;

  /// 지정되어 있는가
  final bool set;
  final int? userId;

  /// 이름을 알 수 없으면 null (지정은 되어 있지만 활동 중인 부원 목록에 없을 때)
  final String? name;

  /// 이름 옆에 붙는 짧은 보조 표시 (그 조 소속이 아닐 때 "다른 조 소속")
  final String? note;

  /// 로그인한 나인가 (부원용 표에서만 쓴다)
  final bool isMe;

  /// [set]이 아닐 때 보일 글자
  final String unsetText;

  static const unknownName = '이름을 확인할 수 없어요';
  static const unsetName = '미지정';

  /// 부원용 표: 서버는 그 조에 속한 조장만 알려 준다. 없으면 정하지 않은 것인지 다른 조 소속인지 알 수 없다
  static const notInGroupName = '이 조에 없어요';
  static const otherGroupNote = '다른 조 소속';
  static const noGroupNote = '조 없음';

  String get shownName => set ? (name ?? unknownName) : unsetText;
}

/// 조 편성표의 열 하나: 조 하나, 또는 조가 없는 부원 ("조 없음")
class RosterColumn {
  const RosterColumn({
    required this.key,
    required this.title,
    required this.total,
    required this.members,
    this.leader,
    this.vice,
    this.isMine = false,
  });

  final String key;
  final String title;

  /// 총원: 그 조에 소속된 활동 중 부원 수 (조장과 부조장이 다른 조 소속이면 넣지 않는다)
  final int total;

  /// 조원 (가나다순, 이 조의 조장과 부조장은 빠져 있다)
  final List<RosterPerson> members;

  /// 조 열에만 있다 ("조 없음" 열은 null)
  final RosterLeader? leader;
  final RosterLeader? vice;

  /// 내 조인가 (부원용 표에서만 쓴다)
  final bool isMine;

  bool get isNoGroup => leader == null && vice == null;
}

class RosterData {
  const RosterData({required this.columns, required this.totalCount});

  final List<RosterColumn> columns;

  /// 화면 맨 위의 인원: 임원용 표는 활동 중인 부원 수, 부원용 표는 조에 있는 부원 수
  final int totalCount;

  bool get hasGroups => columns.any((c) => !c.isNoGroup);
  int get memberRows =>
      columns.fold(0, (m, c) => c.members.length > m ? c.members.length : m);
}

const noGroupTitle = '조 없음';
const noGroupKey = 'none';

int _byName(RosterPerson a, RosterPerson b) {
  final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return c != 0 ? c : (a.id ?? 0).compareTo(b.id ?? 0);
}

RosterLeader _leader(
  String role,
  int? userId,
  int groupId,
  Map<int, MemberSummary> active,
  Map<int, int?> groupOf,
) {
  if (userId == null) return RosterLeader(role: role, set: false);
  final m = active[userId];
  String? note;
  if (m != null && groupOf[userId] != groupId) {
    note = groupOf[userId] == null
        ? RosterLeader.noGroupNote
        : RosterLeader.otherGroupNote;
  }
  return RosterLeader(
    role: role,
    set: true,
    userId: userId,
    name: m?.shownName,
    note: note,
  );
}

RosterColumn _groupColumn(
  MemberGroup g,
  Map<int, MemberSummary> active,
  Map<int, int?> groupOf,
  List<RosterPerson> persons,
) {
  final sorted = [...persons]..sort(_byName);
  final skip = {?g.leaderUserId, ?g.viceLeaderUserId};
  return RosterColumn(
    key: 'g${g.id}',
    title: g.label,
    total: sorted.length,
    members: [
      for (final p in sorted)
        if (!skip.contains(p.id)) p,
    ],
    leader: _leader('조장', g.leaderUserId, g.id, active, groupOf),
    vice: _leader('부조장', g.viceLeaderUserId, g.id, active, groupOf),
  );
}

/// 조 관리용 표: 부원 목록(`membersProvider`)에서 앱이 계산한다. 조 관리 숫자와 같다
RosterData buildManagedRoster(MembersState state) {
  final active = state.activeMembers;
  final byId = {for (final m in active) m.id: m};
  final groupOf = {for (final m in active) m.id: m.groupId};
  final byGroup = <int, List<RosterPerson>>{};
  final none = <RosterPerson>[];
  for (final m in active) {
    final p = RosterPerson(id: m.id, name: m.shownName);
    final gid = m.groupId;
    if (gid == null) {
      none.add(p);
    } else {
      byGroup.putIfAbsent(gid, () => []).add(p);
    }
  }
  return RosterData(
    columns: [
      for (final g in state.groups)
        _groupColumn(g, byId, groupOf, byGroup[g.id] ?? const []),
      if (none.isNotEmpty)
        RosterColumn(
          key: noGroupKey,
          title: noGroupTitle,
          total: none.length,
          members: [...none]..sort(_byName),
        ),
    ],
    totalCount: active.length,
  );
}

/// 미리보기용 표: 이미 조가 있는 부원은 그대로, 배정 예정인 부원은 [RosterPerson.planned]로 구분한다.
/// 바꾼 조(edits)와 직접 정한 부원이 반영되고, 가능 요일을 안 낸 부원은 "조 없음" 열에 있다
RosterData buildPreviewRoster(MembersState members, SemesterState state) {
  final preview = state.preview;
  final active = members.activeMembers;
  final byId = {for (final m in active) m.id: m};
  final groupOf = {for (final m in active) m.id: m.groupId};
  final byGroup = <int, List<RosterPerson>>{};
  final seen = <int>{};
  for (final m in active) {
    final gid = m.groupId;
    if (gid == null) continue;
    seen.add(m.id);
    byGroup
        .putIfAbsent(gid, () => [])
        .add(RosterPerson(id: m.id, name: m.shownName));
  }
  if (preview != null) {
    for (final a in preview.assignments) {
      if (!seen.add(a.userId)) continue;
      groupOf[a.userId] = state.currentGroupOf(a);
      byGroup
          .putIfAbsent(state.currentGroupOf(a), () => [])
          .add(RosterPerson(id: a.userId, name: a.shownName, planned: true));
    }
  }
  // 직접 정한 부원은 이미 저장됐다. 부원 목록을 다시 받기 전이어도 표에서 사라지지 않게 한다
  for (final d in state.direct) {
    if (!seen.add(d.userId)) continue;
    groupOf[d.userId] = d.groupId;
    byGroup
        .putIfAbsent(d.groupId, () => [])
        .add(RosterPerson(id: d.userId, name: d.shownName, planned: true));
  }
  final none = <RosterPerson>[
    for (final u in state.unassignedNow)
      if (!seen.contains(u.userId))
        RosterPerson(id: u.userId, name: u.shownName),
  ]..sort(_byName);
  return RosterData(
    columns: [
      for (final g in members.groups)
        _groupColumn(g, byId, groupOf, byGroup[g.id] ?? const []),
      if (none.isNotEmpty)
        RosterColumn(
          key: noGroupKey,
          title: noGroupTitle,
          total: none.length,
          members: none,
        ),
    ],
    totalCount: active.length,
  );
}

/// 부원용 표 (`GET /groups/roster`): 조마다 이름과 직책만 온다. 다른 부원의 id, 학번, 전화번호는 없다.
/// 조원 순서는 서버가 준 가나다순 그대로이고, 조는 조 관리의 표와 같은 순서(요일, 시간)이다
RosterData buildMemberRoster(List<dynamic> json) {
  final groups = {
    for (final raw in json)
      if (raw is Map && raw['groupId'] is int) raw['groupId'] as int: raw,
  };
  final order = sortGroups([
    for (final e in groups.entries)
      MemberGroup(
        id: e.key,
        label: (e.value['label'] ?? '') as String,
        dayOfWeek: (e.value['dayOfWeek'] ?? '') as String,
        timeSlot: (e.value['timeSlot'] ?? '') as String,
      ),
  ]);
  var total = 0;
  final columns = <RosterColumn>[];
  for (final g in order) {
    var leader = const RosterLeader(
      role: '조장',
      set: false,
      unsetText: RosterLeader.notInGroupName,
    );
    var vice = const RosterLeader(
      role: '부조장',
      set: false,
      unsetText: RosterLeader.notInGroupName,
    );
    final members = <RosterPerson>[];
    var count = 0;
    var mine = false;
    for (final raw in (groups[g.id]!['members'] as List? ?? const [])) {
      final m = raw as Map;
      final name = personName(
        (m['name'] ?? '') as String,
        m['distinctName'] as String?,
      );
      final isMe = m['isMe'] == true;
      count++;
      mine = mine || isMe;
      switch (m['position']) {
        case 'LEADER':
          leader = RosterLeader(role: '조장', set: true, name: name, isMe: isMe);
        case 'VICE_LEADER':
          vice = RosterLeader(role: '부조장', set: true, name: name, isMe: isMe);
        default:
          members.add(RosterPerson(name: name, isMe: isMe));
      }
    }
    total += count;
    columns.add(
      RosterColumn(
        key: 'g${g.id}',
        title: g.label,
        total: count,
        members: members,
        leader: leader,
        vice: vice,
        isMine: mine,
      ),
    );
  }
  return RosterData(columns: columns, totalCount: total);
}
