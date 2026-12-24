import '../../features/home/model/calendar_event_model.dart';
import '../../features/home/model/participation_model.dart';
import '../../features/home/provider/calendar_events_provider.dart';
import '../../features/home/provider/participation_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 내 참여 기록. 서버를 건드리지 않는다.
///
/// - 시작 상태는 [initial]이다. [monthBuilder]가 있으면 처음 보는 달(받아 둔 것이 없는 달)을 그 값으로 채운다
///   (갤러리에서 달을 넘겨 볼 때). [onLoad]가 있으면 그것을 실행한다 (실패나 늦은 응답을 만들 때)
/// - 불러오기 호출은 [loadCalls]에 쌓인다 (달 키, 새로 고침 여부)
class FakeParticipationNotifier extends ParticipationNotifier {
  FakeParticipationNotifier({
    ParticipationState initial = const ParticipationState(),
    this.monthBuilder,
    this.onLoad,
  }) {
    state = initial;
  }

  final ParticipationMonth Function(DateTime month)? monthBuilder;
  final Future<void> Function(
    FakeParticipationNotifier self,
    DateTime month,
    bool refresh,
  )?
  onLoad;

  final List<(String month, bool refresh)> loadCalls = [];
  final List<String> keepOnlyCalls = [];

  /// 화면 밖에서 서버 값이 바뀐 것처럼 달 하나를 바꾼다
  void setMonth(DateTime month, ParticipationMonth data) {
    state = state.copyWith(months: {...state.months, monthKey(month): data});
  }

  /// 서버의 오늘을 받은 것처럼 바꾼다
  void setToday(DateTime today) => state = state.copyWith(today: today);

  void setError(DateTime month, Object error) {
    state = state.copyWith(
      loading: {...state.loading}..remove(monthKey(month)),
      errors: {...state.errors, monthKey(month): error},
    );
  }

  @override
  void keepOnly(DateTime month) {
    keepOnlyCalls.add(monthKey(month));
    super.keepOnly(month);
  }

  @override
  Future<void> loadMonth(DateTime month, {bool refresh = false}) async {
    final key = monthKey(month);
    loadCalls.add((key, refresh));
    if (onLoad != null) return onLoad!(this, month, refresh);
    if (!refresh && state.months.containsKey(key)) return;
    final builder = monthBuilder;
    if (builder != null) setMonth(month, builder(month));
  }
}

/// 가짜 행사 (임원이 올린 일정). [FakeParticipationNotifier]와 같은 방식이다
class FakeCalendarEventsNotifier extends CalendarEventsNotifier {
  FakeCalendarEventsNotifier({
    CalendarEventsState initial = const CalendarEventsState(),
    this.monthBuilder,
    this.onLoad,
    this.createResult = true,
    this.deleteResult = true,
  }) {
    state = initial;
  }

  final List<CalendarEvent> Function(DateTime month)? monthBuilder;
  final Future<void> Function(
    FakeCalendarEventsNotifier self,
    DateTime month,
    bool refresh,
  )?
  onLoad;

  bool createResult;
  bool deleteResult;

  /// 행사 추가를 가짜로 처리한다 (없으면 [createResult]를 바로 돌려준다. 진행 중 모습을 만들 때 쓴다)
  Future<bool> Function()? onCreate;

  final List<(String month, bool refresh)> loadCalls = [];
  final List<(String title, DateTime day, String? memo)> createCalls = [];
  final List<int> deleteCalls = [];

  void setMonth(DateTime month, List<CalendarEvent> events) {
    state = state.copyWith(months: {...state.months, monthKey(month): events});
  }

  @override
  Future<void> loadMonth(DateTime month, {bool refresh = false}) async {
    final key = monthKey(month);
    loadCalls.add((key, refresh));
    if (onLoad != null) return onLoad!(this, month, refresh);
    if (!refresh && state.months.containsKey(key)) return;
    final builder = monthBuilder;
    if (builder != null) setMonth(month, builder(month));
  }

  @override
  Future<bool> create(String title, DateTime day, String? memo) async {
    createCalls.add((title, day, memo));
    if (onCreate != null) return onCreate!();
    if (!createResult) return false;
    final month = DateTime(day.year, day.month, 1);
    setMonth(month, [
      ...(state.of(month) ?? const <CalendarEvent>[]),
      CalendarEvent(
        id: 900 + createCalls.length,
        title: title,
        date: day,
        memo: memo,
      ),
    ]);
    return true;
  }

  @override
  Future<bool> delete(CalendarEvent event) async {
    deleteCalls.add(event.id);
    if (!deleteResult) return false;
    final month = DateTime(event.date.year, event.date.month, 1);
    setMonth(month, [
      for (final e in state.of(month) ?? const <CalendarEvent>[])
        if (e.id != event.id) e,
    ]);
    return true;
  }
}
