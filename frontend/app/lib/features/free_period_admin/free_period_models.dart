import '../../core/format/ko_date_format.dart';
import '../activity_admin/activity_day_model.dart';

/// 서버의 자유활동 기간 한 개 (날짜는 양끝 포함, 시각 없는 날짜)
class FreePeriod {
  const FreePeriod({required this.id, required this.start, required this.end});

  final int id;
  final DateTime start;
  final DateTime end;

  /// 서버 응답 한 항목. 모양이 어긋나면 null
  static FreePeriod? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final start = parseServerDay(json['startDate'] as String?);
    final end = parseServerDay(json['endDate'] as String?);
    if (id is! int || start == null || end == null) return null;
    return FreePeriod(id: id, start: start, end: end);
  }

  /// 시작일과 종료일을 합쳐 센 날수 (양끝 포함)
  int get days => periodDays(start, end);
}

/// 양끝을 포함한 날수 (같은 날이면 1일)
int periodDays(DateTime start, DateTime end) =>
    DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
    1;

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// 기간이 오늘 기준으로 어디에 있는가
enum PeriodKind { ongoing, upcoming, past }

/// 종료일이 오늘이면 진행 중, 종료일이 어제까지면 지난 기간, 시작일이 내일부터면 예정이다
PeriodKind periodKindOf(FreePeriod period, DateTime today) {
  final t = dayOnly(today);
  if (period.end.isBefore(t)) return PeriodKind.past;
  if (period.start.isAfter(t)) return PeriodKind.upcoming;
  return PeriodKind.ongoing;
}

/// 두 기간이 겹치는가 (양끝 포함: 하루만 맞닿아도 겹친다)
bool periodsOverlap(
  DateTime aStart,
  DateTime aEnd,
  DateTime bStart,
  DateTime bEnd,
) => !aStart.isAfter(bEnd) && !bStart.isAfter(aEnd);

/// 앱 전체의 날짜 표기 ("12월 24일 (목)", 올해가 아니면 "2027년 1월 5일 (화)")
String periodDateLabel(DateTime date, DateTime today) =>
    KoDateFormat.date(date, now: today);

/// 화면에 보이는 날짜: "12월 24일"은 줄이 바뀌지 않게 묶고, 연도 뒤와 요일 앞에서만 줄이 바뀔 수 있다.
/// 글자가 아주 크고 폭이 좁아도 날짜가 잘리거나 넘치지 않는다.
String periodDateText(DateTime date, DateTime today) {
  var label = periodDateLabel(date, today);
  label = label.replaceFirst('년${KoDateFormat.nbsp}', '년 ');
  final i = label.lastIndexOf(KoDateFormat.nbsp);
  return i < 0 ? label : label.replaceRange(i, i + 1, ' ');
}

/// 읽어 주는 날짜 ("12월 24일")
String periodSpokenDate(DateTime date, DateTime today) {
  final label = periodDateLabel(date, today);
  return label.replaceAll(KoDateFormat.nbsp, ' ');
}

/// 구역별로 나눈 목록. 진행 중과 예정은 시작일 순서, 지난 기간은 최근 것이 위이다
class PeriodSections {
  const PeriodSections({
    required this.ongoing,
    required this.upcoming,
    required this.past,
  });

  final List<FreePeriod> ongoing;
  final List<FreePeriod> upcoming;
  final List<FreePeriod> past;

  bool get isEmpty => ongoing.isEmpty && upcoming.isEmpty && past.isEmpty;

  static PeriodSections of(List<FreePeriod> periods, DateTime today) {
    final ongoing = <FreePeriod>[];
    final upcoming = <FreePeriod>[];
    final past = <FreePeriod>[];
    for (final p in periods) {
      switch (periodKindOf(p, today)) {
        case PeriodKind.ongoing:
          ongoing.add(p);
        case PeriodKind.upcoming:
          upcoming.add(p);
        case PeriodKind.past:
          past.add(p);
      }
    }
    int byStart(FreePeriod a, FreePeriod b) => a.start.compareTo(b.start);
    ongoing.sort(byStart);
    upcoming.sort(byStart);
    past.sort((a, b) => b.start.compareTo(a.start));
    return PeriodSections(ongoing: ongoing, upcoming: upcoming, past: past);
  }
}

/// 시트에서 입력 중인 날짜를 미리 검사한 결과 (서버가 최종 판정한다)
enum PeriodInputProblem { none, endBeforeStart, endInPast, overlaps }

/// [others]는 지금 고치는 기간을 뺀 나머지 기간이다
PeriodInputProblem checkPeriodInput({
  required DateTime start,
  required DateTime end,
  required DateTime today,
  required List<FreePeriod> others,
}) {
  if (end.isBefore(start)) return PeriodInputProblem.endBeforeStart;
  if (end.isBefore(dayOnly(today))) return PeriodInputProblem.endInPast;
  for (final p in others) {
    if (periodsOverlap(start, end, p.start, p.end)) {
      return PeriodInputProblem.overlaps;
    }
  }
  return PeriodInputProblem.none;
}
