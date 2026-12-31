import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/participation_api.dart';
import '../model/participation_model.dart';
import 'auth_provider.dart';

/// 달력 탭의 내 참여 기록. 달마다 결과를 캐시한다.
class ParticipationState {
  const ParticipationState({
    this.months = const {},
    this.loading = const {},
    this.errors = const {},
    this.today,
  });

  /// 받아 둔 달 (키는 [monthKey])
  final Map<String, ParticipationMonth> months;

  /// 지금 처음 받는 중인 달 (이미 받아 둔 달의 조용한 갱신은 들어가지 않는다)
  final Set<String> loading;

  /// 처음 받으려다 실패한 달 (문구는 화면이 [ErrorMessages]로 만든다). 받아 둔 달의 갱신 실패는 들어가지 않는다
  final Map<String, Object> errors;

  /// 서버의 오늘 (가장 최근 응답). 아직 받은 것이 없으면 null
  final DateTime? today;

  ParticipationMonth? of(DateTime month) => months[monthKey(month)];
  bool isLoading(DateTime month) => loading.contains(monthKey(month));
  Object? errorOf(DateTime month) => errors[monthKey(month)];

  ParticipationState copyWith({
    Map<String, ParticipationMonth>? months,
    Set<String>? loading,
    Map<String, Object>? errors,
    DateTime? today,
  }) => ParticipationState(
    months: months ?? this.months,
    loading: loading ?? this.loading,
    errors: errors ?? this.errors,
    today: today ?? this.today,
  );
}

class ParticipationNotifier extends StateNotifier<ParticipationState> {
  ParticipationNotifier() : super(const ParticipationState());

  /// 달마다 가장 최근에 시작한 요청만 결과를 반영한다 (늦게 온 옛 응답이 덮어쓰지 않는다)
  final Map<String, int> _seq = {};

  /// 지금 받는 중인 달 (월 이동 중 같은 달을 중복으로 요청하지 않는다)
  final Set<String> _inFlight = {};

  /// [month]만 남기고 다른 달의 받아 둔 결과를 버린다. 앱이 다시 앞으로 오거나 탭이 다시 보이거나 당겨서 새로고침할 때
  /// 쓴다: 다른 달의 캐시는 오래됐을 수 있어서, 그 달로 가면 새로 받는다
  void keepOnly(DateTime month) {
    final key = monthKey(month);
    state = state.copyWith(
      months: {
        for (final e in state.months.entries)
          if (e.key == key) e.key: e.value,
      },
      errors: {
        for (final e in state.errors.entries)
          if (e.key == key) e.key: e.value,
      },
    );
  }

  /// [month]의 기록을 한 번 요청한다 (`from`=**앞 달** 1일, `to`=그 달 말일. 서버가 받는 최대 62일 안이다).
  /// 앞 달부터 받는 것은 앞 달 활동에 이 달의 날짜를 미리 이월했는지 알기 위해서이다 (요청 수는 그대로 하나다)
  ///
  /// - 이미 받아 둔 달은 [refresh]가 아니면 다시 요청하지 않는다 (캐시를 그대로 쓴다)
  /// - 같은 달을 받는 중이면 [refresh]가 아니면 다시 요청하지 않는다
  /// - [refresh]이면 받는 중이어도 새로 요청하고, 그 전의 응답은 버린다. 이미 받아 둔 달이면 화면은 그대로 두고
  ///   조용히 바꾼다. 실패해도 받아 둔 기록은 그대로다
  Future<void> loadMonth(DateTime month, {bool refresh = false}) async {
    final key = monthKey(month);
    final cached = state.months.containsKey(key);
    if (!refresh && (cached || _inFlight.contains(key))) return;

    final seq = (_seq[key] ?? 0) + 1;
    _seq[key] = seq;
    _inFlight.add(key);
    if (!cached) {
      state = state.copyWith(
        loading: {...state.loading, key},
        errors: {...state.errors}..remove(key),
      );
    }
    try {
      final first = DateTime(month.year, month.month - 1, 1);
      final last = DateTime(month.year, month.month + 1, 0);
      final data = await ParticipationApi.getMine(
        serverDate(first),
        serverDate(last),
      );
      if (_seq[key] != seq) return;
      final received = ParticipationMonth.fromResponse(
        data,
        month.year,
        month.month,
      );
      state = state.copyWith(
        months: {...state.months, key: received},
        today: received.today,
        loading: {...state.loading}..remove(key),
        errors: {...state.errors}..remove(key),
      );
    } catch (e) {
      if (_seq[key] != seq) return;
      state = state.copyWith(
        loading: {...state.loading}..remove(key),
        errors: state.months.containsKey(key)
            ? state.errors
            : {...state.errors, key: e},
      );
    } finally {
      if (_seq[key] == seq) _inFlight.remove(key);
    }
  }
}

/// 로그인한 사용자가 바뀌면 새로 만들어진다 (다른 사람의 기록이 잠깐이라도 보이지 않게)
final participationProvider =
    StateNotifierProvider<ParticipationNotifier, ParticipationState>((ref) {
      ref.watch(authProvider.select((state) => state.user?.id));
      return ParticipationNotifier();
    });
