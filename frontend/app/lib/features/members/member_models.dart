/// 부원 관리 목록의 한 사람 (`GET /admin/members`의 항목).
///
/// 서버는 가입 전(PENDING)과 불합격(REJECTED) 계정도 함께 준다. 그 사람들은 가입 대기 관리의 몫이라
/// 이 화면은 활동 중(ACTIVE)인 사람만 보여 준다 ([isActive]).
class MemberSummary {
  const MemberSummary({
    required this.id,
    required this.name,
    required this.studentNo,
    required this.status,
    required this.isAdmin,
    this.groupId,
  });

  final int id;
  final String name;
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
  const MemberGroup({required this.id, required this.label});

  final int id;
  final String label;

  static MemberGroup? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    return MemberGroup(id: id, label: (json['label'] ?? '') as String);
  }
}

enum MemberFilterKind { all, admin, unassigned, group }

/// 목록의 필터 칩 하나: 전체, 임원, 미배정, 조 하나
class MemberFilter {
  const MemberFilter._(this.kind, this.groupId);

  const MemberFilter.all() : this._(MemberFilterKind.all, null);
  const MemberFilter.admin() : this._(MemberFilterKind.admin, null);
  const MemberFilter.unassigned() : this._(MemberFilterKind.unassigned, null);
  const MemberFilter.group(int groupId)
    : this._(MemberFilterKind.group, groupId);

  final MemberFilterKind kind;
  final int? groupId;

  bool matches(MemberSummary m) => switch (kind) {
    MemberFilterKind.all => true,
    MemberFilterKind.admin => m.isAdmin,
    MemberFilterKind.unassigned => m.groupId == null,
    MemberFilterKind.group => m.groupId == groupId,
  };

  @override
  bool operator ==(Object other) =>
      other is MemberFilter && other.kind == kind && other.groupId == groupId;

  @override
  int get hashCode => Object.hash(kind, groupId);
}

/// 목록에 보일 사람: 활동 중인 사람 중에서 필터와 검색(이름 또는 학번 부분 일치)을 함께 적용한다.
/// 순서는 받은 그대로이다 (서버가 이름 오름차순으로 준다)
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
          (q.isEmpty || m.name.contains(q) || m.studentNo.contains(q)))
        m,
  ];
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
