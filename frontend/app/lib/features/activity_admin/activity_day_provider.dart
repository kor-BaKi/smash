import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/error_messages.dart';
import '../../core/api/activity_admin_api.dart';
import '../../core/api/api_client.dart';
import '../home/model/activity_admin_model.dart';
import 'activity_day_model.dart';

enum DayPhase {
  /// 처음 불러오는 중
  loading,

  /// 그 날짜의 활동을 받았다 (없을 수도 있다)
  ready,

  /// 불러오지 못했다 (다시 시도)
  failed,
}

/// 활동 하나를 바꾼 결과. 화면은 이것으로 안내를 고른다
enum DayActionResult {
  /// 바뀌었다
  done,

  /// 요청은 실패했지만 서버를 다시 받아 보니 원하는 값으로 바뀌어 있었다 (응답만 놓쳤다)
  doneAfterError,

  /// 바꾸지 못했고 서버를 다시 받아 보니 서버의 값은 그대로이다
  failed,

  /// 바꾸지 못했고 서버 상태도 확인하지 못했다
  unverified,

  /// 이미 처리 중이거나 없는 활동이라 아무것도 하지 않았다
  ignored,
}

class ActivityDayState {
  const ActivityDayState({
    this.phase = DayPhase.loading,
    this.selectedDate,
    this.serverToday,
    this.activities = const [],
    this.busyIds = const {},
    this.loadError,
    this.lastMessage,
  });

  final DayPhase phase;

  /// 지금 보는 날짜 (처음에는 서버가 정한 오늘)
  final DateTime? selectedDate;

  /// 서버가 정한 오늘 (응답을 받으면 알게 된다)
  final DateTime? serverToday;
  final List<ActivitySummaryItem> activities;

  /// 바꾸는 중인 활동 (이 활동의 단추는 눌러지지 않는다)
  final Set<int> busyIds;
  final Object? loadError;

  /// 마지막으로 서버가 거절한 이유 (한글 문구)
  final String? lastMessage;

  bool get isToday => sameDay(selectedDate, serverToday);

  /// 지금 보는 날짜가 서버의 오늘보다 뒤인가 (활동은 그날에 만들어진다)
  bool get isFuture {
    final d = selectedDate;
    final t = serverToday;
    return d != null && t != null && d.isAfter(t);
  }

  /// 지금 보는 날짜가 서버의 오늘보다 앞인가 (지난 날짜). 서버의 오늘을 모르면 false
  bool get isPast {
    final d = selectedDate;
    final t = serverToday;
    return d != null && t != null && d.isBefore(t);
  }

  /// 활동을 취소, 복구, 전환할 수 있는가. 서버가 준 오늘이 있고 지난 날짜가 아닐 때만 true이다
  /// (지난 활동의 보장 횟수와 출석 기록이 실수로 바뀌지 않게 앱에서 막는다. 서버의 오늘을 아직 모르면 막아 둔다)
  bool get canChange => serverToday != null && !isPast;

  ActivitySummaryItem? activityById(int id) {
    for (final a in activities) {
      if (a.activityId == id) return a;
    }
    return null;
  }

  ActivityDayState copyWith({
    DayPhase? phase,
    DateTime? selectedDate,
    DateTime? serverToday,
    List<ActivitySummaryItem>? activities,
    Set<int>? busyIds,
    Object? loadError,
    bool clearLoadError = false,
    String? lastMessage,
    bool clearLastMessage = false,
  }) {
    return ActivityDayState(
      phase: phase ?? this.phase,
      selectedDate: selectedDate ?? this.selectedDate,
      serverToday: serverToday ?? this.serverToday,
      activities: activities ?? this.activities,
      busyIds: busyIds ?? this.busyIds,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
    );
  }
}

/// 서버가 응답 머리글에 적은 시각(UTC)을 한국 날짜로 (읽을 수 없으면 null). 오늘 활동이 없는 날에도 서버의 오늘을 알려고 쓴다
DateTime? serverDayFromHeader(String? dateHeader) {
  if (dateHeader == null) return null;
  try {
    final utc = HttpDate.parse(dateHeader);
    final kst = utc.add(const Duration(hours: 9));
    return DateTime(kst.year, kst.month, kst.day);
  } catch (_) {
    return null;
  }
}

/// 날짜별 활동 관리. 서버 호출은 [ActivityAdminApi]와 같은 경로와 값이다
/// (`GET /admin/activities`는 날짜가 없으면 서버의 오늘이고, 응답 머리글로 서버의 오늘도 안다. `PATCH /admin/activities/{id}`).
/// 취소와 유형 전환은 값을 직접 정해서 보내므로(토글이 아니다) 실패 뒤에 다시 보내도 안전하다.
class ActivityDayNotifier extends StateNotifier<ActivityDayState> {
  ActivityDayNotifier() : super(const ActivityDayState());

  int _seq = 0;

  /// 날짜를 받는다. [date]가 없으면 서버의 오늘을 받는다. [silent]이면 보이던 내용을 그대로 두고 조용히 바꾼다.
  /// 늦게 온 응답이 나중에 고른 날짜를 덮지 않는다 (마지막 요청만 반영)
  Future<void> load({DateTime? date, bool silent = false}) async {
    final seq = ++_seq;
    if (!silent) {
      state = state.copyWith(
        phase: DayPhase.loading,
        selectedDate: date,
        clearLoadError: true,
      );
    }
    try {
      final response = await ApiClient.instance.get<dynamic>(
        '/admin/activities',
        queryParameters: date == null ? null : {'date': serverDateText(date)},
      );
      if (seq != _seq) return;
      final items =
          ((response.data as Map)['data'] as List)
              .map(
                (e) => ActivitySummaryItem.fromJson(e as Map<String, dynamic>),
              )
              .toList()
            ..sort((a, b) => a.groupLabel.compareTo(b.groupLabel));
      final headerDay = serverDayFromHeader(response.headers.value('date'));
      final itemDay = items.isEmpty
          ? null
          : parseServerDay(items.first.activityDate);
      final today = date == null
          ? (itemDay ?? headerDay)
          : (headerDay ?? state.serverToday);
      state = state.copyWith(
        phase: DayPhase.ready,
        selectedDate: date ?? itemDay ?? headerDay ?? state.selectedDate,
        serverToday: today,
        activities: items,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (silent && state.phase == DayPhase.ready) return;
      state = state.copyWith(phase: DayPhase.failed, loadError: e);
    }
  }

  /// 서버의 오늘로
  Future<void> openToday() => load();

  Future<void> openDate(DateTime date) =>
      load(date: DateTime(date.year, date.month, date.day));

  /// 보던 날짜를 조용히 다시 받는다 (당겨서 새로고침, 앱 복귀)
  Future<void> refresh() async {
    if (state.phase != DayPhase.ready || state.busyIds.isNotEmpty) return;
    await load(date: state.selectedDate, silent: true);
  }

  Future<void> retry() => load(date: state.selectedDate);

  int? _statusOf(Object e) => e is DioException ? e.response?.statusCode : null;

  /// 활동을 취소하거나 복구한다 (확인은 부르는 쪽이 먼저 받는다)
  Future<DayActionResult> setCancelled(int activityId, bool cancelled) =>
      _change(
        activityId,
        (a) => a.isCancelled == cancelled,
        () =>
            ActivityAdminApi.updateActivity(activityId, isCancelled: cancelled),
      );

  /// 정규와 자유를 바꾼다 (확인은 부르는 쪽이 먼저 받는다)
  Future<DayActionResult> setType(int activityId, String type) => _change(
    activityId,
    (a) => a.activityType == type,
    () => ActivityAdminApi.updateActivity(activityId, activityType: type),
  );

  Future<DayActionResult> _change(
    int id,
    bool Function(ActivitySummaryItem) matches,
    Future<void> Function() request,
  ) async {
    if (!state.canChange ||
        state.busyIds.contains(id) ||
        state.activityById(id) == null) {
      return DayActionResult.ignored;
    }
    state = state.copyWith(
      busyIds: {...state.busyIds, id},
      clearLastMessage: true,
    );
    var requestFailed = false;
    Object? error;
    try {
      await request();
    } catch (e) {
      requestFailed = true;
      error = e;
    }
    // 끝나면 서버의 값을 받아 화면을 맞춘다 (실패했어도 서버에서는 바뀌었을 수 있다)
    final reloaded = await _reload();
    state = state.copyWith(busyIds: {...state.busyIds}..remove(id));
    if (!requestFailed) return DayActionResult.done;
    final status = _statusOf(error!);
    if (ErrorMessages.isConcurrent(error)) {
      state = state.copyWith(lastMessage: ErrorMessages.concurrent);
      return DayActionResult.failed;
    }
    if (!reloaded) return DayActionResult.unverified;
    final now = state.activityById(id);
    if (now != null && matches(now)) return DayActionResult.doneAfterError;
    if (status == 404 || status == 400) {
      state = state.copyWith(lastMessage: '활동을 바꾸지 못했어요. 활동이 바뀌었을 수 있어요.');
    }
    return DayActionResult.failed;
  }

  /// 보던 날짜를 다시 받는다. 받았으면 true
  Future<bool> _reload() async {
    final seq = ++_seq;
    try {
      final date = state.selectedDate;
      final response = await ApiClient.instance.get<dynamic>(
        '/admin/activities',
        queryParameters: date == null ? null : {'date': serverDateText(date)},
      );
      if (seq != _seq) return true;
      final items =
          ((response.data as Map)['data'] as List)
              .map(
                (e) => ActivitySummaryItem.fromJson(e as Map<String, dynamic>),
              )
              .toList()
            ..sort((a, b) => a.groupLabel.compareTo(b.groupLabel));
      final headerDay = serverDayFromHeader(response.headers.value('date'));
      state = state.copyWith(
        activities: items,
        phase: DayPhase.ready,
        serverToday: headerDay,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

final activityDayProvider =
    StateNotifierProvider.autoDispose<ActivityDayNotifier, ActivityDayState>(
      (ref) => ActivityDayNotifier(),
    );
