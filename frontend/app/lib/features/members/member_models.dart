import '../../core/format/person_name.dart';

/// 부원 관리 목록의 한 사람 (`GET /admin/members`의 항목).
///
/// 서버는 가입 전(PENDING)과 불합격(REJECTED) 계정도 함께 준다. 그 사람들은 가입 대기 관리의 몫이라
/// 이 화면은 활동 중(ACTIVE)인 사람만 보여 준다 ([isActive]).
class MemberSummary {
  const MemberSummary({
    required this.id,
    required this.name,
    this.distinctName,
    this.hasSameName = false,
    required this.studentNo,
    required this.status,
    required this.isAdmin,
    this.groupId,
  });

  final int id;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  /// 활동 중인 부원 중 이름이 같은 사람이 있는가 (서버가 센다)
  final bool hasSameName;

  String get shownName => personName(name, distinctName);

  /// 이름이 같은 사람이 있는데 구분 이름을 정하지 않았다
  bool get needsDistinctName => hasSameName && (distinctName ?? '').isEmpty;
  final String studentNo;

  /// 서버가 준 상태 글자 그대로 (ACTIVE, PENDING, REJECTED, 그 밖의 모르는 값)
  final String status;
  final bool isAdmin;
  final int? groupId;

  bool get isActive => status == MemberStatus.active;

  /// 서버가 약속한 상태 세 가지 중 하나인가. 아니면 새로 생긴 상태라 이 화면이 어떻게 다룰지 정해지지 않았다
  bool get hasKnownStatus => MemberStatus.known.contains(status);

  static MemberSummary? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    return MemberSummary(
      id: id,
      name: (json['name'] ?? '') as String,
      distinctName: json['distinctName'] as String?,
      hasSameName: json['hasSameName'] == true,
      studentNo: (json['studentNo'] ?? '') as String,
      status: (json['status'] ?? '') as String,
      isAdmin: json['role'] == 'ADMIN',
      groupId: json['groupId'] as int?,
    );
  }
}

class MemberStatus {
  const MemberStatus._();

  static const active = 'ACTIVE';
  static const pending = 'PENDING';
  static const rejected = 'REJECTED';
  static const known = {active, pending, rejected};
}

/// 조 한 개 (`GET /groups`의 항목 중 이 화면이 쓰는 값)
class MemberGroup {
  const MemberGroup({
    required this.id,
    required this.label,
    this.dayOfWeek = '',
    this.timeSlot = '',
    this.leaderUserId,
    this.viceLeaderUserId,
  });

  final int id;
  final String label;

  /// 조장과 부조장의 사용자 번호 (없으면 null). 조 관리가 쓴다
  final int? leaderUserId;
  final int? viceLeaderUserId;

  /// 서버가 준 요일 글자 (MON, TUE, ...). 모르면 빈 글자
  final String dayOfWeek;

  /// 서버가 준 시간대 글자 (SLOT_13_15 같은 모양). 모르면 빈 글자
  final String timeSlot;

  static MemberGroup? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    return MemberGroup(
      id: id,
      label: (json['label'] ?? '') as String,
      dayOfWeek: (json['dayOfWeek'] ?? '') as String,
      timeSlot: (json['timeSlot'] ?? '') as String,
      leaderUserId: json['leaderUserId'] as int?,
      viceLeaderUserId: json['viceLeaderUserId'] as int?,
    );
  }
}

const _dayOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
final RegExp _firstNumber = RegExp(r'\d+');

int _dayRank(String day) {
  final key = day.toUpperCase();
  for (var i = 0; i < _dayOrder.length; i++) {
    if (key.startsWith(_dayOrder[i])) return i;
  }
  return _dayOrder.length;
}

int _timeRank(String slot) {
  final m = _firstNumber.firstMatch(slot);
  return m == null ? 1 << 30 : int.parse(m.group(0)!);
}

/// 조를 요일(월→일), 같은 요일은 시간 순서로 놓는다. 요일이나 시간을 모르는 조는 뒤로 가고, 서로 같으면 받은 순서를 지킨다
List<MemberGroup> sortGroups(List<MemberGroup> groups) {
  final indexed = [for (var i = 0; i < groups.length; i++) (i, groups[i])];
  indexed.sort((a, b) {
    final day = _dayRank(a.$2.dayOfWeek).compareTo(_dayRank(b.$2.dayOfWeek));
    if (day != 0) return day;
    final time = _timeRank(a.$2.timeSlot).compareTo(_timeRank(b.$2.timeSlot));
    if (time != 0) return time;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// 부원 정렬: 이름 오름차순(한글은 가나다, 영문은 대소문자 구분 없이), 이름이 같으면 학번 오름차순.
/// 서버가 주는 순서에 기대지 않는다
int compareMembers(MemberSummary a, MemberSummary b) {
  final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  if (name != 0) return name;
  final no = a.studentNo.compareTo(b.studentNo);
  if (no != 0) return no;
  return a.id.compareTo(b.id);
}

enum MemberFilterKind { all, admin, unassigned, group, sameName }

/// 목록의 필터 칩 하나: 전체, 임원, 미배정, 조 하나, 구분 이름을 정해야 하는 부원
class MemberFilter {
  const MemberFilter._(this.kind, this.groupId);

  const MemberFilter.all() : this._(MemberFilterKind.all, null);
  const MemberFilter.admin() : this._(MemberFilterKind.admin, null);
  const MemberFilter.unassigned() : this._(MemberFilterKind.unassigned, null);
  const MemberFilter.sameName() : this._(MemberFilterKind.sameName, null);
  const MemberFilter.group(int groupId)
    : this._(MemberFilterKind.group, groupId);

  final MemberFilterKind kind;
  final int? groupId;

  bool matches(MemberSummary m) => switch (kind) {
    MemberFilterKind.all => true,
    MemberFilterKind.admin => m.isAdmin,
    MemberFilterKind.unassigned => m.groupId == null,
    MemberFilterKind.group => m.groupId == groupId,
    MemberFilterKind.sameName => m.needsDistinctName,
  };

  @override
  bool operator ==(Object other) =>
      other is MemberFilter && other.kind == kind && other.groupId == groupId;

  @override
  int get hashCode => Object.hash(kind, groupId);
}

/// 목록에 보일 사람: 활동 중인 사람 중에서 필터와 검색(이름 또는 학번 부분 일치)을 함께 적용하고 [compareMembers] 순서로 놓는다
List<MemberSummary> filterMembers(
  List<MemberSummary> members, {
  String query = '',
  MemberFilter filter = const MemberFilter.all(),
}) {
  final q = query.trim();
  return [
    for (final m in members)
      if (m.isActive &&
          filter.matches(m) &&
          (q.isEmpty || m.shownName.contains(q) || m.studentNo.contains(q)))
        m,
  ]..sort(compareMembers);
}

/// 부원 상세의 개인 메모 한 개 (이 임원이 쓴 것만 온다)
class MemberNote {
  const MemberNote({
    required this.id,
    required this.content,
    required this.createdAt,
  });

  final int id;
  final String content;

  /// 서버가 준 "yyyy-MM-ddTHH:mm" 글자
  final String createdAt;

  /// 화면에 보일 작성 시각 ("2026-12-17 14:30")
  String get createdLabel => createdAt.replaceFirst('T', ' ');

  static MemberNote? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    return MemberNote(
      id: id,
      content: (json['content'] ?? '') as String,
      createdAt: (json['createdAt'] ?? '') as String,
    );
  }
}

/// 부원 한 명의 자세한 정보 (`GET /admin/members/{id}`)
class MemberDetail {
  const MemberDetail({
    required this.id,
    required this.name,
    this.distinctName,
    this.savedDistinctName,
    this.hasSameName = false,
    required this.studentNo,
    required this.isAdmin,
    required this.status,
    this.department,
    this.phone,
    this.groupId,
    this.groupLabel,
    this.notes = const [],
  });

  final int id;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  /// 임원이 정해 둔 구분 이름. 지금 이름이 같은 부원이 없으면 [distinctName]은 null이어도 이것은 남아 있다
  final String? savedDistinctName;

  /// 활동 중인 부원 중 이름이 같은 사람이 있는가 (서버가 센다)
  final bool hasSameName;

  String get shownName => personName(name, distinctName);

  /// 구분 이름을 정하거나 고칠 수 있는 부원인가: 이름이 같은 사람이 있거나, 이미 정한 구분 이름이 있다
  bool get canEditDistinctName => hasSameName || savedDistinctName != null;
  final String studentNo;
  final bool isAdmin;
  final String status;
  final String? department;
  final String? phone;
  final int? groupId;
  final String? groupLabel;
  final List<MemberNote> notes;

  /// 비어 있는 값은 "등록되지 않았어요"로 보이게 null로 본다
  String? get departmentOrNull => _blankToNull(department);
  String? get phoneOrNull => _blankToNull(phone);

  static String? _blankToNull(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static MemberDetail? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    final notes = json['notes'];
    return MemberDetail(
      id: id,
      name: (json['name'] ?? '') as String,
      distinctName: _blankToNull(json['distinctName'] as String?),
      savedDistinctName: _blankToNull(json['savedDistinctName'] as String?),
      hasSameName: json['hasSameName'] == true,
      studentNo: (json['studentNo'] ?? '') as String,
      isAdmin: json['role'] == 'ADMIN',
      status: (json['status'] ?? '') as String,
      department: json['department'] as String?,
      phone: json['phone'] as String?,
      groupId: json['groupId'] as int?,
      groupLabel: json['groupLabel'] as String?,
      notes: [
        if (notes is List)
          for (final n in notes)
            if (n is Map<String, dynamic>) ?MemberNote.tryFromJson(n),
      ],
    );
  }
}
