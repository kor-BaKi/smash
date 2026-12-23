import '../../core/format/bank_names.dart';

// 부원 쪽 회비: 서버(`MyDuesResponses`)가 주는 값의 모델.
//
// 계좌번호는 금융 정보다: 이 파일의 어떤 값도 계좌번호를 글자로 내보내지 않는다(`toString`은 가려 둔다).
// 앱 안에 저장하지 않고 메모리 상태로만 둔다.

/// 회차별 내 상태. 올라가기만 하고(미납 → 1차 → 2차) 내리는 것은 임원만 한다
enum MyDuesLevel { none, opened, confirmed }

MyDuesLevel? myDuesLevelOf(Object? raw) => switch (raw) {
  'NONE' => MyDuesLevel.none,
  'OPENED' => MyDuesLevel.opened,
  'CONFIRMED' => MyDuesLevel.confirmed,
  _ => null,
};

DateTime? _day(Object? raw) {
  if (raw is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
  if (m == null) return null;
  final d = DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
  // 2월 30일 같은 값은 다른 날로 넘어간다: 어긋난 값으로 본다
  return d.month == int.parse(m.group(2)!) ? d : null;
}

int? _int(Object? raw) => raw is int ? raw : null;

/// 내 조의 입금 계좌 (서버가 내 조의 것만 준다)
class MyDuesAccount {
  const MyDuesAccount({
    required this.bankName,
    required this.accountNumber,
    required this.accountHolder,
  });

  final String bankName;
  final String accountNumber;
  final String accountHolder;

  static MyDuesAccount? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final bank = json['bankName'];
    final number = json['accountNumber'];
    final holder = json['accountHolder'];
    if (bank is! String || number is! String || holder is! String) return null;
    if (number.trim().isEmpty) return null;
    return MyDuesAccount(
      bankName: bank,
      accountNumber: number,
      accountHolder: holder,
    );
  }

  /// 화면에 보이는 계좌번호는 입력한 그대로다 (서버가 주는 모양)
  /// 토스 링크의 bank 값. 은행 이름을 바꿀 수 없으면 null (토스 단추를 보이지 않는다)
  String? get tossBank => tossBankValue(bankName);

  @override
  String toString() => 'MyDuesAccount(...)';
}

/// 아직 2차 확인이 되지 않은 회차 하나 (`GET /me/dues/current`의 항목)
class MyDuesRound {
  const MyDuesRound({
    required this.roundId,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.dueDate,
    required this.today,
    required this.overdue,
    required this.sessionCount,
    required this.baseFee,
    required this.perSessionFee,
    required this.amount,
    required this.level,
    required this.reverted,
    required this.account,
  });

  final int roundId;
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final DateTime dueDate;

  /// 서버의 오늘 (D-day 계산은 이것으로만 한다. 앱 시계를 쓰지 않는다)
  final DateTime today;

  /// 서버가 센 "기한이 지났는가" (기한 < 오늘)
  final bool overdue;
  final int sessionCount;
  final int baseFee;
  final int perSessionFee;
  final int amount;
  final MyDuesLevel level;

  /// 임원이 되돌렸고 아직 2차가 아니다
  final bool reverted;

  /// 내 조 계좌. 아직 등록하지 않았으면 null
  final MyDuesAccount? account;

  /// 금액이 "기본 행사비 + 1회 체육관비 × 횟수"와 같을 때만 풀어서 보여 준다
  /// (임원이 요일 금액을 직접 고쳤으면 다르다)
  bool get hasBreakdown => amount == baseFee + perSessionFee * sessionCount;

  /// 기한까지 남은 날 (서버의 오늘 기준. 지났으면 음수)
  int get daysLeft => dueDate.difference(today).inDays;

  static MyDuesRound? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['roundId']);
    final name = json['name'];
    final start = _day(json['startDate']);
    final end = _day(json['endDate']);
    final due = _day(json['dueDate']);
    final today = _day(json['today']);
    final overdue = json['overdue'];
    final sessions = _int(json['sessionCount']);
    final base = _int(json['baseFee']);
    final per = _int(json['perSessionFee']);
    final amount = _int(json['amount']);
    final level = myDuesLevelOf(json['level']);
    final reverted = json['reverted'];
    if (id == null ||
        name is! String ||
        start == null ||
        end == null ||
        due == null ||
        today == null ||
        overdue is! bool ||
        sessions == null ||
        base == null ||
        per == null ||
        amount == null ||
        level == null ||
        reverted is! bool) {
      return null;
    }
    return MyDuesRound(
      roundId: id,
      name: name,
      startDate: start,
      endDate: end,
      dueDate: due,
      today: today,
      overdue: overdue,
      sessionCount: sessions,
      baseFee: base,
      perSessionFee: per,
      amount: amount,
      level: level,
      reverted: reverted,
      account: MyDuesAccount.tryFromJson(json['account']),
    );
  }

  @override
  String toString() => 'MyDuesRound($roundId)';
}

/// 납부 기한이 빠른 것이 위. 같으면 시작일이 빠른 것, 그래도 같으면 회차 번호 순
List<MyDuesRound> sortMyDuesRounds(Iterable<MyDuesRound> rounds) {
  final list = [...rounds];
  list.sort((a, b) {
    final byDue = a.dueDate.compareTo(b.dueDate);
    if (byDue != 0) return byDue;
    final byStart = a.startDate.compareTo(b.startDate);
    return byStart != 0 ? byStart : a.roundId.compareTo(b.roundId);
  });
  return list;
}

/// 내 정보의 회비 내역 항목 (`GET /me/dues/history`)
class MyDuesHistoryItem {
  const MyDuesHistoryItem({
    required this.roundId,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.dueDate,
    required this.amount,
    required this.sessionCount,
    required this.level,
  });

  final int roundId;
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final DateTime dueDate;
  final int amount;
  final int sessionCount;
  final MyDuesLevel level;

  static MyDuesHistoryItem? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = _int(json['roundId']);
    final name = json['name'];
    final start = _day(json['startDate']);
    final end = _day(json['endDate']);
    final due = _day(json['dueDate']);
    final amount = _int(json['amount']);
    final sessions = _int(json['sessionCount']);
    final level = myDuesLevelOf(json['level']);
    if (id == null ||
        name is! String ||
        start == null ||
        end == null ||
        due == null ||
        amount == null ||
        sessions == null ||
        level == null) {
      return null;
    }
    return MyDuesHistoryItem(
      roundId: id,
      name: name,
      startDate: start,
      endDate: end,
      dueDate: due,
      amount: amount,
      sessionCount: sessions,
      level: level,
    );
  }
}
