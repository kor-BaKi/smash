import 'dart:async';

import '../../features/semester_admin/semester_admin_models.dart';
import '../../features/semester_admin/semester_admin_provider.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import '../../features/semester_admin/semester_current.dart';

/// 갤러리와 테스트가 쓰는 "오늘" (서버 응답 머리글의 날짜 자리)
final DateTime fakeSemesterToday = DateTime(2026, 12, 22);

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

/// 갤러리와 테스트가 쓰는 학기: 진행 중 1개, 예정 1개, 지난 학기 2개
List<AdminSemester> fakeSemesters() => [
  AdminSemester(
    id: 4,
    start: _d(2025, 9, 1),
    end: _d(2025, 12, 19),
    status: SemesterStatus.ended,
  ),
  AdminSemester(
    id: 1,
    start: _d(2026, 3, 2),
    end: _d(2026, 6, 19),
    status: SemesterStatus.ended,
  ),
  AdminSemester(
    id: 2,
    start: _d(2026, 9, 1),
    end: _d(2026, 12, 31),
    status: SemesterStatus.ongoing,
  ),
  AdminSemester(
    id: 3,
    start: _d(2027, 3, 2),
    end: _d(2027, 6, 18),
    status: SemesterStatus.upcoming,
  ),
];

/// 서버가 정하는 상태를 오늘 기준으로 흉내 낸다 (가짜 서버가 쓰기 뒤 목록을 돌려줄 때)
SemesterStatus fakeStatusOf(DateTime start, DateTime end, DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  if (end.isBefore(t)) return SemesterStatus.ended;
  if (start.isAfter(t)) return SemesterStatus.upcoming;
  return SemesterStatus.ongoing;
}

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - 오류 목록([createErrors], [updateErrors], [deleteErrors], [fetchErrors])은 앞에서부터 한 번씩 그 호출을 그 오류로 실패시킨다
/// - [applyOnError]이면 쓰기가 실패(예: 연결 끊김)해도 서버에는 반영된 것으로 본다 (결과를 알 수 없는 오류 장면)
/// - [hangFetch], [hangWrite]이면 그 호출이 끝나지 않는다
/// - [noDateHeader]이면 서버의 오늘을 주지 않는다
class FakeSemesterAdminRemote extends SemesterAdminRemote {
  FakeSemesterAdminRemote({
    List<AdminSemester>? semesters,
    DateTime? today,
    this.noDateHeader = false,
    List<Object> fetchErrors = const [],
    List<Object> createErrors = const [],
    List<Object> updateErrors = const [],
    List<Object> deleteErrors = const [],
    this.applyOnError = false,
    this.hangFetch = false,
    this.hangWrite = false,
  }) : semesters = semesters ?? fakeSemesters(),
       today = today ?? fakeSemesterToday,
       fetchErrors = [...fetchErrors],
       createErrors = [...createErrors],
       updateErrors = [...updateErrors],
       deleteErrors = [...deleteErrors];

  List<AdminSemester> semesters;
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
  Future<SemesterAdminList> fetch() async {
    calls.add('fetch');
    if (hangFetch) return Completer<SemesterAdminList>().future;
    if (fetchErrors.isNotEmpty) throw fetchErrors.removeAt(0);
    final sorted = [...semesters]..sort((a, b) => a.start.compareTo(b.start));
    return SemesterAdminList(
      semesters: sorted,
      serverToday: noDateHeader ? null : today,
    );
  }

  String _text(DateTime d) => '${d.year}-${d.month}-${d.day}';

  AdminSemester _make(int id, DateTime start, DateTime end) => AdminSemester(
    id: id,
    start: start,
    end: end,
    status: fakeStatusOf(start, end, today),
  );

  @override
  Future<AdminSemester> create(DateTime start, DateTime end) async {
    calls.add('create ${_text(start)} ${_text(end)}');
    if (hangWrite) return Completer<AdminSemester>().future;
    final created = _make(_nextId++, start, end);
    if (createErrors.isNotEmpty) {
      if (applyOnError) semesters = [...semesters, created];
      throw createErrors.removeAt(0);
    }
    semesters = [...semesters, created];
    return created;
  }

  @override
  Future<AdminSemester> update(int id, DateTime start, DateTime end) async {
    calls.add('update $id ${_text(start)} ${_text(end)}');
    if (hangWrite) return Completer<AdminSemester>().future;
    final saved = _make(id, start, end);
    void apply() => semesters = [
      for (final s in semesters)
        if (s.id == id) saved else s,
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
    void apply() => semesters = [
      for (final s in semesters)
        if (s.id != id) s,
    ];
    if (deleteErrors.isNotEmpty) {
      if (applyOnError) apply();
      throw deleteErrors.removeAt(0);
    }
    apply();
  }
}

/// 갤러리가 시작 상태를 정해 두려는 학기 일정 화면 (불러오기는 하지 않는다. 쓰기는 [FakeSemesterAdminRemote]를 거친다)
class PresetSemesterAdminNotifier extends SemesterAdminNotifier {
  PresetSemesterAdminNotifier({
    required SemesterAdminRemote remote,
    required SemesterAdminState initial,
  }) : super(remote) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}

/// 홈의 방학 안내가 받는 학기 정보의 가짜 서버 (갤러리와 테스트). [error]가 있으면 받을 때 그 오류로 실패한다
class FakeSemesterCurrentRemote extends SemesterCurrentRemote {
  FakeSemesterCurrentRemote({this.value, this.error});

  /// 학기 중이다 (학기 일정이 등록돼 있고 오늘이 그 안이다)
  FakeSemesterCurrentRemote.inSemester()
    : value = SemesterCurrent(
        registered: true,
        inSemester: true,
        current: SemesterRange(start: _d(2026, 9, 1), end: _d(2026, 12, 31)),
        next: null,
        today: fakeSemesterToday,
      ),
      error = null;

  /// 방학이고 다음 학기가 정해져 있다
  FakeSemesterCurrentRemote.vacationWithNext()
    : value = SemesterCurrent(
        registered: true,
        inSemester: false,
        current: null,
        next: SemesterRange(start: _d(2027, 3, 2), end: _d(2027, 6, 18)),
        today: fakeSemesterToday,
      ),
      error = null;

  /// 방학이고 다음 학기가 아직 없다
  FakeSemesterCurrentRemote.vacationNoNext()
    : value = SemesterCurrent(
        registered: true,
        inSemester: false,
        current: null,
        next: null,
        today: fakeSemesterToday,
      ),
      error = null;

  /// 학기가 하나도 없다 (매일 활동이 올라오는 지금의 동작)
  FakeSemesterCurrentRemote.notRegistered()
    : value = SemesterCurrent(
        registered: false,
        inSemester: true,
        current: null,
        next: null,
        today: fakeSemesterToday,
      ),
      error = null;

  final SemesterCurrent? value;
  final Object? error;
  int calls = 0;

  @override
  Future<SemesterCurrent> fetch() async {
    calls++;
    final e = error;
    if (e != null) throw e;
    return value!;
  }
}
