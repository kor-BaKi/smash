import '../../core/format/person_name.dart';

/// 지원서 상태 (서버 값 PENDING / ACCEPTED / REJECTED)
enum ApplicationStatus {
  pending('PENDING', '처리 대기'),
  accepted('ACCEPTED', '합격'),
  rejected('REJECTED', '불합격');

  const ApplicationStatus(this.serverName, this.label);

  final String serverName;
  final String label;

  /// 서버가 모르는 새 상태를 주면 null이다 (그 지원서는 건너뛴다)
  static ApplicationStatus? fromServer(Object? name) {
    for (final s in values) {
      if (s.serverName == name) return s;
    }
    return null;
  }
}

class ApplicationAnswerItem {
  const ApplicationAnswerItem({
    required this.questionId,
    required this.question,
    required this.answer,
  });

  final int questionId;
  final String question;
  final String answer;
}

class ApplicationMemoItem {
  const ApplicationMemoItem({
    required this.id,
    required this.adminName,
    this.adminDistinctName,
    required this.content,
    required this.createdAt,
  });

  final int id;
  final String adminName;

  /// 메모를 쓴 임원의 구분 이름 (없으면 null)
  final String? adminDistinctName;

  String get writerName => personName(adminName, adminDistinctName);
  final String content;

  /// 서버가 준 "2026-12-10T15:00" 모양 그대로
  final String createdAt;
}

/// 지원서 한 건 (`GET /admin/applications`의 항목, `GET /admin/applications/{id}`).
/// [alreadyMember]는 같은 학번의 계정(가입 전, 거절 포함)이 이미 있다는 뜻이다. 이미 합격한 지원서도 true이다
class ApplicationRecord {
  const ApplicationRecord({
    required this.id,
    required this.name,
    required this.studentNo,
    required this.department,
    required this.phone,
    required this.availabilities,
    required this.status,
    required this.createdAt,
    this.memo,
    this.alreadyMember = false,
    this.answers = const [],
    this.memos = const [],
  });

  final int id;
  final String name;
  final String studentNo;
  final String department;
  final String phone;

  /// "MON:SLOT_13_15,THU:SLOT_15_17"
  final String availabilities;
  final ApplicationStatus status;
  final String createdAt;

  /// 예전 단일 메모 (임원이 쓴 메모 목록과 다르다). 비어 있을 수 있다
  final String? memo;
  final bool alreadyMember;
  final List<ApplicationAnswerItem> answers;
  final List<ApplicationMemoItem> memos;

  bool get isPending => status == ApplicationStatus.pending;

  /// 처리 대기이고 이미 부원이라 합격시킬 수 없다
  bool get blockedByMember => isPending && alreadyMember;

  /// 모르는 상태이면 null
  static ApplicationRecord? tryFromJson(Map<String, dynamic> json) {
    final status = ApplicationStatus.fromServer(json['status']);
    if (status == null) return null;
    return ApplicationRecord(
      id: json['id'] as int,
      name: (json['name'] ?? '') as String,
      studentNo: (json['studentNo'] ?? '') as String,
      department: (json['department'] ?? '') as String,
      phone: (json['phone'] ?? '') as String,
      availabilities: (json['availabilities'] ?? '') as String,
      status: status,
      createdAt: (json['createdAt'] ?? '') as String,
      memo: json['memo'] as String?,
      // 이전 서버는 이 필드가 없다 (없으면 모른다고 보고 false)
      alreadyMember: (json['alreadyMember'] ?? false) as bool,
      answers: [
        for (final a in (json['answers'] as List?) ?? const [])
          ApplicationAnswerItem(
            questionId: a['questionId'] as int,
            question: (a['questionContent'] ?? '') as String,
            answer: (a['answer'] ?? '') as String,
          ),
      ],
      memos: [
        for (final m in (json['memos'] as List?) ?? const [])
          ApplicationMemoItem(
            id: m['id'] as int,
            adminName: (m['adminName'] ?? '') as String,
            adminDistinctName: m['adminDistinctName'] as String?,
            content: (m['content'] ?? '') as String,
            createdAt: (m['createdAt'] ?? '') as String,
          ),
      ],
    );
  }

  /// "월 1-3시, 목 3-5시" (서버가 모르는 값이면 그 조각은 빼고, 하나도 없으면 "없음")
  String get availabilityText {
    const days = {'MON': '월', 'TUE': '화', 'WED': '수', 'THU': '목', 'FRI': '금'};
    const slots = {'SLOT_13_15': '1-3시', 'SLOT_15_17': '3-5시'};
    final parts = <String>[];
    for (final pair in availabilities.split(',')) {
      final p = pair.split(':');
      if (p.length != 2) continue;
      final d = days[p[0]];
      final s = slots[p[1]];
      if (d != null && s != null) parts.add('$d $s');
    }
    return parts.isEmpty ? '없음' : parts.join(', ');
  }

  /// "12월 10일" (모르는 모양이면 빈 글자)
  String get appliedDateText => _dateText(createdAt, withYear: false);

  /// "2026년 12월 10일"
  String get appliedDateFullText => _dateText(createdAt, withYear: true);
}

String _dateText(String iso, {required bool withYear}) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(iso);
  if (m == null) return '';
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  return withYear ? '${m.group(1)}년 $month월 $day일' : '$month월 $day일';
}

/// 전체 합격 응답 (`PATCH /admin/applications/accept-all`). 이전 서버는 accepted와 skipped만 준다
class AcceptAllResult {
  const AcceptAllResult({
    required this.accepted,
    required this.skipped,
    required this.skippedAlreadyMember,
    this.skippedAnonymized = 0,
    this.skippedApplicationIds = const [],
  });

  final int accepted;

  /// 건너뛴 전체 수. 서버가 skippedAlreadyMember와 skippedAnonymized를 주면 둘의 합이다
  final int skipped;

  /// 이미 부원이라 건너뛴 수 (서버가 이 값을 주지 않는 이전 서버는 skipped와 같게 본다)
  final int skippedAlreadyMember;

  /// 탈퇴한 지원자의 익명화된 지원서라 건너뛴 수 (이전 서버는 이 필드가 없어서 0이다)
  final int skippedAnonymized;
  final List<int> skippedApplicationIds;

  factory AcceptAllResult.fromJson(Map<String, dynamic> json) {
    final skipped = (json['skipped'] ?? 0) as int;
    return AcceptAllResult(
      accepted: (json['accepted'] ?? 0) as int,
      skipped: skipped,
      skippedAlreadyMember: (json['skippedAlreadyMember'] ?? skipped) as int,
      skippedAnonymized: json['skippedAnonymized'] is int
          ? json['skippedAnonymized'] as int
          : 0,
      skippedApplicationIds: [
        for (final id in (json['skippedApplicationIds'] as List?) ?? const [])
          id as int,
      ],
    );
  }
}

/// 전체 합격을 누르기 전에 서버 목록으로 미리 센 값: 처리 대기 지원서 중 합격할 수 있는 수와 이미 부원이라 건너뛸 수
class AcceptAllPreview {
  const AcceptAllPreview({required this.willAccept, required this.willSkip});

  factory AcceptAllPreview.of(List<ApplicationRecord> items) {
    var accept = 0;
    var skip = 0;
    for (final a in items) {
      if (!a.isPending) continue;
      if (a.alreadyMember) {
        skip++;
      } else {
        accept++;
      }
    }
    return AcceptAllPreview(willAccept: accept, willSkip: skip);
  }

  final int willAccept;
  final int willSkip;

  int get pending => willAccept + willSkip;
  bool get canRun => willAccept > 0;
}
