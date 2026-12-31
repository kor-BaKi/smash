import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/provider/guarantee_revision.dart';
import 'free_period_messages.dart';
import 'free_period_models.dart';
import 'free_period_remote.dart';

enum FreePeriodPhase { loading, ready, failed }

class FreePeriodState {
  const FreePeriodState({
    this.phase = FreePeriodPhase.loading,
    this.periods = const [],
    this.today,
  });

  final FreePeriodPhase phase;
  final List<FreePeriod> periods;

  /// 서버의 오늘 (응답 머리글). 날짜 분류와 사전 검사의 기준이다
  final DateTime? today;

  PeriodSections? get sections =>
      today == null ? null : PeriodSections.of(periods, today!);

  FreePeriodState copyWith({
    FreePeriodPhase? phase,
    List<FreePeriod>? periods,
    DateTime? today,
  }) => FreePeriodState(
    phase: phase ?? this.phase,
    periods: periods ?? this.periods,
    today: today ?? this.today,
  );
}

/// 쓰기 한 번의 결과
class FreePeriodResult {
  const FreePeriodResult.ok() : error = null;
  const FreePeriodResult.failed(FreePeriodErrorKind this.error);

  final FreePeriodErrorKind? error;
  bool get ok => error == null;
}

/// 자유활동 기간 화면: 목록과 서버의 오늘을 받고, 추가, 수정, 삭제한다.
/// 쓰기가 끝나면 목록을 서버에서 다시 받는다. 서버에 닿았는지 알 수 없는 오류는 목록을 다시 받아 같은 결과가 있는지 확인한다
class FreePeriodNotifier extends StateNotifier<FreePeriodState> {
  FreePeriodNotifier(this._remote, {this.onPeriodsChanged})
    : super(const FreePeriodState());

  final FreePeriodRemote _remote;

  /// 저장됐거나 저장됐을 수 있을 때 부른다 (보장 횟수를 보여 주는 화면이 다시 받는다)
  final void Function()? onPeriodsChanged;

  Future<void> load() async {
    state = const FreePeriodState();
    await _fetch(silent: false);
  }

  /// 보이던 목록을 그대로 두고 조용히 다시 받는다 (당겨서 새로고침, 쓰기 뒤)
  Future<void> refresh() async {
    if (state.phase != FreePeriodPhase.ready) return;
    await _fetch(silent: true);
  }

  /// 받은 목록으로 바꾼다. 서버의 오늘을 읽지 못하면 날짜를 가를 수 없어서 실패로 본다 (자기 시계를 쓰지 않는다)
  Future<bool> _fetch({required bool silent}) async {
    try {
      final list = await _remote.fetch();
      if (!mounted) return false;
      final today = list.serverToday ?? state.today;
      if (today == null) {
        if (!silent) state = state.copyWith(phase: FreePeriodPhase.failed);
        return false;
      }
      state = FreePeriodState(
        phase: FreePeriodPhase.ready,
        periods: list.periods,
        today: today,
      );
      return true;
    } catch (_) {
      if (!mounted) return false;
      if (!silent || state.phase != FreePeriodPhase.ready) {
        state = state.copyWith(phase: FreePeriodPhase.failed);
      }
      return false;
    }
  }

  Future<FreePeriodResult> add(DateTime start, DateTime end) => _write(
    op: FreePeriodOp.save,
    run: () async {
      final created = await _remote.create(start, end);
      return () => [...state.periods, created];
    },
    confirmed: (list) => list.any(
      (p) =>
          dayOnly(p.start) == dayOnly(start) && dayOnly(p.end) == dayOnly(end),
    ),
  );

  Future<FreePeriodResult> update(int id, DateTime start, DateTime end) =>
      _write(
        op: FreePeriodOp.save,
        run: () async {
          final saved = await _remote.update(id, start, end);
          return () => [
            for (final p in state.periods)
              if (p.id == id) saved else p,
          ];
        },
        confirmed: (list) => list.any(
          (p) =>
              p.id == id &&
              dayOnly(p.start) == dayOnly(start) &&
              dayOnly(p.end) == dayOnly(end),
        ),
      );

  Future<FreePeriodResult> delete(int id) => _write(
    op: FreePeriodOp.delete,
    run: () async {
      await _remote.delete(id);
      return () => [
        for (final p in state.periods)
          if (p.id != id) p,
      ];
    },
    confirmed: (list) => !list.any((p) => p.id == id),
  );

  Future<FreePeriodResult> _write({
    required FreePeriodOp op,
    required Future<List<FreePeriod> Function()> Function() run,
    required bool Function(List<FreePeriod> list) confirmed,
  }) async {
    final result = await _send(op: op, run: run, confirmed: confirmed);
    if (result.ok || result.error == FreePeriodErrorKind.unknownOutcome) {
      onPeriodsChanged?.call();
    }
    return result;
  }

  Future<FreePeriodResult> _send({
    required FreePeriodOp op,
    required Future<List<FreePeriod> Function()> Function() run,
    required bool Function(List<FreePeriod> list) confirmed,
  }) async {
    List<FreePeriod> Function() apply;
    try {
      apply = await run();
    } catch (e) {
      var kind = freePeriodErrorKindOf(e);
      if (kind == FreePeriodErrorKind.unknownOutcome) {
        // 서버에 닿았는지 모른다: 목록을 다시 받아 같은 결과가 있으면 된 것이다
        try {
          final list = await _remote.fetch();
          if (mounted) {
            state = state.copyWith(
              periods: list.periods,
              today: list.serverToday,
            );
          }
          if (confirmed(list.periods)) return const FreePeriodResult.ok();
          kind = FreePeriodErrorKind.failed;
        } catch (_) {
          // 다시 받지도 못했다: "확인하지 못했어요" 그대로
        }
      } else if (kind == FreePeriodErrorKind.notFound ||
          kind == FreePeriodErrorKind.concurrent) {
        await _fetch(silent: true);
      }
      return FreePeriodResult.failed(kind);
    }
    // 서버에서 다시 받은 값으로 바꾼다. 다시 받지 못하면 방금 처리한 결과를 목록에 반영한다
    if (!await _fetch(silent: true) && mounted) {
      state = state.copyWith(periods: apply());
    }
    return const FreePeriodResult.ok();
  }
}

final freePeriodAdminProvider =
    StateNotifierProvider.autoDispose<FreePeriodNotifier, FreePeriodState>(
      (ref) => FreePeriodNotifier(
        ref.watch(freePeriodRemoteProvider),
        onPeriodsChanged: ref.read(guaranteeRevisionProvider.notifier).bump,
      ),
    );
