import 'guarantee_period.dart';

/// 내 참여 기록의 종류. 달력에는 [regular], [carryover], [otherGroup]만 표시한다
/// ([freeAttend]와 [absent]는 받아도 달력과 목록에 보이지 않는다).
enum ParticipationKind {
  regular('REGULAR'),
  carryover('CARRYOVER'),
  otherGroup('OTHER_GROUP'),
  freeAttend('FREE_ATTEND'),
  absent('ABSENT');

  const ParticipationKind(this.serverName);

  final String serverName;

  /// 달력과 날짜 목록에 보이는 종류인가
  bool get shownOnCalendar =>
      this == regular || this == carryover || this == otherGroup;

  /// 서버가 모르는 새 종류를 주면 null이다 (그 항목은 건너뛴다)
  static ParticipationKind? fromServer(Object? name) {
    for (final kind in values) {
      if (kind.serverName == name) return kind;
    }
    return null;
  }
}

/// 서버의 `yyyy-MM-dd`를 시각 없는 날짜로 바꾼다
DateTime parseServerDate(String text) {
  final parts = text.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}

/// 활동 하나에 대한 내 응답 하나 (`GET /me/participations`의 `items` 항목)
class MyParticipation {
  const MyParticipation({
    required this.activityId,
    required this.date,
    required this.groupLabel,
    required this.timeSlotLabel,
    required this.kind,
    this.carryoverTargetDate,
    this.isFree = false,
  });

  final int activityId;

  /// 내가 이 응답을 한 활동의 날짜 (서버가 정한 날짜 그대로). 이월이면 **내가 실제로 간 날**이다
  /// (서버: 이월은 가는 활동에 CARRYOVER로 응답하고, 대신하는 내 조의 날을 대상으로 적는다)
  final DateTime date;
  final String groupLabel;
  final String timeSlotLabel;
  final ParticipationKind kind;

  /// 이월일 때 대신한 날 (내 조의 정규 활동 날짜). 이월이 아니면 null
  final DateTime? carryoverTargetDate;
  final bool isFree;

  /// 모르는 종류이면 null
  static MyParticipation? tryFromJson(Map<String, dynamic> json) {
    final kind = ParticipationKind.fromServer(json['type']);
    if (kind == null) return null;
    final target = json['carryoverTargetDate'];
    return MyParticipation(
      activityId: json['activityId'] as int,
      date: parseServerDate(json['activityDate'] as String),
      groupLabel: (json['groupLabel'] ?? '') as String,
      timeSlotLabel: (json['timeSlotLabel'] ?? '') as String,
      kind: kind,
      carryoverTargetDate: target == null
          ? null
          : parseServerDate(target as String),
      isFree: (json['isFree'] ?? false) as bool,
    );
  }
}

/// 보장 기간 하나의 횟수: 서버가 계산한 값을 그대로 쓴다 (앱이 세지도, 4로 고정하지도 않는다)
class PeriodSummary {
  const PeriodSummary({
    required this.period,
    required this.guaranteedCount,
    required this.participatedCount,
  });

  final GuaranteePeriod period;

  /// 내 조가 이 기간에 채울 횟수. 기간 내내 같은 값이다 (조가 없으면 0)
  final int guaranteedCount;

  /// 기간 안 정규 참여와 이월의 합 (타조참은 들어가지 않는다)
  final int participatedCount;

  /// 채울 것도 참여한 것도 없는 기간은 보이지 않는다
  bool get isBlank => guaranteedCount <= 0 && participatedCount <= 0;

  static PeriodSummary? tryFromJson(Object? json) {
    final period = GuaranteePeriod.tryFromJson(json);
    if (period == null) return null;
    final map = json as Map;
    return PeriodSummary(
      period: period,
      guaranteedCount: map['guaranteedCount'] as int,
      participatedCount: map['participatedCount'] as int,
    );
  }
}

/// 한 달 치로 받아 둔 내 참여 기록
class ParticipationMonth {
  const ParticipationMonth({
    required this.items,
    required this.periods,
    this.usedAhead = const [],
    this.today,
  });

  /// 그 달 날짜의 기록 (모든 종류. 달력에 보이는 것만 고르려면 [shown])
  final List<MyParticipation> items;

  /// 그 달의 날짜를 **미리** 이월에 쓴 기록 (이월한 활동은 앞 달의 것일 수 있다)
  final List<MyParticipation> usedAhead;

  /// 그 달과 겹치는 보장 기간 (시작일 순서)
  final List<PeriodSummary> periods;

  /// 서버의 오늘. 기간이 지금인지는 이 값으로만 가린다
  final DateTime? today;

  /// 화면에 보이는 기간 (횟수가 모두 0인 기간은 뺀다)
  List<PeriodSummary> get shownPeriods => [
    for (final p in periods)
      if (!p.isBlank) p,
  ];

  /// 달력과 목록에 보이는 기록 (참여, 이월, 타조참)
  List<MyParticipation> get shown => [
    for (final item in items)
      if (item.kind.shownOnCalendar) item,
  ];

  List<MyParticipation> shownOn(DateTime day) => [
    for (final item in shown)
      if (item.date.year == day.year &&
          item.date.month == day.month &&
          item.date.day == day.day)
        item,
  ];

  /// [day]를 미리 이월에 쓴 기록 (없으면 null)
  MyParticipation? usedAheadOn(DateTime day) =>
      usedAhead.where((p) => p.carryoverTargetDate == day).firstOrNull;

  /// 응답 전체에서 [year]년 [month]월의 기록과, 그 달의 날짜를 미리 쓴 이월, 그 달과 겹치는 기간을 고른다.
  /// 응답에는 앞 달의 기록도 들어 있다 (앞 달 활동에 이 달의 날짜를 이월할 수 있다)
  factory ParticipationMonth.fromResponse(
    Map<String, dynamic> data,
    int year,
    int month,
  ) {
    final items = <MyParticipation>[];
    final usedAhead = <MyParticipation>[];
    for (final raw in (data['items'] as List? ?? const [])) {
      final item = MyParticipation.tryFromJson(
        Map<String, dynamic>.from(raw as Map),
      );
      if (item == null) continue;
      if (item.date.year == year && item.date.month == month) {
        items.add(item);
      }
      final target = item.carryoverTargetDate;
      if (item.kind == ParticipationKind.carryover &&
          target != null &&
          target.isAfter(item.date) &&
          target.year == year &&
          target.month == month) {
        usedAhead.add(item);
      }
    }
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month + 1, 0);
    final periods = <PeriodSummary>[
      for (final raw in (data['periods'] as List? ?? const []))
        ?PeriodSummary.tryFromJson(raw),
    ];
    periods.removeWhere(
      (p) => p.period.end.isBefore(first) || p.period.start.isAfter(last),
    );
    periods.sort((a, b) => a.period.start.compareTo(b.period.start));
    final today = data['today'];
    return ParticipationMonth(
      items: items,
      periods: periods,
      usedAhead: usedAhead,
      today: today is String ? parseServerDate(today) : null,
    );
  }
}

/// 달 키 ("2026-12"): 달마다 받은 결과를 캐시할 때 쓴다
String monthKey(DateTime month) =>
    '${month.year}-${month.month.toString().padLeft(2, '0')}';

/// 달력 화면이 서버에 요청하는 기간의 날짜 글자
String serverDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
