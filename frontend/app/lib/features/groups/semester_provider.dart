import '../../core/format/person_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/assignment_api.dart';
import '../../core/api/availability_api.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'semester_models.dart';

/// 새 학기 조 편성이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class SemesterRemote {
  const SemesterRemote();

  Future<ResetSummary> summary();

  /// 가능 요일 제출 현황 (`GET /admin/availability/status`)
  Future<AvailabilityStatus> availabilityStatus();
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
  Future<AvailabilityStatus> availabilityStatus() async =>
      AvailabilityStatus.fromJson(await AvailabilityApi.getStatus());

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

/// 미리보기 중에 "조 정하기"로 고른 부원과 조. 앱 상태에만 있고 확정이 성공한 뒤에 저장한다 (확정 요청의 assignments에는 넣지 않는다)
class DirectAssignment {
  const DirectAssignment({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.groupId,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final int groupId;
}

/// 배정 확정 한 번의 결과: 확정 요청 자체의 오류, 그리고 확정 뒤 직접 정한 부원을 저장한 결과
class ConfirmOutcome {
  const ConfirmOutcome({
    this.error,
    this.autoCount = 0,
    this.directSaved = 0,
    this.directFailed = 0,
    this.directKind,
  });

  /// 확정 요청이 실패한 이유 (이때는 아무것도 저장되지 않았고 직접 정한 선택도 저장하지 않았다)
  final GroupErrorKind? error;
  final int autoCount;
  final int directSaved;
  final int directFailed;

  /// 직접 정한 부원 저장이 실패했다면 첫 번째 실패의 이유
  final GroupErrorKind? directKind;

  bool get ok => error == null;
  bool get allSaved => ok && directFailed == 0;
  int get savedCount => autoCount + directSaved;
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
    this.confirmedAuto = 0,
    this.confirmedDirect = 0,
    this.saveFailedIds = const {},
    this.saveFailKind,
    this.statusPhase = LoadPhase.idle,
    this.status,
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

  /// 확정 전에 직접 고른 부원과 조. 아직 저장되지 않았고 확정이 성공한 뒤에 한 명씩 저장한다
  final List<DirectAssignment> direct;

  /// 완료 화면: 자동 배정으로 정해진 수, 직접 정해서 저장된 수
  final int confirmedAuto;
  final int confirmedDirect;

  /// 완료 화면: 직접 정한 부원 중 저장하지 못한 부원과 첫 실패의 이유 (실패한 부원은 [leftover]에 남는다)
  final Set<int> saveFailedIds;
  final GroupErrorKind? saveFailKind;

  /// 저장하지 못했고 아직 조가 없는 부원 수 (그 뒤 한 명씩 정하면 줄어든다)
  int get saveFailedCount =>
      leftover.where((u) => saveFailedIds.contains(u.userId)).length;

  /// 가능 요일 제출 현황 (맨 위 카드). 이것이 실패해도 새 학기 조 편성의 나머지 기능은 그대로 쓴다
  final LoadPhase statusPhase;
  final AvailabilityStatus? status;

  /// 마지막 직접 배정이 실패한 이유 (다음 직접 배정이나 새 미리보기에서 지운다)
  final GroupErrorKind? manualError;

  bool get confirmed => confirmedCount != null;

  Set<int> get directIds => {for (final d in direct) d.userId};

  /// 확정 요청의 basedOnMemberIds: 미리보기의 모든 대상 (직접 정한 부원도 아직 서버에는 미배정이라 포함한다)
  List<int> get basedOnIds => preview?.basedOnMemberIds ?? const [];

  /// 확정할 인원: 자동 배정 + 직접 정한 부원
  int get confirmTotal => (preview?.assignments.length ?? 0) + direct.length;

  /// 아직 조를 고르지 않은 부원 (직접 정한 부원은 뺀다)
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
    int? confirmedAuto,
    int? confirmedDirect,
    Set<int>? saveFailedIds,
    GroupErrorKind? saveFailKind,
    bool clearSaveFail = false,
    LoadPhase? statusPhase,
    AvailabilityStatus? status,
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
    confirmedAuto: confirmedAuto ?? this.confirmedAuto,
    confirmedDirect: confirmedDirect ?? this.confirmedDirect,
    saveFailedIds: clearSaveFail
        ? const {}
        : (saveFailedIds ?? this.saveFailedIds),
    saveFailKind: clearSaveFail ? null : (saveFailKind ?? this.saveFailKind),
    statusPhase: statusPhase ?? this.statusPhase,
    status: status ?? this.status,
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

  /// 가능 요일 제출 현황을 받는다. [silent]이면 보이던 값을 그대로 두고 조용히 받고,
  /// 받지 못해도 보이던 값이 있으면 그대로 둔다. 다른 기능에는 영향이 없다 (오류는 이 상태 안에서만 쓴다)
  Future<void> loadStatus({bool silent = false}) async {
    if (!silent || state.status == null) {
      state = state.copyWith(statusPhase: LoadPhase.loading);
    }
    try {
      final s = await remote.availabilityStatus();
      if (!mounted) return;
      state = state.copyWith(statusPhase: LoadPhase.ready, status: s);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        statusPhase: silent && state.status != null
            ? LoadPhase.ready
            : LoadPhase.failed,
      );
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
        clearSaveFail: true,
        confirmedAuto: 0,
        confirmedDirect: 0,
        summaryPhase: LoadPhase.idle,
      );
      await loadStatus(silent: true);
      return ResetOutcome.done(result);
    }
    state = state.copyWith(resetting: false);
    await loadSummary();
    return ResetOutcome.failed(groupErrorKindOf(error));
  }

  /// 새 미리보기를 만든다. 직접 정한 선택은 새 미리보기에서도 여전히 "배정 못 함"인 부원에 대해서만 남기고 나머지는 버린다
  /// (새 미리보기를 만들지 못하면 선택을 그대로 둔다)
  Future<void> loadPreview() async {
    final kept = state.direct;
    state = state.copyWith(
      previewPhase: LoadPhase.loading,
      clearPreview: true,
      edits: const {},
      clearConfirmError: true,
      clearConfirmed: true,
      leftover: const [],
      direct: const [],
      clearManualError: true,
      clearSaveFail: true,
      confirmedAuto: 0,
      confirmedDirect: 0,
    );
    try {
      final p = await remote.preview();
      final still = {for (final u in p.unassigned) u.userId};
      state = state.copyWith(
        previewPhase: LoadPhase.ready,
        preview: p,
        direct: [
          for (final d in kept)
            if (still.contains(d.userId)) d,
        ],
      );
    } catch (_) {
      state = state.copyWith(previewPhase: LoadPhase.failed, direct: kept);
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

  /// 배정 부원의 조 바꾸기 외에, 가능 요일이 없는 부원의 조를 고른다. 아직 저장하지 않는다 (확정이 성공한 뒤에 저장)
  void chooseDirect(int userId, int groupId) {
    final p = state.preview;
    if (p == null || state.confirming || state.confirmed) return;
    PreviewUnassigned? u;
    for (final x in p.unassigned) {
      if (x.userId == userId) u = x;
    }
    if (u == null) return;
    state = state.copyWith(
      direct: [
        for (final d in state.direct)
          if (d.userId != userId) d,
        DirectAssignment(
          userId: userId,
          name: u.name,
          distinctName: u.distinctName,
          groupId: groupId,
        ),
      ],
      clearConfirmError: true,
    );
  }

  /// 직접 정한 선택을 취소해서 "배정 못 함"으로 되돌린다
  void clearDirect(int userId) {
    if (state.confirming || state.confirmed) return;
    state = state.copyWith(
      direct: [
        for (final d in state.direct)
          if (d.userId != userId) d,
      ],
    );
  }

  /// 배정 확정 (되돌릴 수 없다. 확인은 부르는 쪽이 먼저 받는다).
  /// 확정 요청에는 미리보기의 모든 대상(basedOnMemberIds)과 자동 배정만(assignments) 보낸다.
  /// 확정이 성공한 뒤에 직접 정한 부원을 한 명씩 차례로 저장한다 (동시에 보내지 않는다).
  /// 확정이 실패하면 아무것도 저장하지 않고 직접 정한 선택은 그대로 둔다
  Future<ConfirmOutcome> confirm() async {
    final p = state.preview;
    if (p == null || state.confirming || state.confirmed) {
      return const ConfirmOutcome(error: GroupErrorKind.failed);
    }
    final directs = [...state.direct];
    final auto = p.assignments.length;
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
    if (error != null) {
      await refreshMembers();
      final kind = groupErrorKindOf(error);
      state = state.copyWith(confirming: false, confirmError: kind);
      return ConfirmOutcome(error: kind);
    }
    // 확정이 저장됐다. 직접 정한 부원을 차례로 저장한다
    final failures = <int, GroupErrorKind>{};
    for (final d in directs) {
      try {
        await remote.assignMember(d.userId, d.groupId);
      } catch (e) {
        failures[d.userId] = groupErrorKindOf(e);
      }
    }
    final refreshed = await refreshMembers();
    for (final id in failures.keys.toList()) {
      if (failures[id] != GroupErrorKind.unknownOutcome) continue;
      final actual = refreshed ? groupOf?.call(id) : null;
      if (actual != null) {
        failures.remove(id); // 다시 받아 보니 조가 있다: 저장된 것이다
      } else if (refreshed) {
        failures[id] = GroupErrorKind.failed; // 다시 받아도 조가 없다: 저장되지 않았다
      }
    }
    final saved = directs.length - failures.length;
    final firstKind = failures.isEmpty ? null : failures.values.first;
    state = state.copyWith(
      confirming: false,
      confirmedCount: auto + saved,
      confirmedAuto: auto,
      confirmedDirect: saved,
      // 아직 조가 없는 부원: 고르지 않은 부원과 저장하지 못한 부원 (미리보기의 순서대로)
      leftover: [
        for (final u in p.unassigned)
          if (failures.containsKey(u.userId) ||
              !directs.any((d) => d.userId == u.userId))
            u,
      ],
      direct: const [],
      saveFailedIds: failures.keys.toSet(),
      saveFailKind: firstKind,
      clearSaveFail: failures.isEmpty,
    );
    await loadStatus(silent: true);
    return ConfirmOutcome(
      autoCount: auto,
      directSaved: saved,
      directFailed: failures.length,
      directKind: firstKind,
    );
  }

  /// 확정한 뒤 조가 없는 부원을 한 명씩 직접 정한다 (바로 저장). 성공하면 null.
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
    if (kind == GroupErrorKind.unknownOutcome) {
      final actual = refreshed ? groupOf?.call(userId) : null;
      if (actual != null) {
        kind = null;
      } else if (refreshed) {
        kind = GroupErrorKind.failed;
      }
    }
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
    );
    return null;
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
