import 'participation_model.dart' show parseServerDate;

/// 보장 기간: 활동 횟수(보장, 참여)와 이월을 세는 단위 (양 끝 포함). 서버가 정한 값을 그대로 쓴다.
///
/// - 날짜가 회비 회차에 들면 그 회차의 활동 기간이다 ([isRound])
/// - 아니면 달력 월에서 회차가 덮지 않은 구간이다 (회차가 없으면 한 달 전체)
class GuaranteePeriod {
  const GuaranteePeriod({
    required this.start,
    required this.end,
    required this.label,
    this.isRound = false,
    this.roundId,
    this.ended = false,
  });

  final DateTime start;
  final DateTime end;

  /// 회차 이름 또는 "11월"
  final String label;
  final bool isRound;
  final int? roundId;

  /// 끝난 기간인가 (서버가 판정한다. 끝나는 날 당일은 아직 진행 중이다). 임원 출석 응답에만 있다
  final bool ended;

  bool contains(DateTime day) => !day.isBefore(start) && !day.isAfter(end);

  /// 한 달 전체인가. 회차가 없는 달만 true이다 (회차가 일부를 덮은 달의 남은 구간은 false)
  bool get isWholeMonth =>
      !isRound &&
      start.day == 1 &&
      end == DateTime(start.year, start.month + 1, 0);

  bool sameAs(GuaranteePeriod other) =>
      start == other.start &&
      end == other.end &&
      isRound == other.isRound &&
      roundId == other.roundId;

  /// 모양이 어긋나면 null
  static GuaranteePeriod? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final start = json['startDate'], end = json['endDate'];
    if (start is! String || end is! String) return null;
    return GuaranteePeriod(
      start: parseServerDate(start),
      end: parseServerDate(end),
      label: (json['label'] ?? '') as String,
      isRound: json['kind'] == 'ROUND',
      roundId: json['roundId'] as int?,
      ended: (json['ended'] ?? false) as bool,
    );
  }
}

/// 보장 기간을 부르는 말 (일정 탭, 이월 시트, 출석 현황이 같이 쓴다)
abstract final class GuaranteePeriodText {
  static String _day(DateTime d, int year) =>
      '${d.year == year ? '' : '${d.year}년 '}${d.month}월 ${d.day}일';

  /// 이름: 회차 이름 또는 "12월". 올해가 아닌 달은 "2025년 12월"
  static String name(GuaranteePeriod p, DateTime today) =>
      p.isRound || p.start.year == today.year
      ? p.label
      : '${p.start.year}년 ${p.label}';

  /// "12월 1일 ~ 12월 31일" (올해가 아닌 날짜에는 연도가 붙는다)
  static String range(GuaranteePeriod p, DateTime today) =>
      '${_day(p.start, today.year)} ~ ${_day(p.end, today.year)}';

  /// 스크린리더가 읽는 날짜 범위
  static String spokenRange(GuaranteePeriod p, DateTime today) =>
      '${_day(p.start, today.year)}부터 ${_day(p.end, today.year)}까지';
}
