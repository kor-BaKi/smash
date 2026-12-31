import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/attendance_api.dart';
import '../home/model/attendance_model.dart';
import '../home/model/availability_model.dart';
import '../home/model/guarantee_period.dart';
import '../home/provider/auth_provider.dart';
import 'activity_day_model.dart' show addDays, serverDateText;
import 'activity_day_provider.dart' show serverDayFromHeader;

enum LoadStatus { loading, ready, failed }

/// 한 구역(조별, 남은 횟수, 타조참)의 상태. 이전 값은 다시 받는 동안에도 남긴다
class Section<T> {
  const Section({this.status = LoadStatus.loading, this.data, this.error});
  const Section.ready(T this.data) : status = LoadStatus.ready, error = null;
  const Section.failed(this.error) : status = LoadStatus.failed, data = null;

  final LoadStatus status;
  final T? data;
  final Object? error;

  Section<T> loading() => Section(data: data);
}

enum AttendanceTab { group, shortfall, otherGroup }

class AttendanceViewState {
  const AttendanceViewState({
    this.phase = LoadStatus.loading,
    this.error,
    this.today,
    this.date,
    this.period,
    this.moving = false,
    this.moveFailures = 0,
    this.groups = const [],
    this.selectedGroupId,
    this.group = const Section(),
    this.shortfall = const Section(),
    this.otherGroup = const Section(),
    this.tab = AttendanceTab.group,
  });

  /// 화면 전체: 처음 기간을 알기 전에는 loading, 끝내 알지 못하면 failed
  final LoadStatus phase;
  final Object? error;

  /// 서버의 오늘 (응답 머리글)
  final DateTime? today;

  /// 보고 있는 기간을 부른 날짜. 세 조회가 모두 이 날짜를 보낸다
  final DateTime? date;
  final GuaranteePeriod? period;

  /// 다른 기간을 받는 중 (받을 때까지 보던 기간을 그대로 보인다)
  final bool moving;

  /// 기간을 옮기지 못한 횟수. 화면이 바뀐 것을 보고 알린다
  final int moveFailures;
  final List<GroupItem> groups;
  final int? selectedGroupId;
  final Section<GroupAttendance> group;
  final Section<List<ShortfallMember>> shortfall;
  final Section<List<OtherGroupMember>> otherGroup;
  final AttendanceTab tab;

  /// 끝난 기간에서만 다음으로 간다: 오늘이 든 기간이 마지막이다 (끝났는지는 서버가 판정한다)
  bool get canGoNext => period?.ended ?? false;

  AttendanceViewState copyWith({
    LoadStatus? phase,
    Object? error,
    DateTime? today,
    DateTime? date,
    GuaranteePeriod? period,
    bool? moving,
    int? moveFailures,
    List<GroupItem>? groups,
    int? selectedGroupId,
    Section<GroupAttendance>? group,
    Section<List<ShortfallMember>>? shortfall,
    Section<List<OtherGroupMember>>? otherGroup,
    AttendanceTab? tab,
  }) {
    return AttendanceViewState(
      phase: phase ?? this.phase,
      error: error ?? this.error,
      today: today ?? this.today,
      date: date ?? this.date,
      period: period ?? this.period,
      moving: moving ?? this.moving,
      moveFailures: moveFailures ?? this.moveFailures,
      groups: groups ?? this.groups,
      selectedGroupId: selectedGroupId ?? this.selectedGroupId,
      group: group ?? this.group,
      shortfall: shortfall ?? this.shortfall,
      otherGroup: otherGroup ?? this.otherGroup,
      tab: tab ?? this.tab,
    );
  }
}

/// 출석 현황. 서버 호출은 [AttendanceApi]뿐이다.
///
/// - 처음: 조 목록을 받으며 서버의 오늘을 알고, 그 날짜로 세 조회를 한 번에 부른다
/// - 기간은 응답에서 읽는다. 남은 횟수와 타조참은 목록이 비면 기간도 없어서, 늘 기간을 주는 조별 조회를 함께 부른다.
///   그래서 조 하나(내 조, 없으면 첫 조)를 처음부터 고른 채로 시작한다
/// - 이전과 다음은 시작일 하루 전, 끝일 하루 뒤를 보낸다. 세 응답이 다 오면 기간과 내용을 한꺼번에 바꾼다
/// - 새로 부르면 앞선 요청의 응답은 버린다. 옮기는 중에 또 누르면 이어서 옮긴다
class AttendanceNotifier extends StateNotifier<AttendanceViewState> {
  AttendanceNotifier({this.myGroupId}) : super(const AttendanceViewState());

  final int? myGroupId;

  int _viewSeq = 0;
  int _groupSeq = 0;
  int _shortfallSeq = 0;
  int _otherSeq = 0;

  /// 세 구역을 함께 받는 중인 날짜 (없으면 null)
  DateTime? _loading;

  /// 옮기는 중에 또 누른 칸 수. 도착한 기간에서 이어서 옮긴다 (이전은 음수)
  int _queued = 0;

  /// 처음 열 때와 전체 다시 시도
  Future<void> start() async {
    final seq = ++_viewSeq;
    state = AttendanceViewState(tab: state.tab);
    try {
      final (:groups, :dateHeader) = await AttendanceApi.getGroups();
      if (!mounted || seq != _viewSeq) return;
      final today = serverDayFromHeader(dateHeader);
      // 자기 시계로 대신하지 않는다
      if (today == null) throw const FormatException('date header');
      final items = [
        for (final e in groups) GroupItem.fromJson(e as Map<String, dynamic>),
      ];
      if (items.isEmpty) {
        state = state.copyWith(phase: LoadStatus.ready, today: today);
        return;
      }
      final mine = items.where((g) => g.id == myGroupId).firstOrNull;
      state = state.copyWith(
        groups: items,
        today: today,
        selectedGroupId: (mine ?? items.first).id,
      );
      await _load(today);
    } catch (e) {
      if (!mounted || seq != _viewSeq) return;
      state = state.copyWith(phase: LoadStatus.failed, error: e);
    }
  }

  Future<Section<T>> _try<T>(Future<T> Function() fetch) async {
    try {
      return Section.ready(await fetch());
    } catch (e) {
      return Section.failed(e);
    }
  }

  Future<Section<GroupAttendance>> _fetchGroup(DateTime date, int groupId) =>
      _try(
        () async => GroupAttendance.fromJson(
          await AttendanceApi.getAttendance(
            groupId: groupId,
            date: serverDateText(date),
          ),
        ),
      );

  Future<Section<List<ShortfallMember>>> _fetchShortfall(DateTime date) => _try(
    () async => ShortfallMember.listFromJson(
      await AttendanceApi.getShortfall(serverDateText(date)),
    ),
  );

  Future<Section<List<OtherGroupMember>>> _fetchOther(DateTime date) => _try(
    () async => OtherGroupMember.listFromJson(
      await AttendanceApi.getOtherGroup(serverDateText(date)),
    ),
  );

  /// [date]가 든 기간의 세 구역을 받아 한꺼번에 바꾼다
  Future<void> _load(DateTime date) async {
    final groupId = state.selectedGroupId;
    if (groupId == null) return;
    final seq = ++_viewSeq;
    _loading = date;
    final (group, shortfall, other) = await (
      _fetchGroup(date, groupId),
      _fetchShortfall(date),
      _fetchOther(date),
    ).wait;
    if (!mounted || seq != _viewSeq) return;

    final period =
        group.data?.period ??
        shortfall.data?.firstOrNull?.period ??
        other.data?.firstOrNull?.period;
    if (period == null) {
      // 어느 기간인지 모른다: 보던 기간이 있으면 그대로 둔다
      final moving = state.moving;
      _loading = null;
      _queued = 0;
      state = state.period == null
          ? state.copyWith(phase: LoadStatus.failed, error: group.error)
          : state.copyWith(
              moving: false,
              moveFailures: state.moveFailures + (moving ? 1 : 0),
            );
      return;
    }
    if (_queued != 0) {
      final step = _queued.sign;
      _queued -= step;
      if (step < 0 || period.ended) return _go(period, step);
      _queued = 0;
    }

    // 다시 받기가 한 구역에서 실패하면 보던 값을 둔다. 다른 기간의 값은 남기지 않는다
    final same = state.period?.sameAs(period) ?? false;
    Section<T> keep<T>(Section<T> old, Section<T> fresh) =>
        same && fresh.status == LoadStatus.failed && old.data != null
        ? Section.ready(old.data as T)
        : fresh;
    _loading = null;
    _groupSeq++;
    _shortfallSeq++;
    _otherSeq++;
    state = state.copyWith(
      phase: LoadStatus.ready,
      date: date,
      period: period,
      moving: false,
      group: state.group.data?.groupId == groupId
          ? keep(state.group, group)
          : group,
      shortfall: keep(state.shortfall, shortfall),
      otherGroup: keep(state.otherGroup, other),
    );
  }

  /// 시작일 하루 전 또는 끝일 하루 뒤가 든 기간으로
  Future<void> _go(GuaranteePeriod from, int step) =>
      _load(step < 0 ? addDays(from.start, -1) : addDays(from.end, 1));

  /// 이전(-1), 다음(1) 기간으로 옮긴다
  Future<void> move(int step) {
    final period = state.period;
    if (period == null) return Future.value();
    if (state.moving) {
      _queued += step;
      return Future.value();
    }
    if (step > 0 && !state.canGoNext) return Future.value();
    state = state.copyWith(moving: true);
    return _go(period, step);
  }

  void selectTab(AttendanceTab tab) => state = state.copyWith(tab: tab);

  Future<void> selectGroup(int groupId) {
    if (state.selectedGroupId == groupId) return Future.value();
    state = state.copyWith(selectedGroupId: groupId);
    // 세 구역을 받는 중이면 새 조로 다시 받는다 (앞 요청에는 이전 조가 들어 있다)
    final loading = _loading;
    return loading == null ? retryGroup() : _load(loading);
  }

  Future<void> retryGroup() async {
    final date = state.date, id = state.selectedGroupId;
    if (date == null || id == null) return;
    final seq = ++_groupSeq;
    state = state.copyWith(group: state.group.loading());
    final result = await _fetchGroup(date, id);
    if (mounted && seq == _groupSeq) state = state.copyWith(group: result);
  }

  Future<void> retryShortfall() async {
    final date = state.date;
    if (date == null) return;
    final seq = ++_shortfallSeq;
    state = state.copyWith(shortfall: state.shortfall.loading());
    final result = await _fetchShortfall(date);
    if (mounted && seq == _shortfallSeq) {
      state = state.copyWith(shortfall: result);
    }
  }

  Future<void> retryOtherGroup() async {
    final date = state.date;
    if (date == null) return;
    final seq = ++_otherSeq;
    state = state.copyWith(otherGroup: state.otherGroup.loading());
    final result = await _fetchOther(date);
    if (mounted && seq == _otherSeq) state = state.copyWith(otherGroup: result);
  }

  /// 당겨서 새로고침, 앱 복귀, 회차가 바뀐 뒤: 보던 기간(옮기는 중이면 가려던 기간)을 다시 받는다
  Future<void> refresh() {
    final date = _loading ?? state.date;
    if (date != null) return _load(date);
    return state.phase == LoadStatus.loading ? Future.value() : start();
  }
}

final attendanceViewProvider =
    StateNotifierProvider.autoDispose<AttendanceNotifier, AttendanceViewState>(
      (ref) =>
          AttendanceNotifier(myGroupId: ref.read(authProvider).user?.groupId),
    );
