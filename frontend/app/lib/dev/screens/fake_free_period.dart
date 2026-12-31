import 'dart:async';

import '../../features/free_period_admin/free_period_models.dart';
import '../../features/free_period_admin/free_period_provider.dart';
import '../../features/free_period_admin/free_period_remote.dart';

/// 갤러리와 테스트가 쓰는 "오늘" (서버 응답 머리글의 날짜 자리)
final DateTime fakeFreePeriodToday = DateTime(2026, 12, 22);

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

/// 갤러리와 테스트가 쓰는 기간: 진행 중 1개, 예정 2개, 지난 기간 2개
List<FreePeriod> fakeFreePeriods() => [
  FreePeriod(id: 4, start: _d(2026, 9, 1), end: _d(2026, 9, 7)),
  FreePeriod(id: 5, start: _d(2026, 11, 2), end: _d(2026, 11, 8)),
  FreePeriod(id: 1, start: _d(2026, 12, 20), end: _d(2026, 12, 27)),
  FreePeriod(id: 2, start: _d(2027, 1, 4), end: _d(2027, 1, 10)),
  FreePeriod(id: 3, start: _d(2027, 3, 1), end: _d(2027, 3, 7)),
];

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - 오류 목록([createErrors], [updateErrors], [deleteErrors], [fetchErrors])은 앞에서부터 한 번씩 그 호출을 그 오류로 실패시킨다
/// - [applyOnError]이면 쓰기가 실패(예: 연결 끊김)해도 서버에는 반영된 것으로 본다 (결과를 알 수 없는 오류 장면)
/// - [hangFetch], [hangWrite]이면 그 호출이 끝나지 않는다
/// - [noDateHeader]이면 서버의 오늘을 주지 않는다
class FakeFreePeriodRemote extends FreePeriodRemote {
  FakeFreePeriodRemote({
    List<FreePeriod>? periods,
    DateTime? today,
    this.noDateHeader = false,
    List<Object> fetchErrors = const [],
    List<Object> createErrors = const [],
    List<Object> updateErrors = const [],
    List<Object> deleteErrors = const [],
    this.applyOnError = false,
    this.hangFetch = false,
    this.hangWrite = false,
  }) : periods = periods ?? fakeFreePeriods(),
       today = today ?? fakeFreePeriodToday,
       fetchErrors = [...fetchErrors],
       createErrors = [...createErrors],
       updateErrors = [...updateErrors],
       deleteErrors = [...deleteErrors];

  List<FreePeriod> periods;
  DateTime today;
  bool noDateHeader;
  final List<Object> fetchErrors;
  final List<Object> createErrors;
  final List<Object> updateErrors;
  final List<Object> deleteErrors;
  bool applyOnError;
  bool hangFetch;
  bool hangWrite;
  int _nextId = 100;

  final List<String> calls = [];

  @override
  Future<FreePeriodList> fetch() async {
    calls.add('fetch');
    if (hangFetch) return Completer<FreePeriodList>().future;
    if (fetchErrors.isNotEmpty) throw fetchErrors.removeAt(0);
    final sorted = [...periods]..sort((a, b) => a.start.compareTo(b.start));
    return FreePeriodList(
      periods: sorted,
      serverToday: noDateHeader ? null : today,
    );
  }

  String _text(DateTime d) => '${d.year}-${d.month}-${d.day}';

  @override
  Future<FreePeriod> create(DateTime start, DateTime end) async {
    calls.add('create ${_text(start)} ${_text(end)}');
    if (hangWrite) return Completer<FreePeriod>().future;
    final created = FreePeriod(id: _nextId++, start: start, end: end);
    if (createErrors.isNotEmpty) {
      if (applyOnError) periods = [...periods, created];
      throw createErrors.removeAt(0);
    }
    periods = [...periods, created];
    return created;
  }

  @override
  Future<FreePeriod> update(int id, DateTime start, DateTime end) async {
    calls.add('update $id ${_text(start)} ${_text(end)}');
    if (hangWrite) return Completer<FreePeriod>().future;
    final saved = FreePeriod(id: id, start: start, end: end);
    void apply() => periods = [
      for (final p in periods)
        if (p.id == id) saved else p,
    ];
    if (updateErrors.isNotEmpty) {
      if (applyOnError) apply();
      throw updateErrors.removeAt(0);
    }
    apply();
    return saved;
  }

  @override
  Future<void> delete(int id) async {
    calls.add('delete $id');
    if (hangWrite) return Completer<void>().future;
    void apply() => periods = [
      for (final p in periods)
        if (p.id != id) p,
    ];
    if (deleteErrors.isNotEmpty) {
      if (applyOnError) apply();
      throw deleteErrors.removeAt(0);
    }
    apply();
  }
}

/// 갤러리가 시작 상태를 정해 두려는 자유활동 기간 화면 (불러오기는 하지 않는다. 쓰기는 [FakeFreePeriodRemote]를 거친다)
class PresetFreePeriodNotifier extends FreePeriodNotifier {
  PresetFreePeriodNotifier({
    required FreePeriodRemote remote,
    required FreePeriodState initial,
  }) : super(remote) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}
