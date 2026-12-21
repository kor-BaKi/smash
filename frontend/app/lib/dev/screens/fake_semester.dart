import 'dart:async';

import '../../features/groups/semester_models.dart';
import '../../features/groups/semester_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 새 학기 조 편성 서버. 서버를 건드리지 않고 호출을 기록한다.
/// [error] 값이 있으면 그 호출은 그 오류로 실패한다. [hangSummary]가 true이면 영향 요약이 끝나지 않는다 (불러오는 중 장면)
class FakeSemesterRemote extends SemesterRemote {
  FakeSemesterRemote({
    this.summaryValue = const ResetSummary(
      releasedMemberCount: 120,
      availabilityCount: 300,
      leaderCount: 8,
      viceLeaderCount: 6,
    ),
    this.resetValue = const ResetResult(
      releasedCount: 120,
      availabilityDeletedCount: 300,
      leaderClearedCount: 8,
      viceLeaderClearedCount: 6,
    ),
    this.previewValue,
    this.summaryError,
    this.resetError,
    this.previewError,
    this.confirmError,
    this.assignError,
    this.hangSummary = false,
    this.hangPreview = false,
    this.statusValue,
    this.statusError,
    this.hangStatus = false,
  });

  ResetSummary summaryValue;
  ResetResult resetValue;
  AssignmentPreview? previewValue;
  Object? summaryError;
  Object? resetError;
  Object? previewError;
  Object? confirmError;
  Object? assignError;

  /// 부원마다 다른 오류 (이 부원의 개별 배정만 그 오류로 실패한다. [assignError]보다 먼저 본다)
  final Map<int, Object> assignErrorByUser = {};
  bool hangSummary;
  bool hangPreview;

  /// 가능 요일 제출 현황. [statusError]가 있으면 그 오류로 실패한다 (서버가 아직 배포되지 않은 때의 404 등)
  AvailabilityStatus? statusValue;
  Object? statusError;
  bool hangStatus;

  final List<String> calls = [];

  /// 제출 현황 호출 기록 (다른 호출 순서를 확인하는 테스트가 흔들리지 않게 따로 둔다)
  final List<String> statusCalls = [];
  List<({int userId, int groupId})>? lastPayload;
  String? lastToken;
  List<int>? lastBasedOn;

  @override
  Future<AvailabilityStatus> availabilityStatus() async {
    statusCalls.add('availabilityStatus');
    if (hangStatus) return Completer<AvailabilityStatus>().future;
    if (statusError != null) throw statusError!;
    return statusValue ?? sampleStatus();
  }

  @override
  Future<ResetSummary> summary() async {
    calls.add('summary');
    if (hangSummary) return Completer<ResetSummary>().future;
    if (summaryError != null) throw summaryError!;
    return summaryValue;
  }

  @override
  Future<ResetResult> reset() async {
    calls.add('reset');
    if (resetError != null) throw resetError!;
    return resetValue;
  }

  @override
  Future<AssignmentPreview> preview() async {
    calls.add('preview');
    if (hangPreview) return Completer<AssignmentPreview>().future;
    if (previewError != null) throw previewError!;
    return previewValue!;
  }

  @override
  Future<void> confirm({
    required String previewToken,
    required List<int> basedOnMemberIds,
    required List<({int userId, int groupId})> assignments,
  }) async {
    calls.add('confirm');
    lastToken = previewToken;
    lastBasedOn = basedOnMemberIds;
    lastPayload = assignments;
    if (confirmError != null) throw confirmError!;
  }

  @override
  Future<void> assignMember(int userId, int groupId) async {
    calls.add('assignMember $userId $groupId');
    final own = assignErrorByUser[userId];
    if (own != null) throw own;
    if (assignError != null) throw assignError!;
  }
}

/// 갤러리가 시작 상태를 정해 두려는 새 학기 조 편성 상태 (서버 호출은 진짜와 같은 논리로 [FakeSemesterRemote]를 거친다)
class PresetSemesterNotifier extends SemesterNotifier {
  PresetSemesterNotifier({
    required super.remote,
    required SemesterState initial,
  }) : super(refreshMembers: _ok) {
    state = initial;
  }

  static Future<bool> _ok() async => true;
}

/// 갤러리와 테스트가 같이 쓰는 미리보기 예: 조 3개, 배정 5명(가능한 조가 하나뿐인 부원 포함), 배정 못 함 2명.
/// 조 1에는 이미 3명이 있어서 분포의 기본 인원이 3, 1, 0이다
AssignmentPreview samplePreview() => const AssignmentPreview(
  previewToken: 'token-1',
  basedOnMemberIds: [11, 12, 13, 14, 15, 16, 17],
  assignments: [
    PreviewAssignment(
      userId: 11,
      name: '김서연',
      assignedGroupId: 2,
      availableGroupIds: [1, 2, 3],
    ),
    PreviewAssignment(
      userId: 12,
      name: '강하준',
      assignedGroupId: 3,
      availableGroupIds: [2, 3],
    ),
    PreviewAssignment(
      userId: 13,
      name: '박지후',
      assignedGroupId: 3,
      availableGroupIds: [3],
    ),
    PreviewAssignment(
      userId: 14,
      name: '오서윤',
      assignedGroupId: 2,
      availableGroupIds: [1, 2],
    ),
    PreviewAssignment(
      userId: 15,
      name: '남궁민수아르테미스',
      assignedGroupId: 3,
      availableGroupIds: [1, 3],
    ),
  ],
  unassigned: [
    PreviewUnassigned(userId: 16, name: '이도윤', reason: 'NO_AVAILABILITY'),
    PreviewUnassigned(userId: 17, name: '최하린', reason: 'SOMETHING_NEW'),
  ],
  distribution: [
    PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
    PreviewDistribution(groupId: 2, label: '화 3-5시', count: 3),
    PreviewDistribution(groupId: 3, label: '수 1-3시', count: 3),
  ],
);

/// 갤러리와 테스트가 같이 쓰는 제출 현황 예: 대상 7명 중 5명 제출, 2명 미제출 (미리보기 예의 배정 못 함 2명과 같은 부원)
AvailabilityStatus sampleStatus() => const AvailabilityStatus(
  targetCount: 7,
  submittedCount: 5,
  notSubmittedCount: 2,
  notSubmitted: [
    NotSubmittedMember(userId: 16, name: '이도윤'),
    NotSubmittedMember(userId: 17, name: '최하린'),
  ],
);
