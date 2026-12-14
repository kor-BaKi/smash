import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/attendance_api.dart';
import '../../core/api/availability_api.dart';
import '../home/model/attendance_model.dart';
import '../home/model/availability_model.dart';
import 'activity_day_provider.dart' show serverDayFromHeader;

enum LoadStatus { idle, loading, ready, failed }

/// 한 구역(조별, 미달, 타조참)의 불러오기 상태. 이전 값은 다시 받는 동안에도 남긴다
class Section<T> {
  const Section({this.status = LoadStatus.idle, this.data, this.error});

  final LoadStatus status;
  final T? data;
  final Object? error;

  Section<T> loading() => Section(status: LoadStatus.loading, data: data);
}

enum AttendanceTab { group, shortfall, otherGroup }

class AttendanceViewState {
  const AttendanceViewState({
    required this.year,
    required this.month,
    this.serverMonth,
    this.groups = const Section(),
    this.selectedGroupId,
    this.group = const Section(),
    this.shortfall = const Section(),
    this.otherGroup = const Section(),
    this.tab = AttendanceTab.group,
  });

  final int year;
  final int month;

  /// 서버가 알려 준 이번 달 (응답 머리글의 시각). 알기 전에는 null
  final DateTime? serverMonth;
  final Section<List<GroupItem>> groups;
  final int? selectedGroupId;
  final Section<GroupAttendance> group;
  final Section<List<ShortfallMember>> shortfall;
  final Section<List<OtherGroupMember>> otherGroup;
  final AttendanceTab tab;

  /// 서버의 이번 달보다 뒤로는 가지 않는다 (서버의 달을 모르면 넘어갈 수 있게 둔다)
  bool get canGoNext {
    final s = serverMonth;
    if (s == null) return true;
    return DateTime(year, month).isBefore(DateTime(s.year, s.month));
  }

  AttendanceViewState copyWith({
    int? year,
    int? month,
    DateTime? serverMonth,
    Section<List<GroupItem>>? groups,
    int? selectedGroupId,
    Section<GroupAttendance>? group,
    Section<List<ShortfallMember>>? shortfall,
    Section<List<OtherGroupMember>>? otherGroup,
    AttendanceTab? tab,
  }) {
    return AttendanceViewState(
      year: year ?? this.year,
      month: month ?? this.month,
      serverMonth: serverMonth ?? this.serverMonth,
      groups: groups ?? this.groups,
      selectedGroupId: selectedGroupId ?? this.selectedGroupId,
      group: group ?? this.group,
      shortfall: shortfall ?? this.shortfall,
      otherGroup: otherGroup ?? this.otherGroup,
      tab: tab ?? this.tab,
    );
  }
}

/// 출석 현황. 서버 호출은 [AttendanceApi]와 같다 (`GET /admin/attendance`, `/shortfall`, `/other-group`)와 `GET /groups`.
/// 구역마다 요청 번호를 두어 늦게 도착한 이전 달/조의 응답이 지금 보는 값을 덮지 않는다
class AttendanceNotifier extends StateNotifier<AttendanceViewState> {
  AttendanceNotifier(DateTime initialMonth)
    : super(
        AttendanceViewState(year: initialMonth.year, month: initialMonth.month),
      );

  int _groupsSeq = 0;
  int _groupSeq = 0;
  int _shortfallSeq = 0;
  int _otherSeq = 0;

  /// 처음 열 때: 조 목록과 이번 달의 세 구역을 받는다
  Future<void> start() async {
    await Future.wait([loadGroups(), _loadShortfall(), _loadOtherGroup()]);
  }

  Future<void> loadGroups() async {
    final seq = ++_groupsSeq;
    state = state.copyWith(groups: state.groups.loading());
    try {
      final data = await AvailabilityApi.getGroups();
      if (seq != _groupsSeq) return;
      final groups = [
        for (final e in data) GroupItem.fromJson(e as Map<String, dynamic>),
      ];
      state = state.copyWith(
        groups: Section(status: LoadStatus.ready, data: groups),
      );
    } catch (e) {
      if (seq != _groupsSeq) return;
      state = state.copyWith(
        groups: Section(
          status: LoadStatus.failed,
          error: e,
          data: state.groups.data,
        ),
      );
    }
  }

  Future<void> _loadShortfall() async {
    final seq = ++_shortfallSeq;
    final year = state.year, month = state.month;
    state = state.copyWith(shortfall: state.shortfall.loading());
    try {
      final response = await ApiClient.instance.get<dynamic>(
        '/admin/attendance/shortfall',
        queryParameters: {'year': year, 'month': month},
      );
      if (seq != _shortfallSeq) return;
      _noteServerMonth(response);
      final list = [
        for (final e in (response.data as Map)['data'] as List)
          ShortfallMember.fromJson(e as Map<String, dynamic>),
      ]..sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(
        shortfall: Section(status: LoadStatus.ready, data: list),
      );
    } catch (e) {
      if (seq != _shortfallSeq) return;
      state = state.copyWith(
        shortfall: Section(status: LoadStatus.failed, error: e),
      );
    }
  }

  Future<void> _loadOtherGroup() async {
    final seq = ++_otherSeq;
    final year = state.year, month = state.month;
    state = state.copyWith(otherGroup: state.otherGroup.loading());
    try {
      final data = await AttendanceApi.getOtherGroup(year: year, month: month);
      if (seq != _otherSeq) return;
      final list = [
        for (final e in data)
          OtherGroupMember.fromJson(e as Map<String, dynamic>),
      ]..sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(
        otherGroup: Section(status: LoadStatus.ready, data: list),
      );
    } catch (e) {
      if (seq != _otherSeq) return;
      state = state.copyWith(
        otherGroup: Section(status: LoadStatus.failed, error: e),
      );
    }
  }

  Future<void> _loadGroupAttendance() async {
    final id = state.selectedGroupId;
    if (id == null) return;
    final seq = ++_groupSeq;
    final year = state.year, month = state.month;
    state = state.copyWith(group: state.group.loading());
    try {
      final data = await AttendanceApi.getAttendance(
        groupId: id,
        year: year,
        month: month,
      );
      if (seq != _groupSeq) return;
      final att = GroupAttendance.fromJson(data);
      final sorted = [...att.members]..sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(
        group: Section(
          status: LoadStatus.ready,
          data: GroupAttendance(
            groupId: att.groupId,
            groupLabel: att.groupLabel,
            year: att.year,
            month: att.month,
            guaranteedCount: att.guaranteedCount,
            members: sorted,
          ),
        ),
      );
    } catch (e) {
      if (seq != _groupSeq) return;
      state = state.copyWith(
        group: Section(status: LoadStatus.failed, error: e),
      );
    }
  }

  void _noteServerMonth(Response<dynamic> response) {
    final day = serverDayFromHeader(response.headers.value('date'));
    if (day != null && state.serverMonth == null) {
      state = state.copyWith(serverMonth: DateTime(day.year, day.month));
    }
  }

  void selectTab(AttendanceTab tab) => state = state.copyWith(tab: tab);

  Future<void> selectGroup(int groupId) {
    if (state.selectedGroupId == groupId) return Future.value();
    state = state.copyWith(selectedGroupId: groupId);
    return _loadGroupAttendance();
  }

  /// 월을 옮긴다. 이전 월의 응답은 요청 번호로 걸러진다
  Future<void> changeMonth(int delta) {
    if (delta > 0 && !state.canGoNext) return Future.value();
    final next = DateTime(state.year, state.month + delta);
    state = state.copyWith(year: next.year, month: next.month);
    return Future.wait([
      _loadShortfall(),
      _loadOtherGroup(),
      if (state.selectedGroupId != null) _loadGroupAttendance(),
    ]);
  }

  Future<void> retryGroups() => loadGroups();
  Future<void> retryGroup() => _loadGroupAttendance();
  Future<void> retryShortfall() => _loadShortfall();
  Future<void> retryOtherGroup() => _loadOtherGroup();

  /// 당겨서 새로고침, 앱 복귀: 보던 달을 모두 다시 받는다
  Future<void> refresh() => Future.wait([
    if (state.groups.status == LoadStatus.failed) loadGroups(),
    _loadShortfall(),
    _loadOtherGroup(),
    if (state.selectedGroupId != null) _loadGroupAttendance(),
  ]);
}

final attendanceViewProvider =
    StateNotifierProvider.autoDispose<AttendanceNotifier, AttendanceViewState>(
      (ref) => AttendanceNotifier(DateTime.now()),
    );
