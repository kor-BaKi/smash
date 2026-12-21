import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/assignment_api.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'semester_models.dart';

/// 새 학기 조 편성이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class SemesterRemote {
  const SemesterRemote();

  Future<ResetSummary> summary();
  Future<ResetResult> reset();
  Future<AssignmentPreview> preview();
  Future<void> confirm({
    required String previewToken,
    required List<int> basedOnMemberIds,
    required List<({int userId, int groupId})> assignments,
  });
  Future<void> assignMember(int userId, int groupId);
}

class ApiSemesterRemote extends SemesterRemote {
  const ApiSemesterRemote();

  @override
  Future<ResetSummary> summary() async =>
      ResetSummary.fromJson(await AssignmentApi.resetSummary());

  @override
  Future<ResetResult> reset() async =>
      ResetResult.fromJson(await AssignmentApi.resetSemester());

  @override
  Future<AssignmentPreview> preview() async =>
      AssignmentPreview.fromJson(await AssignmentApi.preview());

  @override
  Future<void> confirm({
    required String previewToken,
    required List<int> basedOnMemberIds,
    required List<({int userId, int groupId})> assignments,
  }) => AssignmentApi.confirm(
    previewToken: previewToken,
    basedOnMemberIds: basedOnMemberIds,
    assignments: [
      for (final a in assignments) {'userId': a.userId, 'groupId': a.groupId},
    ],
  );

  @override
  Future<void> assignMember(int userId, int groupId) =>
      AssignmentApi.assignMember(userId, groupId);
}

final semesterRemoteProvider = Provider<SemesterRemote>(
  (ref) => const ApiSemesterRemote(),
);

enum LoadPhase { idle, loading, ready, failed }

/// 미리보기 중에 "조 정하기"로 바로 저장한 부원 (확정 요청에서는 빠진다)
class DirectAssignment {
  const DirectAssignment({
    required this.userId,
    required this.name,
    required this.groupId,
  });

  final int userId;
  final String name;
  final int groupId;
}

/// 새 학기 초기화 실행 한 번의 결과
class ResetOutcome {
  const ResetOutcome.done(ResetResult this.result) : error = null;
  const ResetOutcome.failed(GroupErrorKind this.error) : result = null;

  final ResetResult? result;
  final GroupErrorKind? error;
  bool get ok => result != null;
}

class SemesterState {
  const SemesterState({
    this.summaryPhase = LoadPhase.idle,
    this.summary,
    this.lastReset,
    this.resetting = false,
    this.previewPhase = LoadPhase.idle,
    this.preview,
    this.edits = const {},
    this.confirming = false,
    this.confirmError,
    this.confirmedCount,
    this.leftover = const [],
    this.manualBusy = const {},
    this.direct = const [],
    this.manualError,
  });

  final LoadPhase summaryPhase;
  final ResetSummary? summary;

  /// 방금 한 초기화의 결과 (서버가 알려 준 건수)
  final ResetResult? lastReset;
  final bool resetting;

  final LoadPhase previewPhase;
  final AssignmentPreview? preview;

  /// 미리보기에서 바꾼 조: 부원 번호 → 바꾼 조 번호 (서버가 정한 조와 같아지면 지운다)
  final Map<int, int> edits;
  final bool confirming;

  /// 마지막 확정이 실패한 이유 (성공하거나 새 미리보기를 만들면 지운다)
  final GroupErrorKind? confirmError;

  /// 확정에 성공했으면 저장된 인원 수 (완료 화면)
  final int? confirmedCount;

  /// 확정한 뒤에도 조가 없는 부원 (직접 정하기)
  final List<PreviewUnassigned> leftover;
  final Set<int> manualBusy;

  /// 확정 전에 직접 정해서 이미 저장된 부원 (미리보기를 새로 만들면 비운다. 저장은 그대로 남는다)
  final List<DirectAssignment> direct;

  /// 마지막 직접 배정이 실패한 이유 (다음 직접 배정이나 새 미리보기에서 지운다)
  final GroupErrorKind? manualError;

  bool get confirmed => confirmedCount != null;

  Set<int> get directIds => {for (final d in direct) d.userId};

  /// 확정 요청의 basedOnMemberIds: 서버가 지금 보는 미배정 대상에서 직접 정한 부원은 빠졌다
  List<int> get basedOnIds {
    final p = preview;
    if (p == null) return const [];
    final skip = directIds;
    return [
      for (final id in p.basedOnMemberIds)
        if (!skip.contains(id)) id,
    ];
  }

  /// 아직 조가 없는 부원 (직접 정한 부원은 뺀다)
  List<PreviewUnassigned> get unassignedNow {
    final p = preview;
    if (p == null) return const [];
    final skip = directIds;
    return [
      for (final u in p.unassigned)
        if (!skip.contains(u.userId)) u,
    ];
  }

  /// 부원이 지금 가리키는 조 (바꾸지 않았으면 서버가 정한 조)
  int currentGroupOf(PreviewAssignment a) =>
      edits[a.userId] ?? a.assignedGroupId;

  int get changedCount => edits.length;

  /// 조별 인원 (바꾼 것을 반영해서 앱에서 다시 센다)
  List<PreviewDistribution> get distribution {
    final p = preview;
    if (p == null) return const [];
    final delta = <int, int>{};
    for (final a in p.assignments) {
      final now = currentGroupOf(a);
      if (now != a.assignedGroupId) {
        delta[a.assignedGroupId] = (delta[a.assignedGroupId] ?? 0) - 1;
        delta[now] = (delta[now] ?? 0) + 1;
      }
    }
    for (final d in direct) {
      delta[d.groupId] = (delta[d.groupId] ?? 0) + 1;
    }
    return [
      for (final d in p.distribution)
        PreviewDistribution(
          groupId: d.groupId,
          label: d.label,
          count: d.count + (delta[d.groupId] ?? 0),
        ),
    ];
  }

  SemesterState copyWith({
    LoadPhase? summaryPhase,
    ResetSummary? summary,
    ResetResult? lastReset,
    bool clearLastReset = false,
    bool? resetting,
    LoadPhase? previewPhase,
    AssignmentPreview? preview,
    bool clearPreview = false,
    Map<int, int>? edits,
    bool? confirming,
    GroupErrorKind? confirmError,
    bool clearConfirmError = false,
    int? confirmedCount,
    bool clearConfirmed = false,
    List<PreviewUnassigned>? leftover,
    Set<int>? manualBusy,
    List<DirectAssignment>? direct,
    GroupErrorKind? manualError,
    bool clearManualError = false,
  }) => SemesterState(
    summaryPhase: summaryPhase ?? this.summaryPhase,
    summary: summary ?? this.summary,
    lastReset: clearLastReset ? null : (lastReset ?? this.lastReset),
    resetting: resetting ?? this.resetting,
    previewPhase: previewPhase ?? this.previewPhase,
    preview: clearPreview ? null : (preview ?? this.preview),
    edits: edits ?? this.edits,
    confirming: confirming ?? this.confirming,
    confirmError: clearConfirmError
        ? null
        : (confirmError ?? this.confirmError),
    confirmedCount: clearConfirmed
        ? null
        : (confirmedCount ?? this.confirmedCount),
    leftover: leftover ?? this.leftover,
    manualBusy: manualBusy ?? this.manualBusy,
    direct: direct ?? this.direct,
    manualError: clearManualError ? null : (manualError ?? this.manualError),
  );
}

/// 새 학기 조 편성: 지난 학기 정리(영향 요약, 초기화), 자동 배정(미리보기, 바꾸기, 확정), 확정 뒤 직접 정하기.
/// 쓰기(초기화, 확정, 직접 정하기)가 끝나면 성공하든 실패하든 부원과 조를 서버에서 다시 받는다
class SemesterNotifier extends StateNotifier<SemesterState> {
  SemesterNotifier({
    required this.remote,
    required this.refreshMembers,
    this.groupOf,
  }) : super(const SemesterState());

  final SemesterRemote remote;
  final Future<bool> Function() refreshMembers;

  /// 서버에서 다시 받은 부원 목록에서 그 부원의 조 번호 (직접 배정의 결과를 알 수 없을 때 확인에 쓴다)
  final int? Function(int userId)? groupOf;

  Future<void> loadSummary() async {
    state = state.copyWith(summaryPhase: LoadPhase.loading);
    try {
      final s = await remote.summary();
      state = state.copyWith(summaryPhase: LoadPhase.ready, summary: s);
    } catch (_) {
      state = state.copyWith(summaryPhase: LoadPhase.failed);
    }
  }

  /// 새 학기 초기화 실행 (되돌릴 수 없다. 확인은 부르는 쪽이 먼저 받는다)
  Future<ResetOutcome> reset() async {
    if (state.resetting) {
      return const ResetOutcome.failed(GroupErrorKind.failed);
    }
    state = state.copyWith(resetting: true);
    ResetResult? result;
    Object? error;
    try {
      result = await remote.reset();
    } catch (e) {
      error = e;
    }
    await refreshMembers();
    if (result != null) {
      // 조 배정이 모두 풀렸으니 보고 있던 미리보기와 영향 요약은 더 이상 맞지 않는다
      state = state.copyWith(
        resetting: false,
        lastReset: result,
        clearPreview: true,
        previewPhase: LoadPhase.idle,
        edits: const {},
        clearConfirmError: true,
        clearConfirmed: true,
        leftover: const [],
        direct: const [],
        clearManualError: true,
        summaryPhase: LoadPhase.idle,
      );
      return ResetOutcome.done(result);
    }
    state = state.copyWith(resetting: false);
    await loadSummary();
    return ResetOutcome.failed(groupErrorKindOf(error));
  }

  Future<void> loadPreview() async {
    state = state.copyWith(
      previewPhase: LoadPhase.loading,
      clearPreview: true,
      edits: const {},
      clearConfirmError: true,
      clearConfirmed: true,
      leftover: const [],
      direct: const [],
      clearManualError: true,
    );
    try {
      final p = await remote.preview();
      state = state.copyWith(previewPhase: LoadPhase.ready, preview: p);
    } catch (_) {
      state = state.copyWith(previewPhase: LoadPhase.failed);
    }
  }

  /// 미리보기에서 한 부원의 조를 바꾼다 (그 부원이 가능하다고 낸 조 안에서만)
  void changeGroup(int userId, int groupId) {
    final p = state.preview;
    if (p == null || state.confirming || state.confirmed) return;
    PreviewAssignment? a;
    for (final x in p.assignments) {
      if (x.userId == userId) {
        a = x;
      }
    }
    if (a == null || !a.availableGroupIds.contains(groupId)) return;
    final edits = {...state.edits};
    if (groupId == a.assignedGroupId) {
      edits.remove(userId);
    } else {
      edits[userId] = groupId;
    }
    state = state.copyWith(edits: edits, clearConfirmError: true);
  }

  /// 확정에 보낼 배정: 미리보기의 모든 배정에 바꾼 조를 반영한 값
  List<({int userId, int groupId})> get payload {
    final p = state.preview;
    if (p == null) return const [];
    return [
      for (final a in p.assignments)
        (userId: a.userId, groupId: state.currentGroupOf(a)),
    ];
  }

  /// 배정 확정. 성공하면 null, 실패하면 이유를 돌려준다 (되돌릴 수 없다. 확인은 부르는 쪽이 먼저 받는다)
  Future<GroupErrorKind?> confirm() async {
    final p = state.preview;
    if (p == null || state.confirming || state.confirmed) {
      return GroupErrorKind.failed;
    }
    state = state.copyWith(confirming: true, clearConfirmError: true);
    Object? error;
    try {
      await remote.confirm(
        previewToken: p.previewToken,
        basedOnMemberIds: state.basedOnIds,
        assignments: payload,
      );
    } catch (e) {
      error = e;
    }
    await refreshMembers();
    if (error == null) {
      state = state.copyWith(
        confirming: false,
        confirmedCount: p.assignments.length,
        leftover: state.unassignedNow,
      );
      return null;
    }
    final kind = groupErrorKindOf(error);
    state = state.copyWith(confirming: false, confirmError: kind);
    return kind;
  }

  /// 조가 없는 부원을 한 명씩 직접 정한다 (확정 전후 모두 가능, 즉시 저장). 성공하면 null.
  /// 확정 전이면 그 부원을 확정 요청에서 뺀다 (서버가 지금 보는 미배정 대상과 맞추기 위해).
  /// 결과를 알 수 없는 오류이면 서버에서 다시 받아 그 부원의 조가 실제로 생겼는지 보고 판단한다
  Future<GroupErrorKind?> manualAssign(int userId, int groupId) async {
    if (state.manualBusy.contains(userId)) return GroupErrorKind.failed;
    state = state.copyWith(
      manualBusy: {...state.manualBusy, userId},
      clearManualError: true,
    );
    Object? error;
    try {
      await remote.assignMember(userId, groupId);
    } catch (e) {
      error = e;
    }
    final refreshed = await refreshMembers();
    GroupErrorKind? kind = error == null ? null : groupErrorKindOf(error);
    var savedGroupId = groupId;
    if (kind == GroupErrorKind.unknownOutcome) {
      final actual = refreshed ? groupOf?.call(userId) : null;
      if (actual != null) {
        kind = null;
        savedGroupId = actual;
      } else if (refreshed) {
        kind = GroupErrorKind.failed;
      }
    }
    final name = _nameOf(userId);
    final busy = {...state.manualBusy}..remove(userId);
    if (kind != null) {
      state = state.copyWith(manualBusy: busy, manualError: kind);
      return kind;
    }
    state = state.copyWith(
      manualBusy: busy,
      leftover: [
        for (final u in state.leftover)
          if (u.userId != userId) u,
      ],
      direct: state.confirmed || state.preview == null
          ? state.direct
          : [
              ...state.direct,
              DirectAssignment(
                userId: userId,
                name: name,
                groupId: savedGroupId,
              ),
            ],
    );
    return null;
  }

  String _nameOf(int userId) {
    for (final u in state.preview?.unassigned ?? const <PreviewUnassigned>[]) {
      if (u.userId == userId) return u.name;
    }
    for (final u in state.leftover) {
      if (u.userId == userId) return u.name;
    }
    return '';
  }

  /// 완료 화면에서 다시 미리보기를 만들 때를 위해 확정 상태를 지운다
  void discardResult() {
    state = state.copyWith(
      clearConfirmed: true,
      clearPreview: true,
      previewPhase: LoadPhase.idle,
      edits: const {},
      leftover: const [],
    );
  }
}

final semesterProvider =
    StateNotifierProvider.autoDispose<SemesterNotifier, SemesterState>(
      (ref) => SemesterNotifier(
        remote: ref.watch(semesterRemoteProvider),
        refreshMembers: () => ref.read(membersProvider.notifier).refresh(),
        groupOf: (id) {
          for (final m in ref.read(membersProvider).members) {
            if (m.id == id) return m.groupId;
          }
          return null;
        },
      ),
    );
