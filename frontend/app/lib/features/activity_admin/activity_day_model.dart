import '../home/model/activity_admin_model.dart';

/// 날짜(시각 없음)를 서버 형식 `yyyy-MM-dd`로
String serverDateText(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// `yyyy-MM-dd`를 시각 없는 날짜로 (모르는 모양이면 null)
DateTime? parseServerDay(String? text) {
  if (text == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

const List<String> _weekdayShort = ['월', '화', '수', '목', '금', '토', '일'];
const List<String> _weekdayLong = [
  '월요일',
  '화요일',
  '수요일',
  '목요일',
  '금요일',
  '토요일',
  '일요일',
];

String weekdayShort(DateTime d) => _weekdayShort[d.weekday - 1];

/// "12월 10일 목요일"
String dayHeading(DateTime d) =>
    '${d.month}월 ${d.day}일 ${_weekdayLong[d.weekday - 1]}';

/// "12월 10일 목"
String dayShort(DateTime d) => '${d.month}월 ${d.day}일 ${weekdayShort(d)}';

bool sameDay(DateTime? a, DateTime? b) =>
    a != null &&
    b != null &&
    a.year == b.year &&
    a.month == b.month &&
    a.day == b.day;

/// 그 날짜가 속한 주의 월요일부터 일요일까지
List<DateTime> weekOf(DateTime d) {
  final monday = DateTime(d.year, d.month, d.day - (d.weekday - 1));
  return [
    for (var i = 0; i < 7; i++)
      DateTime(monday.year, monday.month, monday.day + i),
  ];
}

DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// 활동의 종류 (서버 값 REGULAR / FREE)
const String regularType = 'REGULAR';
const String freeType = 'FREE';

extension AdminActivityView on ActivitySummaryItem {
  bool get isFree => activityType == freeType;

  /// 참여 쪽 응답 수: 참여, 이월, 타조참, 자유참석 (참여 현황 시트의 [참여] 칸과 같은 계산)
  int get participatingCount =>
      summary.regular +
      summary.carryover +
      summary.otherGroup +
      summary.freeAttend;

  int get absentCount => summary.absent;

  int get respondedCount => participatingCount + absentCount;

  /// "12월 10일 목 1-3시": 날짜는 서버 값이고, 조 이름(서버 값)에 요일이 이미 들어 있어서 날짜 뒤에 요일을 더 붙이지 않는다
  String get title {
    final d = parseServerDay(activityDate);
    return d == null ? groupLabel : '${d.month}월 ${d.day}일 $groupLabel';
  }

  /// 서버에 보낼 바꿀 값: 정규는 자유로, 자유는 정규로
  String get otherType => isFree ? regularType : freeType;
}
