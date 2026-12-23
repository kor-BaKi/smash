import 'dart:async';

import '../../features/dues_member/dues_member_models.dart';
import '../../features/dues_member/dues_member_remote.dart';

/// 갤러리와 테스트의 가짜 계좌. **명백한 가짜 값만** 쓴다 (실제 계좌처럼 보이는 번호를 쓰지 않는다)
const fakeDuesAccount = MyDuesAccount(
  bankName: '기업은행',
  accountNumber: '000-000-000000',
  accountHolder: '가나다',
);

/// 은행 이름을 토스 값으로 바꿀 수 없는 가짜 계좌
const fakeDuesAccountUnknownBank = MyDuesAccount(
  bankName: '가짜상호저축',
  accountNumber: '000-000-000000',
  accountHolder: '가나다',
);

DateTime _d(int m, int d) => DateTime(2026, m, d);

/// 가짜 회차. 오늘은 2026-12-22, 기한은 12월 24일 (D-2). 금액 5,000 + 2,000 × 4 = 13,000
MyDuesRound fakeDuesRound({
  int id = 1,
  String name = '12월 회비',
  MyDuesLevel level = MyDuesLevel.none,
  bool reverted = false,
  bool overdue = false,
  DateTime? dueDate,
  int baseFee = 5000,
  int perSessionFee = 2000,
  int sessionCount = 4,
  int? amount,
  MyDuesAccount? account = fakeDuesAccount,
}) => MyDuesRound(
  roundId: id,
  name: name,
  startDate: _d(12, 1),
  endDate: _d(12, 31),
  dueDate: dueDate ?? (overdue ? _d(12, 20) : _d(12, 24)),
  today: _d(12, 22),
  overdue: overdue,
  sessionCount: sessionCount,
  baseFee: baseFee,
  perSessionFee: perSessionFee,
  amount: amount ?? baseFee + perSessionFee * sessionCount,
  level: level,
  reverted: reverted,
  account: account,
);

List<MyDuesHistoryItem> fakeDuesHistory() => [
  MyDuesHistoryItem(
    roundId: 3,
    name: '12월 회비',
    startDate: _d(12, 1),
    endDate: _d(12, 31),
    dueDate: _d(12, 24),
    amount: 13000,
    sessionCount: 4,
    level: MyDuesLevel.none,
  ),
  MyDuesHistoryItem(
    roundId: 2,
    name: '11월 회비',
    startDate: _d(11, 1),
    endDate: _d(11, 30),
    dueDate: _d(11, 24),
    amount: 11000,
    sessionCount: 3,
    level: MyDuesLevel.opened,
  ),
  MyDuesHistoryItem(
    roundId: 1,
    name: '10월 회비',
    startDate: _d(10, 1),
    endDate: _d(10, 31),
    dueDate: _d(10, 24),
    amount: 13000,
    sessionCount: 4,
    level: MyDuesLevel.confirmed,
  ),
];

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - [confirm]은 그 회차를 목록에서 뺀다 (서버는 2차가 되면 목록에서 뺀다)
/// - 오류 목록은 앞에서부터 한 번씩 그 호출을 그 오류로 실패시킨다. [applyConfirmOnError]이면 confirm이 실패해도 서버에는 반영된다
/// - [hangCurrent]이면 현재 목록 호출이 끝나지 않는다
class FakeMyDuesRemote extends MyDuesRemote {
  FakeMyDuesRemote({
    List<MyDuesRound> rounds = const [],
    List<MyDuesHistoryItem>? history,
    List<Object> currentErrors = const [],
    List<Object> openedErrors = const [],
    List<Object> confirmErrors = const [],
    List<Object> historyErrors = const [],
    this.applyConfirmOnError = false,
    this.hangCurrent = false,
    this.hangHistory = false,
  }) : rounds = [...rounds],
       history = history ?? const [],
       currentErrors = [...currentErrors],
       openedErrors = [...openedErrors],
       confirmErrors = [...confirmErrors],
       historyErrors = [...historyErrors];

  List<MyDuesRound> rounds;
  List<MyDuesHistoryItem> history;
  final List<Object> currentErrors;
  final List<Object> openedErrors;
  final List<Object> confirmErrors;
  final List<Object> historyErrors;
  bool applyConfirmOnError;
  bool hangCurrent;
  bool hangHistory;

  int currentCalls = 0;
  int historyCalls = 0;
  final List<int> openedCalls = [];
  final List<int> confirmCalls = [];

  @override
  Future<List<MyDuesRound>> fetchCurrent() async {
    currentCalls++;
    if (hangCurrent) return Completer<List<MyDuesRound>>().future;
    if (currentErrors.isNotEmpty) throw currentErrors.removeAt(0);
    return [...rounds];
  }

  @override
  Future<MyDuesLevel> opened(int roundId) async {
    openedCalls.add(roundId);
    if (openedErrors.isNotEmpty) throw openedErrors.removeAt(0);
    return MyDuesLevel.opened;
  }

  @override
  Future<MyDuesLevel> confirm(int roundId) async {
    confirmCalls.add(roundId);
    if (confirmErrors.isNotEmpty) {
      final error = confirmErrors.removeAt(0);
      if (applyConfirmOnError) rounds.removeWhere((r) => r.roundId == roundId);
      throw error;
    }
    rounds.removeWhere((r) => r.roundId == roundId);
    return MyDuesLevel.confirmed;
  }

  @override
  Future<List<MyDuesHistoryItem>> fetchHistory() async {
    historyCalls++;
    if (hangHistory) return Completer<List<MyDuesHistoryItem>>().future;
    if (historyErrors.isNotEmpty) throw historyErrors.removeAt(0);
    return [...history];
  }
}
