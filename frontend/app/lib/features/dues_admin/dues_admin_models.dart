import '../activity_admin/activity_day_model.dart';
import '../free_period_admin/free_period_models.dart';
import '../semester_admin/semester_admin_models.dart';

// 임원 쪽 회비: 서버(`DuesRoundResponses`, `GroupAccountService`)가 주는 값의 모델.
//
// 횟수와 계산 금액은 서버가 센 값만 쓴다 (앱에서 다시 계산하지 않는다).
// 계좌번호와 예금주는 금융 정보다: `toString`에 넣지 않고, 앱 안에 저장하지 않고, 메모리 상태로만 둔다.

/// 활동 요일 (서버의 `DayOfWeek`: MON ~ FRI)
enum DuesDay {
  mon('MON', '월'),
  tue('TUE', '화'),
  wed('WED', '수'),
  thu('THU', '목'),
  fri('FRI', '금');

  const DuesDay(this.server, this.short);

  final String server;
  final String short;
  String get label => '$short요일';

  static DuesDay? of(Object? raw) =>
      DuesDay.values.where((d) => d.server == raw).firstOrNull;
}

/// 서버의 `TimeSlot`을 화면 글자로 (모르는 값이면 null)
String? duesSlotLabel(Object? raw) => switch (raw) {
  'SLOT_13_15' => '1-3시',
  'SLOT_15_17' => '3-5시',
  _ => null,
};

int? _int(Object? raw) => raw is int ? raw : null;
DateTime? _day(Object? raw) => raw is String ? parseServerDay(raw) : null;
List<Object?>? _list(Object? raw) => raw is List ? raw : null;
List<DateTime> _days(Object? raw) => [
  for (final d in _list(raw) ?? const <Object?>[]) ?_day(d),
];

/// 요일 하나의 횟수와 금액 (저장된 값)
class DuesDayAmount {
  const DuesDayAmount({
    required this.day,
    required this.sessionCount,
    required this.amount,
  });

  final DuesDay day;
  final int sessionCount;
  final int amount;

  static DuesDayAmount? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final day = DuesDay.of(json['dayOfWeek']);
    final count = _int(json['sessionCount']);
    final amount = _int(json['amount']);
    if (day == null || count == null || amount == null) return null;
    return DuesDayAmount(day: day, sessionCount: count, amount: amount);
  }
}

/// 회차가 오늘(서버) 기준으로 어디에 있는가
enum DuesRoundStage { ongoing, upcoming, past }

/// 회차 하나 (목록과 저장 응답의 `Summary`)
class DuesRound {
  const DuesRound({
    required this.id,
    required this.name,
    required this.start,
    required this.end,
    required this.due,
    required this.baseFee,
    required this.perSessionFee,
    required this.amounts,
  });

  final int id;
  final String name;
  final DateTime start;
  final DateTime end;
  final DateTime due;
  final int baseFee;
  final int perSessionFee;

  /// 요일별 금액 (월~금 순서)
  final List<DuesDayAmount> amounts;

  /// 끝일이 오늘이면 아직 진행 중이고, 시작일이 오늘이면 이미 시작된 것이다 (서버와 같은 기준)
  DuesRoundStage stageAt(DateTime today) {
    final t = dayOnly(today);
    if (end.isBefore(t)) return DuesRoundStage.past;
    if (start.isAfter(t)) return DuesRoundStage.upcoming;
    return DuesRoundStage.ongoing;
  }

  static DuesRound? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final name = json['name'];
    final start = _day(json['startDate']);
    final end = _day(json['endDate']);
    final due = _day(json['dueDate']);
    final base = _int(json['baseFee']);
    final per = _int(json['perSessionFee']);
    final amounts = _list(json['amounts']);
    if (id == null ||
        name is! String ||
        start == null ||
        end == null ||
        due == null ||
        base == null ||
        per == null ||
        amounts == null) {
      return null;
    }
    return DuesRound(
      id: id,
      name: name,
      start: start,
      end: end,
      due: due,
      baseFee: base,
      perSessionFee: per,
      amounts: [for (final a in amounts) ?DuesDayAmount.tryFromJson(a)]
        ..sort((a, b) => a.day.index.compareTo(b.day.index)),
    );
  }
}

/// 회차 상세 (`Detail`). 조별 현황과 부원 목록은 이 화면이 아직 쓰지 않아 인원 합계만 읽는다
class DuesRoundDetail {
  const DuesRoundDetail({
    required this.round,
    required this.totalExpected,
    required this.memberCount,
    required this.checkedCount,
  });

  final DuesRound round;

  /// 전체 예상 회비 (서버가 지금 조원 수로 계산한 값)
  final int totalExpected;

  /// 회비 대상 부원 수
  final int memberCount;

  /// 이미 송금했다고 표시된 부원 수 (1차와 2차)
  final int checkedCount;

  static DuesRoundDetail? tryFromJson(Object? json) {
    final round = DuesRound.tryFromJson(json);
    if (round == null || json is! Map) return null;
    final total = _int(json['totalExpectedAmount']);
    final groups = _list(json['groups']);
    if (total == null || groups == null) return null;
    var members = 0;
    var checked = 0;
    for (final g in groups) {
      if (g is! Map) continue;
      members += _int(g['memberCount']) ?? 0;
      checked += _int(g['checkedCount']) ?? 0;
    }
    return DuesRoundDetail(
      round: round,
      totalExpected: total,
      memberCount: members,
      checkedCount: checked,
    );
  }
}

/// 구역별로 나눈 회차. 진행 중과 예정은 시작일 순서, 지난 회차는 최근 것이 위다
class DuesRoundSections {
  const DuesRoundSections({
    required this.ongoing,
    required this.upcoming,
    required this.past,
  });

  final List<DuesRound> ongoing;
  final List<DuesRound> upcoming;
  final List<DuesRound> past;

  static DuesRoundSections of(List<DuesRound> rounds, DateTime today) {
    List<DuesRound> pick(DuesRoundStage stage) =>
        [
          for (final r in rounds)
            if (r.stageAt(today) == stage) r,
        ]..sort((a, b) {
          final byStart = a.start.compareTo(b.start);
          return byStart != 0 ? byStart : a.id.compareTo(b.id);
        });
    return DuesRoundSections(
      ongoing: pick(DuesRoundStage.ongoing),
      upcoming: pick(DuesRoundStage.upcoming),
      past: pick(DuesRoundStage.past).reversed.toList(),
    );
  }
}

/// 미리보기의 요일 하나: 센 날짜와 뺀 날짜, 계산 금액 (모두 서버 값)
class DuesPreviewDay {
  const DuesPreviewDay({
    required this.day,
    required this.sessionCount,
    required this.amount,
    this.dates = const [],
    this.freeDates = const [],
    this.outOfSemesterDates = const [],
  });

  final DuesDay day;
  final int sessionCount;
  final int amount;
  final List<DateTime> dates;
  final List<DateTime> freeDates;
  final List<DateTime> outOfSemesterDates;

  static DuesPreviewDay? tryFromJson(Object? json) {
    final base = DuesDayAmount.tryFromJson(json);
    if (base == null || json is! Map) return null;
    return DuesPreviewDay(
      day: base.day,
      sessionCount: base.sessionCount,
      amount: base.amount,
      dates: _days(json['dates']),
      freeDates: _days(json['freeDates']),
      outOfSemesterDates: _days(json['outOfSemesterDates']),
    );
  }
}

/// 겹치는 회차 (이름과 기간만)
class DuesRoundRef {
  const DuesRoundRef({
    required this.id,
    required this.name,
    required this.start,
    required this.end,
  });

  final int id;
  final String name;
  final DateTime start;
  final DateTime end;

  static DuesRoundRef? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['id']);
    final name = json['name'];
    final start = _day(json['startDate']);
    final end = _day(json['endDate']);
    if (id == null || name is! String || start == null || end == null) {
      return null;
    }
    return DuesRoundRef(id: id, name: name, start: start, end: end);
  }
}

/// 저장하지 않고 미리 계산한 결과 (`Preview`)
class DuesPreview {
  const DuesPreview({
    required this.days,
    this.freePeriods = const [],
    this.gapWeekdays = const [],
    this.overlapping = const [],
  });

  final List<DuesPreviewDay> days;
  final List<FreePeriod> freePeriods;

  /// 바로 앞 회차와 이 회차 사이에 빠진 평일
  final List<DateTime> gapWeekdays;
  final List<DuesRoundRef> overlapping;

  static DuesPreview? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final days = _list(json['days']);
    if (days == null) return null;
    final parsed = [for (final d in days) ?DuesPreviewDay.tryFromJson(d)];
    // 요일 하나라도 못 읽으면 금액이 빠진 채로 보이므로 전체를 어긋난 응답으로 본다
    if (parsed.length != days.length) return null;
    parsed.sort((a, b) => a.day.index.compareTo(b.day.index));
    return DuesPreview(
      days: parsed,
      freePeriods: [
        for (final p in _list(json['freePeriods']) ?? const <Object?>[])
          if (p is Map) ?FreePeriod.tryFromJson(p.cast<String, dynamic>()),
      ],
      gapWeekdays: _days(json['gapWeekdays']),
      overlapping: [
        for (final r in _list(json['overlappingRounds']) ?? const <Object?>[])
          ?DuesRoundRef.tryFromJson(r),
      ],
    );
  }
}

/// 저장(POST, PUT)에 보낼 값
class DuesRoundDraft {
  const DuesRoundDraft({
    required this.name,
    required this.start,
    required this.end,
    required this.due,
    required this.baseFee,
    required this.perSessionFee,
    this.amounts = const {},
  });

  final String name;
  final DateTime start;
  final DateTime end;
  final DateTime due;
  final int baseFee;
  final int perSessionFee;

  /// 보낼 요일별 금액 (안 보낸 요일은 서버가 정한다: 만들 때는 계산 금액, 고칠 때는 저장된 금액)
  final Map<DuesDay, int> amounts;

  Map<String, dynamic> toBody() => {
    'name': name,
    'startDate': serverDateText(start),
    'endDate': serverDateText(end),
    'dueDate': serverDateText(due),
    'baseFee': baseFee,
    'perSessionFee': perSessionFee,
    'amounts': [
      for (final day in DuesDay.values)
        if (amounts[day] != null)
          {'dayOfWeek': day.server, 'amount': amounts[day]},
    ],
  };

  /// 저장된 회차가 이 값과 같은가 (결과를 모를 때 다시 받은 목록과 맞춰 본다)
  bool matches(DuesRound r) =>
      r.name == name &&
      r.start == start &&
      r.end == end &&
      r.due == due &&
      r.baseFee == baseFee &&
      r.perSessionFee == perSessionFee &&
      amounts.entries.every(
        (e) => r.amounts.any((a) => a.day == e.key && a.amount == e.value),
      );
}

/// 서버의 입력 규칙 (`DuesRoundService`의 상수와 같다)
class DuesRules {
  const DuesRules._();

  static const defaultBaseFee = 5000;
  static const defaultPerSessionFee = 2000;
  static const maxAmount = 1000000;
  static const maxNameLength = 30;

  /// 끝일은 시작일에서 최대 100일 뒤까지다
  static const maxSpanDays = 100;
}

/// 1단계에서 고른 기간의 문제 (서버가 최종 판정한다)
enum DuesPeriodProblem { none, endBeforeStart, tooLong, alreadyEnded }

DuesPeriodProblem checkDuesPeriod({
  required DateTime start,
  required DateTime end,
  required DateTime today,
}) {
  if (end.isBefore(start)) return DuesPeriodProblem.endBeforeStart;
  if (periodDays(start, end) - 1 > DuesRules.maxSpanDays) {
    return DuesPeriodProblem.tooLong;
  }
  if (end.isBefore(dayOnly(today))) return DuesPeriodProblem.alreadyEnded;
  return DuesPeriodProblem.none;
}

/// 기간이 등록된 학기 안에 있는가. [unknown]은 학기를 받지 못한 것이다 (서버 판정에 맡긴다)
enum DuesSemesterFit { unknown, inside, outside, noSemester }

DuesSemesterFit duesSemesterFit(
  List<AdminSemester>? semesters,
  DateTime start,
  DateTime end,
) {
  if (semesters == null) return DuesSemesterFit.unknown;
  if (semesters.isEmpty) return DuesSemesterFit.noSemester;
  final inside = semesters.any(
    (s) => !start.isBefore(s.start) && !end.isAfter(s.end),
  );
  return inside ? DuesSemesterFit.inside : DuesSemesterFit.outside;
}

/// 조 하나의 회비 계좌 (`AccountView`). 등록 전이면 은행, 번호, 예금주가 null이다
class DuesGroupAccount {
  const DuesGroupAccount({
    required this.groupId,
    required this.day,
    required this.slot,
    this.bankName,
    this.accountNumber,
    this.accountHolder,
  });

  final int groupId;
  final DuesDay day;

  /// "1-3시"
  final String slot;
  final String? bankName;
  final String? accountNumber;
  final String? accountHolder;

  bool get registered =>
      bankName != null && accountNumber != null && accountHolder != null;

  /// "월 1-3시"
  String get groupLabel => '${day.short} $slot';

  static DuesGroupAccount? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['groupId']);
    final day = DuesDay.of(json['dayOfWeek']);
    final slot = duesSlotLabel(json['timeSlot']);
    if (id == null || day == null || slot == null) return null;
    String? text(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;
    return DuesGroupAccount(
      groupId: id,
      day: day,
      slot: slot,
      bankName: text(json['bankName']),
      accountNumber: text(json['accountNumber']),
      accountHolder: text(json['accountHolder']),
    );
  }

  @override
  String toString() => 'DuesGroupAccount($groupId)';
}

/// 요일과 시간대 순서, 내 조([myGroupId])가 있으면 맨 위
List<DuesGroupAccount> sortDuesAccounts(
  Iterable<DuesGroupAccount> accounts,
  int? myGroupId,
) {
  int rank(DuesGroupAccount a) =>
      myGroupId != null && a.groupId == myGroupId ? 0 : 1;
  return [...accounts]..sort((a, b) {
    final byMine = rank(a).compareTo(rank(b));
    if (byMine != 0) return byMine;
    final byDay = a.day.index.compareTo(b.day.index);
    return byDay != 0 ? byDay : a.slot.compareTo(b.slot);
  });
}

/// 저장할 계좌 (`PUT /admin/dues/accounts/{groupId}`의 본문)
class DuesAccountInput {
  const DuesAccountInput({
    required this.bankName,
    required this.accountNumber,
    required this.accountHolder,
  });

  final String bankName;
  final String accountNumber;
  final String accountHolder;

  Map<String, dynamic> toBody() => {
    'bankName': bankName,
    'accountNumber': accountNumber,
    'accountHolder': accountHolder,
  };

  bool matches(DuesGroupAccount a) =>
      a.bankName == bankName &&
      a.accountNumber == accountNumber &&
      a.accountHolder == accountHolder;

  @override
  String toString() => 'DuesAccountInput(...)';
}

/// 서버 규칙: 숫자와 하이픈만 8~30자. 하이픈만 있는 값은 계좌번호가 아니므로 앱이 먼저 막는다
bool isDuesAccountNumber(String text) =>
    RegExp(r'^[0-9-]{8,30}$').hasMatch(text) && text.contains(RegExp('[0-9]'));
