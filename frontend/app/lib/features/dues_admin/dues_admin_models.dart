import '../../core/format/person_name.dart';
import '../activity_admin/activity_day_model.dart';
import '../dues_member/dues_member_models.dart' show MyDuesLevel, myDuesLevelOf;
import '../free_period_admin/free_period_models.dart';
import '../semester_admin/semester_admin_models.dart';

// 임원 쪽 회비: 서버(`DuesRoundResponses`, `GroupAccountService`)가 주는 값의 모델.
//
// 횟수와 계산 금액은 서버가 센 값만 쓴다 (앱에서 다시 계산하지 않는다).
// 계좌번호와 예금주는 금융 정보이고 부원 이름과 학번은 개인정보다: `toString`에 넣지 않고, 앱 안에 저장하지 않고, 메모리 상태로만 둔다.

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

/// 회차의 **활동 기간**이 오늘(서버) 기준으로 어디에 있는가
enum DuesRoundStage { ongoing, upcoming, past }

/// 회차의 **납부 기간**이 어디에 있는가 (활동 기간과 따로 움직인다: 활동 전에 미리 걷을 수도 있다)
enum DuesPayPhase { before, collecting, overdue }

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
    this.payStart,
    this.collectionStarted = true,
  });

  final int id;
  final String name;
  final DateTime start;
  final DateTime end;

  /// 납부 시작일. 이 날부터 부원에게 보이고 알림이 간다. 납부 시작일이 생기기 전의 서버는 주지 않는다 (null)
  final DateTime? payStart;

  /// 납부가 시작됐는가 (서버가 판정한다. 주지 않는 옛 서버의 회차는 만들자마자 시작된 것이다)
  final bool collectionStarted;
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

  /// 기한 당일까지는 걷는 중이다
  DuesPayPhase payPhaseAt(DateTime today) {
    if (!collectionStarted) return DuesPayPhase.before;
    return due.isBefore(dayOnly(today))
        ? DuesPayPhase.overdue
        : DuesPayPhase.collecting;
  }

  /// 그 요일의 금액 (이 회차에 없는 요일이면 null)
  int? amountOf(DuesDay day) =>
      amounts.where((a) => a.day == day).firstOrNull?.amount;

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
      payStart: _day(json['payStartDate']),
      collectionStarted: json['collectionStarted'] != false,
      baseFee: base,
      perSessionFee: per,
      amounts: [for (final a in amounts) ?DuesDayAmount.tryFromJson(a)]
        ..sort((a, b) => a.day.index.compareTo(b.day.index)),
    );
  }
}

/// 조 하나의 납부 현황 (`Detail.groups`)
class DuesGroupStatus {
  const DuesGroupStatus({
    required this.groupId,
    required this.day,
    required this.slot,
    required this.memberCount,
    required this.expected,
    required this.checkedCount,
    required this.amount,
  });

  final int groupId;
  final DuesDay day;

  /// "1-3시"
  final String slot;
  final int memberCount;

  /// 예상 금액 (서버 값: 요일 금액 × 인원)
  final int expected;

  /// 송금했다고 표시된 인원 (1차와 2차)
  final int checkedCount;

  /// 이 요일의 한 명 금액
  final int amount;

  /// 체크된 금액. 같은 조는 금액이 같다
  int get checkedAmount => checkedCount * amount;

  /// "월 1-3시"
  String get label => '${day.short} $slot';

  static DuesGroupStatus? _tryFromJson(Object? json, DuesRound round) {
    if (json is! Map) return null;
    final id = _int(json['groupId']);
    final day = DuesDay.of(json['dayOfWeek']);
    final slot = duesSlotLabel(json['timeSlot']);
    final members = _int(json['memberCount']);
    final expected = _int(json['expectedAmount']);
    final checked = _int(json['checkedCount']);
    final amount = day == null ? null : round.amountOf(day);
    if (id == null ||
        day == null ||
        slot == null ||
        members == null ||
        expected == null ||
        checked == null ||
        amount == null) {
      return null;
    }
    return DuesGroupStatus(
      groupId: id,
      day: day,
      slot: slot,
      memberCount: members,
      expected: expected,
      checkedCount: checked,
      amount: amount,
    );
  }
}

/// 회비 대상 부원 하나 (`Detail.members`). 이름과 학번은 화면에만 보인다
class DuesMember {
  const DuesMember({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.studentNo,
    required this.groupId,
    required this.level,
  });

  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final String studentNo;
  final int groupId;
  final MyDuesLevel level;

  /// 1차와 2차 모두 체크된 것이다
  bool get checked => level != MyDuesLevel.none;
  bool get confirmed => level == MyDuesLevel.confirmed;

  DuesMember withLevel(MyDuesLevel level) => DuesMember(
    userId: userId,
    name: name,
    distinctName: distinctName,
    studentNo: studentNo,
    groupId: groupId,
    level: level,
  );

  static DuesMember? _tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['userId']);
    final name = json['name'];
    final distinctName = json['distinctName'];
    final studentNo = json['studentNo'];
    final groupId = _int(json['groupId']);
    final level = myDuesLevelOf(json['level']);
    if (id == null || name is! String || groupId == null || level == null) {
      return null;
    }
    return DuesMember(
      userId: id,
      name: name,
      distinctName: distinctName is String ? distinctName : null,
      studentNo: studentNo is String ? studentNo : '',
      groupId: groupId,
      level: level,
    );
  }

  @override
  String toString() => 'DuesMember($userId)';
}

/// 미납, 1차, 2차 순서. 같은 상태는 이름순
List<DuesMember> sortDuesMembers(Iterable<DuesMember> members) =>
    [...members]..sort((a, b) {
      final byLevel = a.level.index.compareTo(b.level.index);
      if (byLevel != 0) return byLevel;
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.userId.compareTo(b.userId);
    });

/// 회차 상세 (`Detail`): 조별 현황과 회비 대상 부원
class DuesRoundDetail {
  const DuesRoundDetail({
    required this.round,
    required this.totalExpected,
    required this.groups,
    required this.members,
  });

  final DuesRound round;

  /// 전체 예상 회비 (서버가 지금 조원 수로 계산한 값)
  final int totalExpected;

  /// 요일과 시간대 순서 (서버가 정렬해서 준다)
  final List<DuesGroupStatus> groups;
  final List<DuesMember> members;

  /// 회비 대상 부원 수
  int get memberCount => groups.fold(0, (n, g) => n + g.memberCount);

  /// 이미 송금했다고 표시된 부원 수 (1차와 2차)
  int get checkedCount => groups.fold(0, (n, g) => n + g.checkedCount);

  /// 체크된 금액
  int get checkedAmount => groups.fold(0, (n, g) => n + g.checkedAmount);

  static DuesRoundDetail? tryFromJson(Object? json) {
    final round = DuesRound.tryFromJson(json);
    if (round == null || json is! Map) return null;
    final total = _int(json['totalExpectedAmount']);
    final groups = _list(json['groups']);
    final members = _list(json['members']);
    if (total == null || groups == null || members == null) return null;
    final g = [for (final x in groups) ?DuesGroupStatus._tryFromJson(x, round)];
    final m = [for (final x in members) ?DuesMember._tryFromJson(x)];
    // 하나라도 못 읽으면 합계가 틀린 채로 보이므로 전체를 어긋난 응답으로 본다
    if (g.length != groups.length || m.length != members.length) return null;
    return DuesRoundDetail(
      round: round,
      totalExpected: total,
      groups: g,
      members: m,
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
    this.payStart,
    this.amounts = const {},
  });

  final String name;
  final DateTime start;
  final DateTime end;

  /// null이면 보내지 않는다 (서버가 저장된 값을 그대로 둔다)
  final DateTime? payStart;
  final DateTime due;
  final int baseFee;
  final int perSessionFee;

  /// 보낼 요일별 금액 (안 보낸 요일은 서버가 정한다: 만들 때는 계산 금액, 고칠 때는 저장된 금액)
  final Map<DuesDay, int> amounts;

  Map<String, dynamic> toBody() => {
    'name': name,
    'startDate': serverDateText(start),
    'endDate': serverDateText(end),
    if (payStart != null) 'payStartDate': serverDateText(payStart!),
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
      (payStart == null || r.payStart == payStart) &&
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

/// 임원 홈의 "다음 회비 기간" 카드에 필요한 것
class DuesNextRound {
  const DuesNextRound({required this.last, required this.today});

  /// 활동 기간이 가장 늦게 끝나는 회차
  final DuesRound last;

  /// 서버의 오늘
  final DateTime today;

  bool get ended => last.end.isBefore(dayOnly(today));

  /// 마지막 회차가 끝나기 며칠 전부터 알리는가
  static const noticeDays = 7;

  /// 방학이면 다음 학기 시작일까지 며칠 이하로 남았을 때부터 알리는가
  static const vacationNoticeDays = 14;

  /// 알릴 것이 없으면 null: 회차가 하나도 없거나, 마지막 회차가 7일보다 더 남았거나,
  /// 학기가 등록돼 있는데 마지막 회차 뒤로 남은 학기 날짜가 없으면(곧 방학) 알리지 않는다.
  /// 방학(오늘이 등록된 학기 밖)이면 다음 학기 시작이 14일 이하로 남았을 때만 알린다
  static DuesNextRound? of({
    required List<DuesRound> rounds,
    required List<AdminSemester> semesters,
    required DateTime today,
  }) {
    if (rounds.isEmpty) return null;
    final last = rounds.reduce((a, b) => b.end.isAfter(a.end) ? b : a);
    final t = dayOnly(today);
    if (last.end.isAfter(DateTime(t.year, t.month, t.day + noticeDays))) {
      return null;
    }
    final daysLeft = semesters.any(
      (s) => s.end.isAfter(last.end) && !s.end.isBefore(t),
    );
    if (semesters.isNotEmpty && !daysLeft) return null;
    final inTerm = semesters.any(
      (s) => !s.start.isAfter(t) && !s.end.isBefore(t),
    );
    if (semesters.isNotEmpty && !inTerm) {
      final noticeEnd = DateTime(t.year, t.month, t.day + vacationNoticeDays);
      final opensSoon = semesters.any(
        (s) => s.start.isAfter(t) && !s.start.isAfter(noticeEnd),
      );
      if (!opensSoon) return null;
    }
    return DuesNextRound(last: last, today: t);
  }
}
