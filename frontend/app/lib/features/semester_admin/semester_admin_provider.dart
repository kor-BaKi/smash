import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/provider/guarantee_revision.dart';
import '../free_period_admin/free_period_models.dart' show dayOnly;
import 'semester_admin_messages.dart';
import 'semester_admin_models.dart';
import 'semester_admin_remote.dart';

enum SemesterAdminPhase { loading, ready, failed }

class SemesterAdminState {
  const SemesterAdminState({
    this.phase = SemesterAdminPhase.loading,
    this.semesters = const [],
    this.today,
  });

  final SemesterAdminPhase phase;
  final List<AdminSemester> semesters;

  /// 서버의 오늘 (응답 머리글). 종강일 선택의 최솟값과 사전 검사의 기준이다
  final DateTime? today;

  SemesterSections get sections => SemesterSections.of(semesters);

  SemesterAdminState copyWith({
    SemesterAdminPhase? phase,
    List<AdminSemester>? semesters,
    DateTime? today,
  }) => SemesterAdminState(
    phase: phase ?? this.phase,
    semesters: semesters ?? this.semesters,
    today: today ?? this.today,
  );
}

/// 쓰기 한 번의 결과
class SemesterAdminResult {
  const SemesterAdminResult.ok() : error = null;
  const SemesterAdminResult.failed(SemesterErrorKind this.error);

  final SemesterErrorKind? error;
  bool get ok => error == null;
}

/// 학기 일정 화면: 목록과 서버의 오늘을 받고, 추가, 수정, 삭제한다.
/// 쓰기가 끝나면 목록을 서버에서 다시 받는다. 서버에 닿았는지 알 수 없는 오류는 목록을 다시 받아 같은 결과가 있는지 확인한다
class SemesterAdminNotifier extends StateNotifier<SemesterAdminState> {
  SemesterAdminNotifier(this._remote, {this.onPeriodsChanged})
    : super(const SemesterAdminState());

  final SemesterAdminRemote _remote;

  /// 저장됐거나 저장됐을 수 있을 때 부른다 (보장 횟수를 보여 주는 화면이 다시 받는다)
  final void Function()? onPeriodsChanged;

  Future<void> load() async {
    state = const SemesterAdminState();
    await _fetch(silent: false);
  }

  /// 보이던 목록을 그대로 두고 조용히 다시 받는다 (당겨서 새로고침, 쓰기 뒤)
  Future<void> refresh() async {
    if (state.phase != SemesterAdminPhase.ready) return;
    await _fetch(silent: true);
  }

  /// 받은 목록으로 바꾼다. 서버의 오늘을 읽지 못하면 날짜를 가를 수 없어서 실패로 본다 (자기 시계를 쓰지 않는다)
  Future<bool> _fetch({required bool silent}) async {
    try {
      final list = await _remote.fetch();
      if (!mounted) return false;
      final today = list.serverToday ?? state.today;
      if (today == null) {
        if (!silent) state = state.copyWith(phase: SemesterAdminPhase.failed);
        return false;
      }
      state = SemesterAdminState(
        phase: SemesterAdminPhase.ready,
        semesters: list.semesters,
        today: today,
      );
      return true;
    } catch (_) {
      if (!mounted) return false;
      if (!silent || state.phase != SemesterAdminPhase.ready) {
        state = state.copyWith(phase: SemesterAdminPhase.failed);
      }
      return false;
    }
  }

  bool _same(AdminSemester s, DateTime start, DateTime end) =>
      dayOnly(s.start) == dayOnly(start) && dayOnly(s.end) == dayOnly(end);

  Future<SemesterAdminResult> add(DateTime start, DateTime end) => _write(
    run: () async {
      final created = await _remote.create(start, end);
      return () => [...state.semesters, created];
    },
    confirmed: (list) => list.any((s) => _same(s, start, end)),
  );

  Future<SemesterAdminResult> update(int id, DateTime start, DateTime end) =>
      _write(
        run: () async {
          final saved = await _remote.update(id, start, end);
          return () => [
            for (final s in state.semesters)
              if (s.id == id) saved else s,
          ];
        },
        confirmed: (list) =>
            list.any((s) => s.id == id && _same(s, start, end)),
      );

  Future<SemesterAdminResult> delete(int id) => _write(
    run: () async {
      await _remote.delete(id);
      return () => [
        for (final s in state.semesters)
          if (s.id != id) s,
      ];
    },
    confirmed: (list) => !list.any((s) => s.id == id),
  );

  Future<SemesterAdminResult> _write({
    required Future<List<AdminSemester> Function()> Function() run,
    required bool Function(List<AdminSemester> list) confirmed,
  }) async {
    final result = await _send(run: run, confirmed: confirmed);
    if (result.ok || result.error == SemesterErrorKind.unknownOutcome) {
      onPeriodsChanged?.call();
    }
    return result;
  }

  Future<SemesterAdminResult> _send({
    required Future<List<AdminSemester> Function()> Function() run,
    required bool Function(List<AdminSemester> list) confirmed,
  }) async {
    List<AdminSemester> Function() apply;
    try {
      apply = await run();
    } catch (e) {
      var kind = semesterErrorKindOf(e);
      if (kind == SemesterErrorKind.unknownOutcome) {
        // 서버에 닿았는지 모른다: 목록을 다시 받아 같은 결과가 있으면 된 것이다
        try {
          final list = await _remote.fetch();
          if (mounted) {
            state = state.copyWith(
              semesters: list.semesters,
              today: list.serverToday,
            );
          }
          if (confirmed(list.semesters)) return const SemesterAdminResult.ok();
          kind = SemesterErrorKind.failed;
        } catch (_) {
          // 다시 받지도 못했다: "확인하지 못했어요" 그대로
        }
      } else if (kind == SemesterErrorKind.notFound ||
          kind == SemesterErrorKind.overlap ||
          kind == SemesterErrorKind.concurrent) {
        // 이미 지워졌거나, 화면이 모르는 학기와 겹치거나, 다른 임원이 함께 바꿨다: 서버의 지금 목록으로 맞춘다 (겹치는 학기를 알려 줄 수 있다)
        await _fetch(silent: true);
      }
      return SemesterAdminResult.failed(kind);
    }
    // 서버에서 다시 받은 값으로 바꾼다. 다시 받지 못하면 방금 처리한 결과를 목록에 반영한다
    if (!await _fetch(silent: true) && mounted) {
      state = state.copyWith(semesters: apply());
    }
    return const SemesterAdminResult.ok();
  }
}

final semesterAdminProvider =
    StateNotifierProvider.autoDispose<
      SemesterAdminNotifier,
      SemesterAdminState
    >(
      (ref) => SemesterAdminNotifier(
        ref.watch(semesterAdminRemoteProvider),
        onPeriodsChanged: ref.read(guaranteeRevisionProvider.notifier).bump,
      ),
    );
