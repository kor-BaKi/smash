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

/// 조장 또는 부조장 칸. 어느 조 소속인지는 표시하지 않고 이름만 보인다
class RosterLeader {
  const RosterLeader({
    required this.role,
    required this.set,
    this.userId,
    this.name,
    this.isMe = false,
  });

  /// '조장' 또는 '부조장'
  final String role;

  /// 지정되어 있는가
  final bool set;
  final int? userId;

  /// 이름을 알 수 없으면 null (지정은 되어 있지만 활동 중인 부원 목록에 없을 때)
  final String? name;

  /// 로그인한 나인가 (부원용 표에서만 쓴다)
  final bool isMe;

  static const unknownName = '이름을 확인할 수 없어요';
  static const unsetName = '미지정';

  String get shownName => set ? (name ?? unknownName) : unsetName;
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
  Map<int, MemberSummary> active,
) => userId == null
    ? RosterLeader(role: role, set: false)
    : RosterLeader(
        role: role,
        set: true,
        userId: userId,
        name: active[userId]?.shownName,
      );

RosterColumn _groupColumn(
  MemberGroup g,
  Map<int, MemberSummary> active,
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
    leader: _leader('조장', g.leaderUserId, active),
    vice: _leader('부조장', g.viceLeaderUserId, active),
  );
}

/// 조 관리용 표: 부원 목록(`membersProvider`)에서 앱이 계산한다. 조 관리 숫자와 같다
RosterData buildManagedRoster(MembersState state) {
  final active = state.activeMembers;
  final byId = {for (final m in active) m.id: m};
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
        _groupColumn(g, byId, byGroup[g.id] ?? const []),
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
      byGroup
          .putIfAbsent(state.currentGroupOf(a), () => [])
          .add(RosterPerson(id: a.userId, name: a.shownName, planned: true));
    }
  }
  // 직접 정한 부원은 이미 저장됐다. 부원 목록을 다시 받기 전이어도 표에서 사라지지 않게 한다
  for (final d in state.direct) {
    if (!seen.add(d.userId)) continue;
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
        _groupColumn(g, byId, byGroup[g.id] ?? const []),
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

/// 부원용 표의 조장 또는 부조장 칸. 서버가 주는 `leader`, `viceLeader`는 어느 조 소속이든 오고, null이면 정하지 않은 것이다.
/// 이 값이 아예 없는 서버(옛 버전)이면 조원 중 그 직책인 사람을 쓴다 (조장이 표에서 사라지지 않게)
RosterLeader _memberLeader(
  String role,
  Map group,
  String key,
  String position,
) {
  final raw = group.containsKey(key)
      ? group[key]
      : (group['members'] as List? ?? const [])
            .where((m) => m is Map && m['position'] == position)
            .firstOrNull;
  if (raw is! Map) return RosterLeader(role: role, set: false);
  return RosterLeader(
    role: role,
    set: true,
    name: personName(
      (raw['name'] ?? '') as String,
      raw['distinctName'] as String?,
    ),
    isMe: raw['isMe'] == true,
  );
}

/// 부원용 표 (`GET /groups/roster`): 조마다 이름과 직책만 온다. 다른 부원의 id, 학번, 전화번호는 없다.
/// 이 조의 조원인 조장과 부조장은 `leader`와 `members`에 모두 온다: 직책(position)을 보고 조원 칸에서 뺀다 (이름으로 비교하지 않는다).
/// 인원에는 그대로 넣는다. 다른 조의 조원인 조장은 그 조에 일반 조원으로 나온다.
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
    final group = groups[g.id]!;
    final members = <RosterPerson>[];
    var count = 0;
    var mine = false;
    for (final raw in (group['members'] as List? ?? const [])) {
      final m = raw as Map;
      final name = personName(
        (m['name'] ?? '') as String,
        m['distinctName'] as String?,
      );
      final isMe = m['isMe'] == true;
      count++;
      mine = mine || isMe;
      if (m['position'] == 'LEADER' || m['position'] == 'VICE_LEADER') continue;
      members.add(RosterPerson(name: name, isMe: isMe));
    }
    total += count;
    columns.add(
      RosterColumn(
        key: 'g${g.id}',
        title: g.label,
        total: count,
        members: members,
        leader: _memberLeader('조장', group, 'leader', 'LEADER'),
        vice: _memberLeader('부조장', group, 'viceLeader', 'VICE_LEADER'),
        isMine: mine,
      ),
    );
  }
  return RosterData(columns: columns, totalCount: total);
}
