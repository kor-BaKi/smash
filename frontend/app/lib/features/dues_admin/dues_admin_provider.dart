import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../free_period_admin/free_period_models.dart' show dayOnly;
import '../home/provider/guarantee_revision.dart';
import '../semester_admin/semester_admin_remote.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_remote.dart';

enum DuesPhase { loading, ready, failed }

/// 회비 관리 첫 화면의 상태: 회차 목록과 서버의 오늘
class DuesAdminState {
  const DuesAdminState({
    this.phase = DuesPhase.loading,
    this.rounds = const [],
    this.today,
  });

  final DuesPhase phase;
  final List<DuesRound> rounds;

  /// 서버의 오늘 (응답 머리글). 구역 분류와 사전 검사의 기준이다
  final DateTime? today;
}

/// 쓰기 한 번의 결과
class DuesWriteResult {
  const DuesWriteResult.ok() : error = null;
  const DuesWriteResult.failed(DuesErrorKind this.error);

  final DuesErrorKind? error;
  bool get ok => error == null;
}

/// 회차 목록을 받고, 만들고, 고치고, 지운다.
///
/// - 쓰기 요청은 **절대로 자동으로 다시 보내지 않는다** (만들기와 수정은 부원에게 푸시가 갈 수 있는 일이다)
/// - 서버에 닿았는지 알 수 없으면(시간 초과 등) 목록을 다시 받아 결과가 있는지 확인한다
/// - 처리 중에 또 부르면 같은 요청의 결과를 기다린다 (두 번 눌러도 한 번만 간다)
class DuesAdminNotifier extends StateNotifier<DuesAdminState> {
  DuesAdminNotifier(this._remote, {this.onPeriodsChanged})
    : super(const DuesAdminState());

  final DuesAdminRemote _remote;

  /// 회차가 바뀌었을 수 있을 때 부른다 (보장 기간과 횟수를 보여 주는 화면이 다시 받는다)
  final void Function()? onPeriodsChanged;
  Future<DuesWriteResult>? _writing;

  /// 만들어졌는지 끝내 확인하지 못한 요청. 다시 만들 때 서버가 겹친다고 하면 그 요청이 이미 반영된 것이다
  DuesRoundDraft? _unsure;

  Future<void> load() async {
    state = const DuesAdminState();
    await _fetch();
  }

  /// 보이던 목록을 그대로 두고 조용히 다시 받는다 (당겨서 새로고침, 쓰기 뒤)
  Future<void> refresh() => _fetch();

  /// 서버의 오늘을 읽지 못하면 구역을 나눌 수 없어서 실패로 본다 (자기 시계를 쓰지 않는다)
  Future<bool> _fetch() async {
    try {
      final list = await _remote.fetchRounds();
      if (!mounted) return false;
      final today = list.serverToday ?? state.today;
      if (today == null) {
        state = const DuesAdminState(phase: DuesPhase.failed);
        return false;
      }
      state = DuesAdminState(
        phase: DuesPhase.ready,
        rounds: list.rounds,
        today: today,
      );
      return true;
    } catch (_) {
      if (mounted && state.phase != DuesPhase.ready) {
        state = const DuesAdminState(phase: DuesPhase.failed);
      }
      return false;
    }
  }

  DuesRound? _find(int id) => state.rounds.where((r) => r.id == id).firstOrNull;

  bool _started(DuesRound r) {
    final today = state.today;
    return today != null && !r.start.isAfter(dayOnly(today));
  }

  /// 만들기. 결과를 모르면 목록에서 **같은 기간의 회차**를 찾는다 (회차는 겹칠 수 없으므로 있으면 만들어진 것이다)
  Future<DuesWriteResult> create(DuesRoundDraft draft) async {
    bool landed() =>
        state.rounds.any((r) => r.start == draft.start && r.end == draft.end);
    final before = _unsure;
    final result = await _write(() => _remote.create(draft), landed: landed);
    if (result.error == DuesErrorKind.overlap &&
        before != null &&
        before.start == draft.start &&
        before.end == draft.end &&
        landed()) {
      _unsure = null;
      return const DuesWriteResult.ok();
    }
    if (result.ok) {
      _unsure = null;
    } else if (result.error == DuesErrorKind.unknownOutcome) {
      _unsure = draft;
    }
    return result;
  }

  Future<DuesWriteResult> update(int id, DuesRoundDraft draft) => _write(
    () => _remote.update(id, draft),
    landed: () {
      final saved = _find(id);
      return saved != null && draft.matches(saved);
    },
    refused: () {
      final saved = _find(id);
      if (saved == null) return DuesErrorKind.notFound;
      final locked =
          saved.start != draft.start ||
          saved.end != draft.end ||
          saved.baseFee != draft.baseFee ||
          saved.perSessionFee != draft.perSessionFee;
      if (_started(saved) && locked) return DuesErrorKind.started;
      final payLocked =
          draft.payStart != null && saved.payStart != draft.payStart;
      return saved.collectionStarted && payLocked
          ? DuesErrorKind.payStarted
          : null;
    },
  );

  Future<DuesWriteResult> delete(int id) => _write(
    () => _remote.delete(id),
    landed: () => _find(id) == null,
    refused: () {
      final saved = _find(id);
      if (saved == null) return DuesErrorKind.notFound;
      return _started(saved) ? DuesErrorKind.started : null;
    },
  );

  /// [landed]: 다시 받은 목록에 결과가 있는가. [refused]: 400일 때 다시 받은 목록으로 알 수 있는 이유
  Future<DuesWriteResult> _write(
    Future<Object?> Function() send, {
    required bool Function() landed,
    DuesErrorKind? Function()? refused,
  }) {
    final running = _writing;
    if (running != null) return running;
    final job = _send(
      send,
      landed: landed,
      refused: refused,
    ).whenComplete(() => _writing = null);
    _writing = job;
    return job.then((result) {
      if (result.ok || result.error == DuesErrorKind.unknownOutcome) {
        onPeriodsChanged?.call();
      }
      return result;
    });
  }

  Future<DuesWriteResult> _send(
    Future<Object?> Function() send, {
    required bool Function() landed,
    DuesErrorKind? Function()? refused,
  }) async {
    try {
      await send();
      await _fetch();
      return const DuesWriteResult.ok();
    } catch (e) {
      final kind = duesErrorKindOf(e);
      final fresh = await _fetch();
      switch (kind) {
        case DuesErrorKind.unknownOutcome:
          if (!fresh) return DuesWriteResult.failed(kind);
          return landed()
              ? const DuesWriteResult.ok()
              : const DuesWriteResult.failed(DuesErrorKind.failed);
        case DuesErrorKind.invalid:
          return DuesWriteResult.failed(fresh ? refused?.call() ?? kind : kind);
        case DuesErrorKind.concurrent:
        case DuesErrorKind.started:
        case DuesErrorKind.payStarted:
        case DuesErrorKind.notActive:
        case DuesErrorKind.alreadySent:
        case DuesErrorKind.overlap:
        case DuesErrorKind.notFound:
        case DuesErrorKind.failed:
          return DuesWriteResult.failed(kind);
      }
    }
  }
}

final duesAdminProvider =
    StateNotifierProvider.autoDispose<DuesAdminNotifier, DuesAdminState>(
      (ref) => DuesAdminNotifier(
        ref.watch(duesAdminRemoteProvider),
        onPeriodsChanged: ref.read(guaranteeRevisionProvider.notifier).bump,
      ),
    );

/// 회차 상세 (조원 수에 따라 예상 회비가 바뀌므로 열 때마다 서버에서 받는다)
final duesRoundDetailProvider = FutureProvider.autoDispose
    .family<DuesDetailResult, int>(
      (ref, id) => ref.watch(duesAdminRemoteProvider).fetchDetail(id),
    );

/// 임원 홈의 "다음 회비 기간" 카드. 알릴 것이 없거나 **회차나 학기를 받지 못하면 null**이다: 카드만 숨는다.
/// 임원의 홈에서만 부른다 (부원 계정은 이 요청을 보내지 않는다)
final duesNextRoundProvider = FutureProvider.autoDispose<DuesNextRound?>((
  ref,
) async {
  final remote = ref.watch(duesAdminRemoteProvider);
  final semesters = ref.watch(semesterAdminRemoteProvider);
  try {
    final (list, terms) = await (remote.fetchRounds(), semesters.fetch()).wait;
    final today = list.serverToday;
    if (today == null) return null;
    return DuesNextRound.of(
      rounds: list.rounds,
      semesters: terms.semesters,
      today: today,
    );
  } catch (_) {
    return null;
  }
});

/// 조 계좌 목록. 메모리에만 두고, 회비 관리 화면들이 모두 닫히면 사라진다
class DuesAccountsState {
  const DuesAccountsState({
    this.phase = DuesPhase.loading,
    this.accounts = const [],
  });

  final DuesPhase phase;
  final List<DuesGroupAccount> accounts;

  /// 계좌가 없는 조의 수. 아직 받지 못했으면 null (모르는 것을 0으로 보이지 않는다)
  int? get missing => phase == DuesPhase.ready
      ? accounts.where((a) => !a.registered).length
      : null;
}

class DuesAccountsNotifier extends StateNotifier<DuesAccountsState> {
  DuesAccountsNotifier(this._remote) : super(const DuesAccountsState());

  final DuesAdminRemote _remote;
  Future<DuesWriteResult>? _writing;

  Future<void> load() async {
    state = const DuesAccountsState();
    await _fetch();
  }

  Future<void> refresh() => _fetch();

  Future<bool> _fetch() async {
    try {
      final list = await _remote.fetchAccounts();
      if (!mounted) return false;
      state = DuesAccountsState(phase: DuesPhase.ready, accounts: list);
      return true;
    } catch (_) {
      if (mounted && state.phase != DuesPhase.ready) {
        state = const DuesAccountsState(phase: DuesPhase.failed);
      }
      return false;
    }
  }

  Future<DuesWriteResult> save(int groupId, DuesAccountInput input) {
    final running = _writing;
    if (running != null) return running;
    final job = _save(groupId, input).whenComplete(() => _writing = null);
    _writing = job;
    return job;
  }

  Future<DuesWriteResult> _save(int groupId, DuesAccountInput input) async {
    try {
      await _remote.saveAccount(groupId, input);
      await _fetch();
      return const DuesWriteResult.ok();
    } catch (e) {
      final kind = duesErrorKindOf(e);
      final fresh = await _fetch();
      if (kind == DuesErrorKind.unknownOutcome && fresh) {
        final landed = state.accounts.any(
          (a) => a.groupId == groupId && input.matches(a),
        );
        return landed
            ? const DuesWriteResult.ok()
            : const DuesWriteResult.failed(DuesErrorKind.failed);
      }
      return DuesWriteResult.failed(kind);
    }
  }
}

final duesAccountsProvider =
    StateNotifierProvider.autoDispose<DuesAccountsNotifier, DuesAccountsState>(
      (ref) => DuesAccountsNotifier(ref.watch(duesAdminRemoteProvider)),
    );
