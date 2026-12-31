import '../activity_admin/activity_day_model.dart';
import '../free_period_admin/free_period_models.dart';

/// 서버가 정한 학기의 상태 (오늘 기준: 시작 전, 진행 중, 끝남)
enum SemesterStatus { upcoming, ongoing, ended }

SemesterStatus? semesterStatusOf(Object? raw) => switch (raw) {
  'UPCOMING' => SemesterStatus.upcoming,
  'ONGOING' => SemesterStatus.ongoing,
  'ENDED' => SemesterStatus.ended,
  _ => null,
};

/// 서버에 등록된 학기 한 개 (`GET /admin/semesters`, 날짜는 양끝 포함, 시각 없는 날짜)
class AdminSemester {
  const AdminSemester({
    required this.id,
    required this.start,
    required this.end,
    required this.status,
  });

  final int id;
  final DateTime start;
  final DateTime end;
  final SemesterStatus status;

  /// 서버 응답 한 항목. 모양이 어긋나면 null
  static AdminSemester? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final start = parseServerDay(json['startDate'] as String?);
    final end = parseServerDay(json['endDate'] as String?);
    final status = semesterStatusOf(json['status']);
    if (id is! int || start == null || end == null || status == null) {
      return null;
    }
    return AdminSemester(id: id, start: start, end: end, status: status);
  }

  /// 저장 응답(POST, PUT)은 상태가 없을 수 있다: 없으면 [fallback]으로 읽는다
  static AdminSemester? tryFromSaved(
    Map<String, dynamic> json, {
    required SemesterStatus fallback,
  }) {
    final status = semesterStatusOf(json['status']) ?? fallback;
    return tryFromJson({...json, 'status': _name(status)});
  }

  static String _name(SemesterStatus s) => switch (s) {
    SemesterStatus.upcoming => 'UPCOMING',
    SemesterStatus.ongoing => 'ONGOING',
    SemesterStatus.ended => 'ENDED',
  };

  /// 시작일과 종강일을 합쳐 센 날수 (양끝 포함)
  int get days => periodDays(start, end);

  bool get editable => status != SemesterStatus.ended;
}

/// 구역별로 나눈 목록 (서버의 상태 기준). 진행 중과 예정은 시작일 순서, 지난 학기는 최근 것이 위이다
class SemesterSections {
  const SemesterSections({
    required this.ongoing,
    required this.upcoming,
    required this.ended,
  });

  final List<AdminSemester> ongoing;
  final List<AdminSemester> upcoming;
  final List<AdminSemester> ended;

  bool get isEmpty => ongoing.isEmpty && upcoming.isEmpty && ended.isEmpty;

  static SemesterSections of(List<AdminSemester> semesters) {
    final ongoing = <AdminSemester>[];
    final upcoming = <AdminSemester>[];
    final ended = <AdminSemester>[];
    for (final s in semesters) {
      switch (s.status) {
        case SemesterStatus.ongoing:
          ongoing.add(s);
        case SemesterStatus.upcoming:
          upcoming.add(s);
        case SemesterStatus.ended:
          ended.add(s);
      }
    }
    int byStart(AdminSemester a, AdminSemester b) => a.start.compareTo(b.start);
    ongoing.sort(byStart);
    upcoming.sort(byStart);
    ended.sort((a, b) => b.start.compareTo(a.start));
    return SemesterSections(ongoing: ongoing, upcoming: upcoming, ended: ended);
  }
}

/// 시트에서 입력 중인 날짜를 미리 검사한 결과 (서버가 최종 판정한다)
enum SemesterInputProblem { none, endBeforeStart, endInPast, overlaps }

/// [others]는 지금 고치는 학기를 뺀 나머지 학기다. 시작일은 과거여도 된다 (이미 시작한 학기를 늦게 등록하는 경우)
SemesterInputProblem checkSemesterInput({
  required DateTime start,
  required DateTime end,
  required DateTime today,
  required List<AdminSemester> others,
}) {
  if (end.isBefore(start)) return SemesterInputProblem.endBeforeStart;
  if (end.isBefore(dayOnly(today))) return SemesterInputProblem.endInPast;
  if (overlappingSemester(start, end, others) != null) {
    return SemesterInputProblem.overlaps;
  }
  return SemesterInputProblem.none;
}

/// 겹치는 학기 중 가장 앞선 것 (없으면 null). 양끝 포함: 하루만 맞닿아도 겹친다
AdminSemester? overlappingSemester(
  DateTime start,
  DateTime end,
  List<AdminSemester> others,
) {
  final sorted = [...others]..sort((a, b) => a.start.compareTo(b.start));
  for (final s in sorted) {
    if (periodsOverlap(start, end, s.start, s.end)) return s;
  }
  return null;
}
