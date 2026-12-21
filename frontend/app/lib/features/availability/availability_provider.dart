import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../members/member_models.dart';
import 'availability_messages.dart';
import 'availability_remote.dart';

// ------------------------------------------------------------------ 홈 안내 카드

enum SummaryPhase { checking, ready, failed }

/// 홈 안내 카드가 보는 값: 내가 가능 요일을 냈는가 (조가 없을 때만 받는다)
class AvailabilitySummary {
  const AvailabilitySummary({this.phase = SummaryPhase.checking, this.count});

  final SummaryPhase phase;

  /// 낸 조의 수 (확인하기 전과 확인 실패에서는 null)
  final int? count;

  bool get submitted => (count ?? 0) > 0;
}

/// 홈 안내 카드의 데이터 (`GET /me/availability`). 보던 값이 있으면 다시 받다가 실패해도 그대로 둔다 (단정하지 않는다)
class AvailabilitySummaryNotifier extends StateNotifier<AvailabilitySummary> {
  AvailabilitySummaryNotifier(this._remote)
    : super(const AvailabilitySummary());

  final AvailabilityRemote _remote;

  /// 다시 받는다. [silent]이면 보이던 값을 그대로 두고 조용히 받는다
  Future<void> load({bool silent = false}) async {
    if (!silent || state.phase != SummaryPhase.ready) {
      if (state.phase != SummaryPhase.ready) {
        state = const AvailabilitySummary();
      }
    }
    try {
      final ids = await _remote.mine();
      if (!mounted) return;
      state = AvailabilitySummary(
        phase: SummaryPhase.ready,
        count: ids.toSet().length,
      );
    } catch (_) {
      if (!mounted) return;
      if (state.phase != SummaryPhase.ready) {
        state = const AvailabilitySummary(phase: SummaryPhase.failed);
      }
    }
  }

  /// 방금 제출한 결과를 바로 반영한다 (서버에서 다시 받기 전에 카드가 "냈어요"로 바뀌게)
  void setSubmitted(int count) {
    state = AvailabilitySummary(phase: SummaryPhase.ready, count: count);
  }
}

final availabilitySummaryProvider =
    StateNotifierProvider<AvailabilitySummaryNotifier, AvailabilitySummary>(
      (ref) =>
          AvailabilitySummaryNotifier(ref.watch(availabilityRemoteProvider)),
    );

// ------------------------------------------------------------------ 가능 요일 화면

enum FormPhase { loading, ready, failed }

class AvailabilityFormState {
  const AvailabilityFormState({
    this.phase = FormPhase.loading,
    this.groups = const [],
    this.serverIds = const {},
    this.selected = const {},
    this.submitting = false,
    this.error,
    this.assigned = false,
  });

  final FormPhase phase;

  /// 만들어진 조 (요일, 시간 순)
  final List<MemberGroup> groups;

  /// 서버에 저장된 내 가능 요일 (처음 내는 중이면 비어 있다)
  final Set<int> serverIds;

  /// 지금 화면에서 고른 조
  final Set<int> selected;
  final bool submitting;

  /// 마지막 제출이 실패한 이유 (새 시도나 성공에서 지운다)
  final AvailabilityErrorKind? error;

  /// 서버가 "이미 조가 있다"고 했다
  final bool assigned;

  bool get hasSubmittedBefore => serverIds.isNotEmpty;

  /// 고른 것이 서버 값과 다르다 (나가면 사라지는 선택이 있다)
  bool get changed =>
      selected.length != serverIds.length || !selected.containsAll(serverIds);

  /// 제출할 수 있다: 불러왔고, 1개 이상 골랐고, 서버 값과 다르고, 처리 중이 아니다
  bool get canSubmit =>
      phase == FormPhase.ready &&
      !assigned &&
      !submitting &&
      selected.isNotEmpty &&
      changed;

  AvailabilityFormState copyWith({
    FormPhase? phase,
    List<MemberGroup>? groups,
    Set<int>? serverIds,
    Set<int>? selected,
    bool? submitting,
    AvailabilityErrorKind? error,
    bool clearError = false,
    bool? assigned,
  }) => AvailabilityFormState(
    phase: phase ?? this.phase,
    groups: groups ?? this.groups,
    serverIds: serverIds ?? this.serverIds,
    selected: selected ?? this.selected,
    submitting: submitting ?? this.submitting,
    error: clearError ? null : (error ?? this.error),
    assigned: assigned ?? this.assigned,
  );
}

/// 제출 한 번의 결과
class SubmitOutcome {
  const SubmitOutcome.saved({required this.firstTime, required this.count})
    : error = null;
  const SubmitOutcome.failed(AvailabilityErrorKind this.error)
    : firstTime = false,
      count = 0;

  final AvailabilityErrorKind? error;

  /// 처음 낸 것이었는가 (성공 토스트 문구가 "제출했어요"인지 "저장했어요"인지)
  final bool firstTime;
  final int count;
  bool get ok => error == null;
}

/// 가능 요일 화면: 조 목록과 내 선택을 받고, 고르고, 제출한다.
/// 제출은 서버에 닿았는지 알 수 없을 때(연결 끊김, 시간 초과) 내 가능 요일을 다시 받아 방금 고른 것과 같으면 성공으로 본다
class AvailabilityFormNotifier extends StateNotifier<AvailabilityFormState> {
  AvailabilityFormNotifier(this._remote) : super(const AvailabilityFormState());

  final AvailabilityRemote _remote;

  /// 조 목록과 내 선택을 모두 받는다 (둘 다 받을 때까지 제출할 수 없다)
  Future<void> load() async {
    state = const AvailabilityFormState();
    await _fetch(keepSelection: false);
  }

  Future<void> _fetch({required bool keepSelection}) async {
    try {
      final results = await Future.wait([_remote.groups(), _remote.mine()]);
      if (!mounted) return;
      final groups = results[0] as List<MemberGroup>;
      final ids = (results[1] as List<int>).toSet();
      final valid = {for (final g in groups) g.id};
      final server = ids.intersection(valid);
      state = state.copyWith(
        phase: FormPhase.ready,
        groups: groups,
        serverIds: server,
        selected: keepSelection
            ? state.selected.intersection(valid)
            : {...server},
        clearError: true,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(phase: FormPhase.failed);
    }
  }

  void toggle(int groupId) {
    if (state.phase != FormPhase.ready || state.submitting || state.assigned) {
      return;
    }
    if (!state.groups.any((g) => g.id == groupId)) return;
    final next = {...state.selected};
    if (!next.remove(groupId)) next.add(groupId);
    state = state.copyWith(selected: next, clearError: true);
  }

  /// 조가 이미 정해졌음을 알게 되었다 (진입 직후 내 정보를 다시 받아 조 번호가 생겼을 때)
  void markAssigned() {
    if (state.assigned) return;
    state = state.copyWith(assigned: true);
  }

  Future<SubmitOutcome> submit() async {
    if (!state.canSubmit) {
      return const SubmitOutcome.failed(AvailabilityErrorKind.failed);
    }
    final ids = state.groups
        .where((g) => state.selected.contains(g.id))
        .map((g) => g.id)
        .toList();
    final firstTime = !state.hasSubmittedBefore;
    state = state.copyWith(submitting: true, clearError: true);
    try {
      final saved = await _remote.submit(ids);
      return _saved(saved.isEmpty ? ids : saved, firstTime);
    } catch (e) {
      var kind = availabilityErrorKindOf(e);
      if (kind == AvailabilityErrorKind.unknownOutcome) {
        // 서버에 닿았는지 모른다: 내 가능 요일을 다시 받아 방금 고른 것과 같으면 제출된 것이다
        try {
          final mine = (await _remote.mine()).toSet();
          if (mine.length == ids.length && mine.containsAll(ids)) {
            return _saved(ids, firstTime);
          }
          kind = AvailabilityErrorKind.failed;
        } catch (_) {
          // 다시 받지도 못했다: "확인하지 못했어요" 그대로
        }
      }
      if (!mounted) return SubmitOutcome.failed(kind);
      state = state.copyWith(
        submitting: false,
        error: kind,
        assigned: kind == AvailabilityErrorKind.alreadyAssigned ? true : null,
      );
      if (kind == AvailabilityErrorKind.notFound) {
        await _fetch(keepSelection: true);
        if (mounted) state = state.copyWith(error: kind);
      }
      return SubmitOutcome.failed(kind);
    }
  }

  SubmitOutcome _saved(List<int> ids, bool firstTime) {
    if (mounted) {
      state = state.copyWith(
        submitting: false,
        serverIds: ids.toSet(),
        selected: ids.toSet(),
        clearError: true,
      );
    }
    return SubmitOutcome.saved(firstTime: firstTime, count: ids.toSet().length);
  }
}

final availabilityFormProvider =
    StateNotifierProvider.autoDispose<
      AvailabilityFormNotifier,
      AvailabilityFormState
    >((ref) => AvailabilityFormNotifier(ref.watch(availabilityRemoteProvider)));
