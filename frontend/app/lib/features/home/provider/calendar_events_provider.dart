import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/calendar_api.dart';
import '../model/calendar_event_model.dart';
import '../model/participation_model.dart';
import 'auth_provider.dart';

/// 달력의 행사 (임원이 올린 일정). 달마다 결과를 캐시한다.
/// (`GET /calendar`, `POST /admin/calendar`, `DELETE /admin/calendar/{id}`).
class CalendarEventsState {
  const CalendarEventsState({
    this.months = const {},
    this.loading = const {},
    this.errors = const {},
  });

  final Map<String, List<CalendarEvent>> months;
  final Set<String> loading;
  final Map<String, Object> errors;

  List<CalendarEvent>? of(DateTime month) => months[monthKey(month)];
  bool isLoading(DateTime month) => loading.contains(monthKey(month));
  Object? errorOf(DateTime month) => errors[monthKey(month)];

  CalendarEventsState copyWith({
    Map<String, List<CalendarEvent>>? months,
    Set<String>? loading,
    Map<String, Object>? errors,
  }) => CalendarEventsState(
    months: months ?? this.months,
    loading: loading ?? this.loading,
    errors: errors ?? this.errors,
  );
}

class CalendarEventsNotifier extends StateNotifier<CalendarEventsState> {
  CalendarEventsNotifier() : super(const CalendarEventsState());

  final Map<String, int> _seq = {};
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

  /// [ParticipationNotifier.loadMonth]와 같은 규칙 (캐시, 중복 요청 없음, 늦은 응답 무시)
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
      final raw = await CalendarApi.getEvents(month.year, month.month);
      if (_seq[key] != seq) return;
      state = state.copyWith(
        months: {
          ...state.months,
          key: [for (final json in raw) CalendarEvent.fromJson(json)],
        },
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

  /// 마지막 추가나 삭제가 실패한 이유 (안내 문구를 고르는 데 쓴다)
  Object? lastError;

  /// 행사 추가 (임원). 성공하면 true이고 그 달을 다시 받는다
  Future<bool> create(String title, DateTime day, String? memo) async {
    try {
      await CalendarApi.create(title, serverDate(day), memo);
    } catch (e) {
      lastError = e;
      return false;
    }
    await loadMonth(DateTime(day.year, day.month, 1), refresh: true);
    return true;
  }

  /// 행사 삭제 (임원). 성공하면 true이고 그 달을 다시 받는다
  Future<bool> delete(CalendarEvent event) async {
    try {
      await CalendarApi.delete(event.id);
    } catch (e) {
      lastError = e;
      return false;
    }
    await loadMonth(
      DateTime(event.date.year, event.date.month, 1),
      refresh: true,
    );
    return true;
  }
}

final calendarEventsProvider =
    StateNotifierProvider<CalendarEventsNotifier, CalendarEventsState>((ref) {
      ref.watch(authProvider.select((state) => state.user?.id));
      return CalendarEventsNotifier();
    });
