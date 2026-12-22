import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'schedule_messages.dart';
import 'schedule_models.dart';
import 'schedule_remote.dart';

enum SchedulePhase { loading, ready, failed }

/// 칸을 눌렀을 때의 결과
enum ToggleResult {
  /// 바뀌었다
  toggled,

  /// 조가 없는 꺼진 칸이라 켤 수 없다 (화면이 안내를 보인다)
  blockedNoGroup,

  /// 아무 일도 없었다 (불러오는 중, 저장 중, 서버가 주지 않은 칸)
  ignored,
}

class ScheduleState {
  const ScheduleState({
    this.phase = SchedulePhase.loading,
    this.slots = const [],
    this.current = const {},
    this.saving = false,
    this.error,
  });

  final SchedulePhase phase;

  /// 서버에 있는 칸 (서버가 준 것만)
  final List<ScheduleSlot> slots;

  /// 지금 화면의 켜짐/꺼짐 (칸 키 → 켜짐). 서버 값과 다른 것만 들어 있다
  final Map<String, bool> current;
  final bool saving;

  /// 마지막 저장이 실패한 이유 (새 시도나 성공에서 지운다)
  final ScheduleErrorKind? error;

  ScheduleSlot? slotOf(String day, String time) {
    final key = scheduleKey(day, time);
    for (final s in slots) {
      if (s.key == key) return s;
    }
    return null;
  }

  /// 지금 화면의 켜짐 여부 (서버가 주지 않은 칸은 false)
  bool isOn(ScheduleSlot slot) => current[slot.key] ?? slot.isActive;

  /// 서버 값과 다른 칸
  List<ScheduleSlot> get changedSlots => [
    for (final s in slots)
      if (isOn(s) != s.isActive) s,
  ];

  /// 이번에 끄는 칸 (서버에서는 켜져 있는데 지금은 꺼 둔 칸)
  List<ScheduleSlot> get turnedOff => [
    for (final s in changedSlots)
      if (s.isActive && !isOn(s)) s,
  ];

  bool get changed => changedSlots.isNotEmpty;

  bool get canSave => phase == SchedulePhase.ready && !saving && changed;

  /// 서버에 보낼 값: 서버가 준 칸 전부의 지금 값 (칸마다 갱신하는 요청이라 안전하다)
  List<ScheduleSave> get payload => [
    for (final s in slots) ScheduleSave(s.dayOfWeek, s.timeSlot, isOn(s)),
  ];

  ScheduleState copyWith({
    SchedulePhase? phase,
    List<ScheduleSlot>? slots,
    Map<String, bool>? current,
    bool? saving,
    ScheduleErrorKind? error,
    bool clearError = false,
  }) => ScheduleState(
    phase: phase ?? this.phase,
    slots: slots ?? this.slots,
    current: current ?? this.current,
    saving: saving ?? this.saving,
    error: clearError ? null : (error ?? this.error),
  );
}

/// 저장 한 번의 결과
class ScheduleSaveResult {
  const ScheduleSaveResult.saved() : error = null;
  const ScheduleSaveResult.failed(ScheduleErrorKind this.error);

  final ScheduleErrorKind? error;
  bool get ok => error == null;
}

/// 정규활동 요일 화면: 칸 목록을 받고, 켜고 끄고, 저장한다.
/// 저장은 서버에 닿았는지 알 수 없을 때(연결 끊김, 시간 초과) 목록을 다시 받아 방금 보낸 값과 같으면 성공으로 본다
class ScheduleNotifier extends StateNotifier<ScheduleState> {
  ScheduleNotifier(this._remote) : super(const ScheduleState());

  final ScheduleRemote _remote;

  Future<void> load() async {
    state = const ScheduleState();
    await _fetch(keepChanges: false);
  }

  /// 당겨서 새로 고침: 화면에 보이던 바꾼 내용은 서버에 있는 칸이면 그대로 둔다
  Future<void> refresh() async {
    if (state.phase != SchedulePhase.ready || state.saving) return;
    await _fetch(keepChanges: true);
  }

  Future<void> _fetch({required bool keepChanges}) async {
    try {
      final slots = await _remote.fetch();
      if (!mounted) return;
      state = state.copyWith(
        phase: SchedulePhase.ready,
        slots: slots,
        current: keepChanges ? _pruned(state.current, slots) : const {},
        clearError: true,
      );
    } catch (_) {
      if (!mounted) return;
      if (state.phase == SchedulePhase.ready && keepChanges) return;
      state = state.copyWith(phase: SchedulePhase.failed);
    }
  }

  /// 서버 값과 같아진 칸과 없어진 칸은 "바꿈"에서 뺀다
  Map<String, bool> _pruned(Map<String, bool> map, List<ScheduleSlot> slots) =>
      {
        for (final s in slots)
          if (map.containsKey(s.key) && map[s.key] != s.isActive)
            s.key: map[s.key]!,
      };

  ToggleResult toggle(String day, String time) {
    if (state.phase != SchedulePhase.ready || state.saving) {
      return ToggleResult.ignored;
    }
    final slot = state.slotOf(day, time);
    if (slot == null) return ToggleResult.ignored;
    final on = state.isOn(slot);
    // 조가 없는 꺼진 칸은 켤 수 없다. 이미 켜져 있으면 끌 수 있고, 껐다가 서버 값(켜짐)으로 되돌릴 수는 있다
    if (!on && !slot.groupExists && !slot.isActive) {
      return ToggleResult.blockedNoGroup;
    }
    final next = {...state.current};
    if (!on == slot.isActive) {
      next.remove(slot.key);
    } else {
      next[slot.key] = !on;
    }
    state = state.copyWith(current: next, clearError: true);
    return ToggleResult.toggled;
  }

  Future<ScheduleSaveResult> save() async {
    if (!state.canSave) {
      return const ScheduleSaveResult.failed(ScheduleErrorKind.failed);
    }
    final sent = state.payload;
    state = state.copyWith(saving: true, clearError: true);
    try {
      await _remote.save(sent);
    } catch (e) {
      var kind = scheduleErrorKindOf(e);
      if (kind == ScheduleErrorKind.unknownOutcome) {
        // 서버에 닿았는지 모른다: 목록을 다시 받아 방금 보낸 값과 같으면 저장된 것이다
        try {
          final fetched = await _remote.fetch();
          if (_matches(fetched, sent)) return _saved(fetched);
          kind = ScheduleErrorKind.failed;
          if (mounted) {
            state = state.copyWith(
              slots: fetched,
              current: _pruned(state.current, fetched),
            );
          }
        } catch (_) {
          // 다시 받지도 못했다: "확인하지 못했어요" 그대로
        }
      }
      if (mounted) state = state.copyWith(saving: false, error: kind);
      return ScheduleSaveResult.failed(kind);
    }
    // 저장됐다: 서버에서 다시 받은 값으로 화면을 바꾼다. 다시 받지 못하면 보낸 값을 서버 값으로 본다
    try {
      return _saved(await _remote.fetch());
    } catch (_) {
      return _saved([
        for (final s in state.slots)
          ScheduleSlot(
            id: s.id,
            dayOfWeek: s.dayOfWeek,
            timeSlot: s.timeSlot,
            isActive: sent.firstWhere((i) => i.key == s.key).isActive,
            groupExists: s.groupExists,
          ),
      ]);
    }
  }

  bool _matches(List<ScheduleSlot> fetched, List<ScheduleSave> sent) {
    for (final item in sent) {
      final row = fetched.where((s) => s.key == item.key).firstOrNull;
      if (row == null || row.isActive != item.isActive) return false;
    }
    return true;
  }

  ScheduleSaveResult _saved(List<ScheduleSlot> slots) {
    if (mounted) {
      state = state.copyWith(
        phase: SchedulePhase.ready,
        slots: slots,
        current: const {},
        saving: false,
        clearError: true,
      );
    }
    return const ScheduleSaveResult.saved();
  }
}

final scheduleAdminProvider =
    StateNotifierProvider.autoDispose<ScheduleNotifier, ScheduleState>(
      (ref) => ScheduleNotifier(ref.watch(scheduleRemoteProvider)),
    );
