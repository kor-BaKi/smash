import 'dart:async';

import 'package:dio/dio.dart';

import '../../features/dues_admin/dues_admin_models.dart';
import '../../features/dues_admin/dues_admin_remote.dart';
import '../../features/dues_admin/dues_check_provider.dart';
import '../../features/dues_member/dues_member_models.dart' show MyDuesLevel;
import '../../features/free_period_admin/free_period_models.dart';
import '../../features/semester_admin/semester_admin_models.dart';
import 'fake_semester_admin.dart';

/// 갤러리와 테스트가 쓰는 "오늘" (서버 응답 머리글의 날짜 자리)
final DateTime fakeDuesToday = DateTime(2026, 12, 23);

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

/// 명백한 가짜 계좌 값
const fakeDuesBank = '기업은행';
const fakeDuesNumber = '000-000-000000';
const fakeDuesHolder = '가나다';

List<DuesDayAmount> _amounts(int count, int amount) => [
  for (final d in DuesDay.values)
    DuesDayAmount(day: d, sessionCount: count, amount: amount),
];

/// 진행 중 1개, 예정 1개, 지난 회차 1개
List<DuesRound> fakeDuesRounds() => [
  DuesRound(
    id: 3,
    name: '3월 회비',
    start: _d(2027, 3, 2),
    end: _d(2027, 3, 31),
    payStart: _d(2027, 3, 2),
    collectionStarted: false,
    due: _d(2027, 3, 10),
    baseFee: 5000,
    perSessionFee: 2000,
    amounts: _amounts(4, 13000),
  ),
  DuesRound(
    id: 2,
    name: '12월 회비',
    start: _d(2026, 12, 1),
    end: _d(2026, 12, 31),
    payStart: _d(2026, 12, 1),
    collectionStarted: true,
    due: _d(2026, 12, 28),
    baseFee: 5000,
    perSessionFee: 2000,
    amounts: _amounts(4, 13000),
  ),
  DuesRound(
    id: 1,
    name: '11월 회비',
    start: _d(2026, 11, 2),
    end: _d(2026, 11, 30),
    payStart: _d(2026, 11, 2),
    collectionStarted: true,
    due: _d(2026, 11, 10),
    baseFee: 5000,
    perSessionFee: 2000,
    amounts: _amounts(4, 13000),
  ),
];

/// 회비 대상 부원 [count]명 (조 10개에 차례로 나눈다). 앞에서부터 [checked]명이 체크돼 있고, 그중 셋에 하나는 1차다.
/// 이름과 학번은 명백한 가짜 값이다
List<DuesMember> fakeDuesMembers({int count = 80, int checked = 0}) => [
  for (var i = 0; i < count; i++)
    DuesMember(
      userId: i + 1,
      name: '부원${'${i + 1}'.padLeft(3, '0')}',
      studentNo: '${i + 1}'.padLeft(8, '0'),
      groupId: i % 10 + 1,
      level: i >= checked
          ? MyDuesLevel.none
          : i % 3 == 0
          ? MyDuesLevel.opened
          : MyDuesLevel.confirmed,
    ),
];

/// 서버의 상세 응답과 같은 계산 (조 10개, 금액 × 인원)
DuesRoundDetail fakeDuesDetail(DuesRound round, List<DuesMember> members) {
  final groups = [
    for (final a in fakeDuesAccounts())
      () {
        final mine = members.where((m) => m.groupId == a.groupId);
        final amount = round.amountOf(a.day)!;
        return DuesGroupStatus(
          groupId: a.groupId,
          day: a.day,
          slot: a.slot,
          memberCount: mine.length,
          expected: amount * mine.length,
          checkedCount: mine.where((m) => m.checked).length,
          amount: amount,
        );
      }(),
  ];
  return DuesRoundDetail(
    round: round,
    totalExpected: groups.fold(0, (sum, g) => sum + g.expected),
    groups: groups,
    members: members,
  );
}

/// 기기에 저장하지 않는 가짜 조 필터 기억
class FakeDuesFilterStorage extends DuesFilterStorage {
  FakeDuesFilterStorage([this.saved]);

  ({int? groupId})? saved;

  @override
  Future<({int? groupId})?> read() async => saved;

  @override
  Future<void> write(int? groupId) async => saved = (groupId: groupId);
}

/// 서버의 오류 응답 하나
DioException fakeDuesError(int status, [String? code]) {
  final o = RequestOptions(path: '/admin/dues');
  return DioException(
    requestOptions: o,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: o,
      statusCode: status,
      data: {
        'success': false,
        'error': {'code': code, 'message': '서버 문구'},
      },
    ),
  );
}

/// 조 10개. [registered]개까지 계좌가 있다. [bank]로 은행 이름을 바꿀 수 있다
List<DuesGroupAccount> fakeDuesAccounts({
  int registered = 10,
  String bank = fakeDuesBank,
}) {
  var i = 0;
  return [
    for (final day in DuesDay.values)
      for (final slot in const ['1-3시', '3-5시'])
        () {
          i++;
          final has = i <= registered;
          return DuesGroupAccount(
            groupId: i,
            day: day,
            slot: slot,
            bankName: has ? bank : null,
            accountNumber: has ? fakeDuesNumber : null,
            accountHolder: has ? fakeDuesHolder : null,
          );
        }(),
  ];
}

/// 서버를 건드리지 않는 가짜. 호출을 [calls]와 [drafts]에 기록하고, 미리보기는 서버의 규칙(평일, 자유활동과 학기 밖 제외)을 흉내 낸다.
/// - 오류 목록은 앞에서부터 한 번씩 그 호출을 실패시킨다. [applyOnError]이면 쓰기가 실패해도 서버에는 반영된 것이다
/// - [onPreview]가 있으면 미리보기를 그것이 대신한다 (늦은 응답 시험)
class FakeDuesAdminRemote extends DuesAdminRemote {
  FakeDuesAdminRemote({
    List<DuesRound>? rounds,
    List<DuesGroupAccount>? accounts,
    List<FreePeriod>? freePeriods,
    List<AdminSemester>? semesters,
    DateTime? today,
    List<Object> fetchErrors = const [],
    List<Object> detailErrors = const [],
    List<Object> previewErrors = const [],
    List<Object> writeErrors = const [],
    List<Object> accountFetchErrors = const [],
    this.applyOnError = false,
    this.noDateHeader = false,
    this.hangFetch = false,
    this.hangPreview = false,
    int checked = 0,
    int members = 80,
    List<DuesMember>? memberList,
    List<Object> paymentErrors = const [],
    List<Object> remindErrors = const [],
    this.paymentGate,
  }) : rounds = rounds ?? fakeDuesRounds(),
       accounts = accounts ?? fakeDuesAccounts(),
       freePeriods =
           freePeriods ??
           [FreePeriod(id: 1, start: _d(2027, 4, 19), end: _d(2027, 4, 23))],
       semesters = semesters ?? fakeSemesters(),
       today = today ?? fakeDuesToday,
       members =
           memberList ?? fakeDuesMembers(count: members, checked: checked),
       paymentErrors = [...paymentErrors],
       remindErrors = [...remindErrors],
       fetchErrors = [...fetchErrors],
       detailErrors = [...detailErrors],
       previewErrors = [...previewErrors],
       writeErrors = [...writeErrors],
       accountFetchErrors = [...accountFetchErrors];

  List<DuesRound> rounds;
  List<DuesGroupAccount> accounts;
  List<FreePeriod> freePeriods;
  List<AdminSemester> semesters;
  DateTime today;
  final List<Object> fetchErrors;
  final List<Object> detailErrors;
  final List<Object> previewErrors;
  final List<Object> writeErrors;
  final List<Object> accountFetchErrors;
  bool applyOnError;
  bool noDateHeader;
  bool hangFetch;
  bool hangPreview;
  List<DuesMember> members;
  final List<Object> paymentErrors;
  final List<Object> remindErrors;

  /// 있으면 체크 저장이 이것이 끝날 때까지 기다린다
  Completer<void>? paymentGate;

  /// 있으면 상세 응답이 **떠난 때의 값**을 들고 이것이 끝날 때까지 기다린다 (늦은 응답 시험)
  Completer<void>? detailGate;

  /// 오늘 독촉을 보낸 범위 (회차와 조. 조가 null이면 전체)
  final Set<(int, int?)> reminded = {};
  Future<DuesPreview> Function(int baseFee, int perSessionFee)? onPreview;

  /// 있으면 쓰기가 이것이 끝날 때까지 기다린다 (두 번 누르기 시험)
  Completer<void>? writeGate;

  final List<String> calls = [];
  final List<DuesRoundDraft> drafts = [];
  final List<DuesAccountInput> savedAccounts = [];
  int _nextId = 100;

  int count(String prefix) => calls.where((c) => c.startsWith(prefix)).length;

  @override
  Future<DuesRoundList> fetchRounds() async {
    calls.add('rounds');
    if (hangFetch) return Completer<DuesRoundList>().future;
    if (fetchErrors.isNotEmpty) throw fetchErrors.removeAt(0);
    return DuesRoundList(
      rounds: [...rounds],
      serverToday: noDateHeader ? null : today,
    );
  }

  @override
  Future<DuesDetailResult> fetchDetail(int id) async {
    calls.add('detail $id');
    if (hangFetch) return Completer<DuesDetailResult>().future;
    if (detailErrors.isNotEmpty) throw detailErrors.removeAt(0);
    final round = rounds.firstWhere((r) => r.id == id);
    final result = DuesDetailResult(
      detail: fakeDuesDetail(round, [...members]),
      serverToday: today,
    );
    await detailGate?.future;
    return result;
  }

  @override
  Future<MyDuesLevel> setPayment(int roundId, int userId, bool checked) async {
    calls.add('payment $roundId $userId $checked');
    final level = checked ? MyDuesLevel.confirmed : MyDuesLevel.none;
    void apply() => members = [
      for (final m in members)
        if (m.userId == userId) m.withLevel(level) else m,
    ];
    await paymentGate?.future;
    if (paymentErrors.isNotEmpty) {
      if (applyOnError) apply();
      throw paymentErrors.removeAt(0);
    }
    apply();
    return level;
  }

  @override
  Future<void> remind(int roundId, int? groupId) async {
    calls.add('remind $roundId ${groupId ?? 'all'}');
    if (remindErrors.isNotEmpty) throw remindErrors.removeAt(0);
    if (!reminded.add((roundId, groupId))) {
      throw fakeDuesError(409, 'REMINDER_ALREADY_SENT');
    }
  }

  @override
  Future<DuesPreview> preview({
    required DateTime start,
    required DateTime end,
    required int baseFee,
    required int perSessionFee,
  }) async {
    calls.add('preview $baseFee $perSessionFee');
    if (hangPreview) return Completer<DuesPreview>().future;
    if (previewErrors.isNotEmpty) throw previewErrors.removeAt(0);
    final custom = onPreview;
    if (custom != null) return custom(baseFee, perSessionFee);

    bool within(DateTime d, DateTime a, DateTime b) =>
        !d.isBefore(a) && !d.isAfter(b);
    final counted = {for (final d in DuesDay.values) d: <DateTime>[]};
    final free = {for (final d in DuesDay.values) d: <DateTime>[]};
    final outside = {for (final d in DuesDay.values) d: <DateTime>[]};
    for (
      var d = start;
      !d.isAfter(end);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (d.weekday > 5) continue;
      final day = DuesDay.values[d.weekday - 1];
      if (semesters.isNotEmpty &&
          !semesters.any((s) => within(d, s.start, s.end))) {
        outside[day]!.add(d);
      } else if (freePeriods.any((p) => within(d, p.start, p.end))) {
        free[day]!.add(d);
      } else {
        counted[day]!.add(d);
      }
    }
    final before = [
      for (final r in rounds)
        if (r.end.isBefore(start)) r.end,
    ]..sort();
    return DuesPreview(
      days: [
        for (final d in DuesDay.values)
          DuesPreviewDay(
            day: d,
            sessionCount: counted[d]!.length,
            amount: baseFee + perSessionFee * counted[d]!.length,
            dates: counted[d]!,
            freeDates: free[d]!,
            outOfSemesterDates: outside[d]!,
          ),
      ],
      freePeriods: [
        for (final p in freePeriods)
          if (periodsOverlap(start, end, p.start, p.end)) p,
      ],
      gapWeekdays: [
        if (before.isNotEmpty)
          for (
            var d = DateTime(
              before.last.year,
              before.last.month,
              before.last.day + 1,
            );
            d.isBefore(start);
            d = DateTime(d.year, d.month, d.day + 1)
          )
            if (d.weekday <= 5) d,
      ],
      overlapping: [
        for (final r in rounds)
          if (periodsOverlap(start, end, r.start, r.end))
            DuesRoundRef(id: r.id, name: r.name, start: r.start, end: r.end),
      ],
    );
  }

  DuesRound _made(int id, DuesRoundDraft d) => DuesRound(
    id: id,
    name: d.name,
    start: d.start,
    end: d.end,
    payStart: d.payStart ?? today,
    collectionStarted: !(d.payStart ?? today).isAfter(today),
    due: d.due,
    baseFee: d.baseFee,
    perSessionFee: d.perSessionFee,
    amounts: [
      for (final day in DuesDay.values)
        DuesDayAmount(
          day: day,
          sessionCount: 4,
          amount: d.amounts[day] ?? 13000,
        ),
    ],
  );

  Future<void> _write(void Function() apply) async {
    await writeGate?.future;
    if (writeErrors.isNotEmpty) {
      if (applyOnError) apply();
      throw writeErrors.removeAt(0);
    }
    apply();
  }

  @override
  Future<DuesRound> create(DuesRoundDraft draft) async {
    calls.add('create');
    drafts.add(draft);
    final made = _made(_nextId++, draft);
    await _write(() => rounds = [made, ...rounds]);
    return made;
  }

  @override
  Future<DuesRound> update(int id, DuesRoundDraft draft) async {
    calls.add('update $id');
    drafts.add(draft);
    final made = _made(id, draft);
    await _write(
      () => rounds = [
        for (final r in rounds)
          if (r.id == id) made else r,
      ],
    );
    return made;
  }

  @override
  Future<void> delete(int id) async {
    calls.add('delete $id');
    await _write(
      () => rounds = [
        for (final r in rounds)
          if (r.id != id) r,
      ],
    );
  }

  @override
  Future<List<DuesGroupAccount>> fetchAccounts() async {
    calls.add('accounts');
    if (hangFetch) return Completer<List<DuesGroupAccount>>().future;
    if (accountFetchErrors.isNotEmpty) throw accountFetchErrors.removeAt(0);
    return [...accounts];
  }

  @override
  Future<void> saveAccount(int groupId, DuesAccountInput input) async {
    calls.add('account $groupId');
    savedAccounts.add(input);
    await _write(
      () => accounts = [
        for (final a in accounts)
          if (a.groupId == groupId)
            DuesGroupAccount(
              groupId: a.groupId,
              day: a.day,
              slot: a.slot,
              bankName: input.bankName,
              accountNumber: input.accountNumber,
              accountHolder: input.accountHolder,
            )
          else
            a,
      ],
    );
  }
}
