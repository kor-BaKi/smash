import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dues_member_messages.dart';
import 'dues_member_models.dart';
import 'dues_member_remote.dart';

/// 홈의 회비 카드 상태. 카드는 [rounds]가 있을 때만 그린다 (불러오는 중, 실패, 빈 목록이면 아무것도 그리지 않는다:
/// 회비 API가 홈을 깨뜨리지 않는다)
class MyDuesState {
  const MyDuesState({
    this.loaded = false,
    this.rounds = const [],
    this.busyIds = const {},
    this.removedSeq = 0,
  });

  /// 한 번이라도 받았다
  final bool loaded;
  final List<MyDuesRound> rounds;

  /// "송금했어요"를 처리하는 중인 회차
  final Set<int> busyIds;

  /// 목록에서 카드가 빠질 때마다 올라간다 (2차 확인이 끝나 카드가 사라진 순간에 안내를 한 번 보이는 데 쓴다)
  final int removedSeq;

  MyDuesState copyWith({
    bool? loaded,
    List<MyDuesRound>? rounds,
    Set<int>? busyIds,
    int? removedSeq,
  }) => MyDuesState(
    loaded: loaded ?? this.loaded,
    rounds: rounds ?? this.rounds,
    busyIds: busyIds ?? this.busyIds,
    removedSeq: removedSeq ?? this.removedSeq,
  );
}

/// "송금했어요" 결과
enum MyDuesConfirmResult { done, notTarget, concurrent, failed, unknown, busy }

/// 너무 자주 받지 않는 간격 (홈 진입, 앱 복귀가 이어질 때). 당겨서 새로고침, opened와 confirm 직후는 건너뛴다
const myDuesMinInterval = Duration(seconds: 5);

class MyDuesNotifier extends StateNotifier<MyDuesState> {
  MyDuesNotifier(this._remote, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const MyDuesState());

  final MyDuesRemote _remote;

  /// 간격 계산에만 쓴다 (날짜 판단에는 쓰지 않는다: 날짜는 서버 값)
  final DateTime Function() _now;
  DateTime? _lastDone;
  Future<void>? _inFlight;

  /// 현재 회차를 받는다. [force]가 아니면 마지막으로 받은 지 [myDuesMinInterval]이 지나지 않았을 때는 받지 않는다.
  /// 받는 중이면 그 요청을 기다린다. 실패해도 보이던 목록은 그대로다
  Future<void> load({bool force = false}) {
    final running = _inFlight;
    if (running != null) return running;
    final last = _lastDone;
    if (!force && last != null && _now().difference(last) < myDuesMinInterval) {
      return Future.value();
    }
    final job = _fetch().whenComplete(() => _inFlight = null);
    _inFlight = job;
    return job;
  }

  /// 받아서 목록을 바꾼다. 성공하면 true
  Future<bool> _fetch({bool markRemoved = true}) async {
    try {
      final list = sortMyDuesRounds(await _remote.fetchCurrent());
      _lastDone = _now();
      if (!mounted) return true;
      final ids = {for (final r in list) r.roundId};
      final removed = state.rounds.any((r) => !ids.contains(r.roundId));
      state = state.copyWith(
        loaded: true,
        rounds: list,
        removedSeq: removed && markRemoved ? state.removedSeq + 1 : null,
      );
      return true;
    } catch (_) {
      // 카드만 숨긴다 (보이던 것이 있으면 그대로 둔다)
      return false;
    }
  }

  /// 1차: 토스를 열었거나 계좌를 복사했다. 실패해도 송금을 막지 않고 조용히 한 번만 다시 시도한다 (멱등)
  Future<void> opened(int roundId) async {
    try {
      await _remote.opened(roundId);
    } catch (_) {
      try {
        await _remote.opened(roundId);
      } catch (_) {
        return;
      }
    }
    await load(force: true);
  }

  /// 2차: "송금했어요". 성공하면 카드가 목록에서 빠진다
  Future<MyDuesConfirmResult> confirm(int roundId) async {
    if (state.busyIds.contains(roundId)) return MyDuesConfirmResult.busy;
    state = state.copyWith(busyIds: {...state.busyIds, roundId});
    MyDuesConfirmResult result;
    try {
      await _remote.confirm(roundId);
      result = MyDuesConfirmResult.done;
    } catch (e) {
      switch (myDuesErrorKindOf(e)) {
        case MyDuesErrorKind.notTarget:
          // 대상이 아니라서 빠진 것이다: "송금 확인이 끝났어요"는 알리지 않는다
          await _fetch(markRemoved: false);
          result = MyDuesConfirmResult.notTarget;
        case MyDuesErrorKind.concurrent:
          result = MyDuesConfirmResult.concurrent;
        case MyDuesErrorKind.failed:
          result = MyDuesConfirmResult.failed;
        case MyDuesErrorKind.unknownOutcome:
          // 서버에 닿았는지 모른다: 목록을 다시 받아 그 회차가 빠졌으면 된 것이다
          if (await _fetchForCheck()) {
            result = state.rounds.any((r) => r.roundId == roundId)
                ? MyDuesConfirmResult.failed
                : MyDuesConfirmResult.done;
          } else {
            result = MyDuesConfirmResult.unknown;
          }
      }
    }
    if (mounted) {
      state = state.copyWith(busyIds: {...state.busyIds}..remove(roundId));
    }
    if (result == MyDuesConfirmResult.done) {
      // 받아 둔 목록이 이미 맞으면 다시 받지 않는다. 아니면 받고, 못 받아도 방금 처리한 카드는 뺀다
      final stillThere = state.rounds.any((r) => r.roundId == roundId);
      if (stillThere) {
        final ok = await _fetchForCheck();
        if (!ok && mounted) _removeLocally(roundId);
      }
    }
    return result;
  }

  Future<bool> _fetchForCheck() async {
    final running = _inFlight;
    if (running != null) await running;
    final job = _fetch().then((ok) => ok);
    return job;
  }

  void _removeLocally(int roundId) {
    state = state.copyWith(
      rounds: [
        for (final r in state.rounds)
          if (r.roundId != roundId) r,
      ],
      removedSeq: state.removedSeq + 1,
    );
  }
}

final myDuesProvider =
    StateNotifierProvider.autoDispose<MyDuesNotifier, MyDuesState>(
      (ref) => MyDuesNotifier(ref.watch(myDuesRemoteProvider)),
    );

/// 내 정보의 회비 내역. 실패하면 오류 상태가 되어 화면이 "다시 시도"를 보인다
final myDuesHistoryProvider =
    FutureProvider.autoDispose<List<MyDuesHistoryItem>>(
      (ref) => ref.watch(myDuesRemoteProvider).fetchHistory(),
    );
