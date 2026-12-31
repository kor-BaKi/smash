import '../../core/format/person_name.dart';

/// 새 학기 초기화를 하면 무엇이 얼마나 바뀌는지 (`GET /admin/semester/reset/summary`)
class ResetSummary {
  const ResetSummary({
    required this.releasedMemberCount,
    required this.availabilityCount,
    required this.leaderCount,
    required this.viceLeaderCount,
  });

  final int releasedMemberCount;
  final int availabilityCount;
  final int leaderCount;
  final int viceLeaderCount;

  /// 지울 것이 하나도 없다
  bool get isEmpty =>
      releasedMemberCount == 0 &&
      availabilityCount == 0 &&
      leaderCount == 0 &&
      viceLeaderCount == 0;

  factory ResetSummary.fromJson(Map<String, dynamic> json) => ResetSummary(
    releasedMemberCount: (json['releasedMemberCount'] ?? 0) as int,
    availabilityCount: (json['availabilityCount'] ?? 0) as int,
    leaderCount: (json['leaderCount'] ?? 0) as int,
    viceLeaderCount: (json['viceLeaderCount'] ?? 0) as int,
  );
}

/// 새 학기 초기화를 실행한 결과 (`POST /admin/semester/reset`). 서버가 알려 준 건수 그대로 보인다.
/// 옛 서버가 건수 필드를 주지 않으면 0이 아니라 모르는 값(null)이다
class ResetResult {
  const ResetResult({
    required this.releasedCount,
    this.availabilityDeletedCount,
    this.leaderClearedCount,
    this.viceLeaderClearedCount,
  });

  final int releasedCount;
  final int? availabilityDeletedCount;
  final int? leaderClearedCount;
  final int? viceLeaderClearedCount;

  factory ResetResult.fromJson(Map<String, dynamic> json) => ResetResult(
    releasedCount: (json['releasedCount'] ?? 0) as int,
    availabilityDeletedCount: json['availabilityDeletedCount'] as int?,
    leaderClearedCount: json['leaderClearedCount'] as int?,
    viceLeaderClearedCount: json['viceLeaderClearedCount'] as int?,
  );
}

/// 아직 가능 요일을 내지 않은 대상 부원 한 명
class NotSubmittedMember {
  const NotSubmittedMember({
    required this.userId,
    required this.name,
    this.distinctName,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
}

/// 가능 요일 제출 현황 (`GET /admin/availability/status`). 대상은 자동 배정 미리보기와 같다
/// (조가 없고, 활동 중이고, 삭제되지 않은 계정. 임원 포함). 서버가 이름 가나다순으로 준 순서를 그대로 쓴다
class AvailabilityStatus {
  const AvailabilityStatus({
    required this.targetCount,
    required this.submittedCount,
    required this.notSubmittedCount,
    required this.notSubmitted,
  });

  final int targetCount;
  final int submittedCount;
  final int notSubmittedCount;
  final List<NotSubmittedMember> notSubmitted;

  factory AvailabilityStatus.fromJson(Map<String, dynamic> json) {
    final list = [
      for (final e in (json['notSubmitted'] as List? ?? const []))
        if (e is Map && e['userId'] is int)
          NotSubmittedMember(
            userId: e['userId'] as int,
            name: (e['name'] ?? '') as String,
            distinctName: e['distinctName'] as String?,
          ),
    ];
    return AvailabilityStatus(
      targetCount: (json['targetCount'] ?? 0) as int,
      submittedCount: (json['submittedCount'] ?? 0) as int,
      notSubmittedCount: (json['notSubmittedCount'] ?? list.length) as int,
      notSubmitted: list,
    );
  }
}

class PreviewAssignment {
  const PreviewAssignment({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.assignedGroupId,
    required this.availableGroupIds,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);

  /// 서버가 처음 정한 조
  final int assignedGroupId;

  /// 그 부원이 가능하다고 낸 조들 (바꿀 수 있는 선택지)
  final List<int> availableGroupIds;
}

class PreviewUnassigned {
  const PreviewUnassigned({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.reason,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final String reason;

  /// 서버가 주는 사유 코드를 앱의 해요체 문구로 (모르는 사유는 일반 문구)
  String get reasonText =>
      reason == 'NO_AVAILABILITY' ? '가능 요일을 내지 않았어요' : '자동 배정을 할 수 없어요';
}

class PreviewDistribution {
  const PreviewDistribution({
    required this.groupId,
    required this.label,
    required this.count,
  });

  final int groupId;
  final String label;
  final int count;
}

/// 자동 배정 미리보기 (`POST /admin/assignment/preview`). 서버는 아무것도 저장하지 않는다
class AssignmentPreview {
  const AssignmentPreview({
    required this.previewToken,
    required this.basedOnMemberIds,
    required this.assignments,
    required this.unassigned,
    required this.distribution,
  });

  final String previewToken;
  final List<int> basedOnMemberIds;
  final List<PreviewAssignment> assignments;
  final List<PreviewUnassigned> unassigned;

  /// 조별 인원: 이미 조가 있는 활동 중 부원과 이번 배정을 합친 값
  final List<PreviewDistribution> distribution;

  /// 자동 배정 대상 전체 (배정 + 배정 못 함)
  int get targetCount => assignments.length + unassigned.length;

  factory AssignmentPreview.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) => [
      for (final e in (json[key] as List? ?? const []))
        (e as Map).cast<String, dynamic>(),
    ];
    return AssignmentPreview(
      previewToken: (json['previewToken'] ?? '') as String,
      basedOnMemberIds: [
        for (final e in (json['basedOnMemberIds'] as List? ?? const []))
          e as int,
      ],
      assignments: [
        for (final a in list('assignments'))
          PreviewAssignment(
            userId: a['userId'] as int,
            name: (a['name'] ?? '') as String,
            distinctName: a['distinctName'] as String?,
            assignedGroupId: a['assignedGroupId'] as int,
            availableGroupIds: [
              for (final g in (a['availableGroupIds'] as List? ?? const []))
                g as int,
            ],
          ),
      ],
      unassigned: [
        for (final u in list('unassigned'))
          PreviewUnassigned(
            userId: u['userId'] as int,
            name: (u['name'] ?? '') as String,
            distinctName: u['distinctName'] as String?,
            reason: (u['reason'] ?? '') as String,
          ),
      ],
      distribution: [
        for (final d in list('groupDistribution'))
          PreviewDistribution(
            groupId: d['groupId'] as int,
            label: (d['label'] ?? '') as String,
            count: (d['count'] ?? 0) as int,
          ),
      ],
    );
  }
}
