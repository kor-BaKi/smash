import '../members/member_models.dart';
import '../members/members_provider.dart';

/// 조 한 개를 만들 때 고르는 요일과 시간대 (서버 값 그대로)
class GroupSlot {
  const GroupSlot(this.dayOfWeek, this.timeSlot);

  final String dayOfWeek;
  final String timeSlot;

  @override
  bool operator ==(Object other) =>
      other is GroupSlot &&
      other.dayOfWeek == dayOfWeek &&
      other.timeSlot == timeSlot;

  @override
  int get hashCode => Object.hash(dayOfWeek, timeSlot);
}

/// 서버가 정한 요일(월~금)과 시간대(1-3시, 3-5시). 서버에 조 수정/삭제가 없어서 조는 이 열 가지 조합 안에서만 만들 수 있다
class GroupChoices {
  const GroupChoices._();

  static const days = [
    ('MON', '월'),
    ('TUE', '화'),
    ('WED', '수'),
    ('THU', '목'),
    ('FRI', '금'),
  ];
  static const slots = [('SLOT_13_15', '1-3시'), ('SLOT_15_17', '3-5시')];

  static List<GroupSlot> get all => [
    for (final d in days)
      for (final s in slots) GroupSlot(d.$1, s.$1),
  ];

  static String labelOf(GroupSlot slot) =>
      '${days.firstWhere((d) => d.$1 == slot.dayOfWeek, orElse: () => (slot.dayOfWeek, slot.dayOfWeek)).$2} '
      '${slots.firstWhere((s) => s.$1 == slot.timeSlot, orElse: () => (slot.timeSlot, slot.timeSlot)).$2}';
}

/// 조 한 개와 그 조원(활동 중인 부원, 가나다순), 조장과 부조장 이름
class GroupSummary {
  const GroupSummary({
    required this.group,
    required this.members,
    this.leaderName,
    this.viceLeaderName,
  });

  final MemberGroup group;
  final List<MemberSummary> members;
  final String? leaderName;
  final String? viceLeaderName;

  int get count => members.length;
  bool get hasLeader => group.leaderUserId != null;
  bool get hasViceLeader => group.viceLeaderUserId != null;
}

/// 조 관리 화면이 보는 값. 부원 목록(`membersProvider`)에서 앱이 계산한다 — 부원 목록과 숫자가 항상 같다.
/// 서버의 `memberCount`는 가입 전 계정이 섞일 수 있어서 쓰지 않는다
class GroupsView {
  const GroupsView({
    required this.groups,
    required this.activeCount,
    required this.assignedCount,
    required this.unassignedCount,
    required this.admins,
  });

  final List<GroupSummary> groups;

  /// 활동 중인 부원 수
  final int activeCount;

  /// 활동 중인 부원 중 조가 있는 사람
  final int assignedCount;
  final int unassignedCount;

  /// 활동 중인 임원 (조장/부조장 후보), 가나다순
  final List<MemberSummary> admins;

  GroupSummary? summaryOf(int groupId) {
    for (final g in groups) {
      if (g.group.id == groupId) return g;
    }
    return null;
  }
}

GroupsView buildGroupsView(MembersState state) {
  final active = state.activeMembers; // 이미 가나다순
  final byId = {for (final m in active) m.id: m};
  final byGroup = <int, List<MemberSummary>>{};
  var assigned = 0;
  for (final m in active) {
    final gid = m.groupId;
    if (gid == null) continue;
    assigned++;
    byGroup.putIfAbsent(gid, () => []).add(m);
  }
  return GroupsView(
    groups: [
      for (final g in state.groups)
        GroupSummary(
          group: g,
          members: byGroup[g.id] ?? const [],
          leaderName: byId[g.leaderUserId]?.shownName,
          viceLeaderName: byId[g.viceLeaderUserId]?.shownName,
        ),
    ],
    activeCount: active.length,
    assignedCount: assigned,
    unassignedCount: active.length - assigned,
    admins: [
      for (final m in active)
        if (m.isAdmin) m,
    ],
  );
}
