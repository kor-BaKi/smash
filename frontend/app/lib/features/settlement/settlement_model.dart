import '../../core/format/person_name.dart';

/// 정산 응답(`GET`, `POST`의 data)의 납부 한 줄: 결제자를 뺀 탑승자 한 명
class SettlementPayment {
  const SettlementPayment({
    required this.userId,
    required this.userName,
    this.distinctName,
    required this.isPaid,
    this.paidAt,
  });

  final int userId;
  final String userName;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(userName, distinctName);

  /// 결제자가 "확인했어요"를 눌렀는가 (탑승자가 스스로 표시하는 기능은 서버에 없다)
  final bool isPaid;

  /// 확인한 시각 `yyyy-MM-ddTHH:mm` (서버가 분까지만 준다). 확인 전이면 null
  final String? paidAt;

  factory SettlementPayment.fromJson(Map<String, dynamic> json) =>
      SettlementPayment(
        userId: json['userId'] as int,
        userName: (json['userName'] ?? '') as String,
        distinctName: json['distinctName'] as String?,
        isPaid: (json['isPaid'] ?? false) as bool,
        paidAt: json['paidAt'] as String?,
      );

  SettlementPayment copyWith({
    bool? isPaid,
    String? paidAt,
    bool clearPaidAt = false,
  }) => SettlementPayment(
    userId: userId,
    userName: userName,
    distinctName: distinctName,
    isPaid: isPaid ?? this.isPaid,
    paidAt: clearPaidAt ? null : (paidAt ?? this.paidAt),
  );
}

/// 호차 하나의 정산. 서버가 계산한 값(1인당 금액)을 그대로 쓴다.
class SettlementInfo {
  const SettlementInfo({
    required this.id,
    required this.payerName,
    this.payerDistinctName,
    required this.payerUserId,
    required this.totalAmount,
    required this.amountPerPerson,
    required this.accountBank,
    required this.accountNumber,
    required this.payments,
  });

  final int id;
  final String payerName;

  /// 결제자의 구분 이름 (없으면 null)
  final String? payerDistinctName;

  String get shownPayerName => personName(payerName, payerDistinctName);
  final int payerUserId;
  final int totalAmount;

  /// 서버가 `총액 ÷ 탑승자 수(결제자 포함)`를 정수로 내림해서 준 값
  final int amountPerPerson;
  final String accountBank;
  final String accountNumber;

  /// 결제자를 뺀 탑승자들의 납부 상태
  final List<SettlementPayment> payments;

  factory SettlementInfo.fromJson(Map<String, dynamic> json) => SettlementInfo(
    id: json['id'] as int,
    payerName: (json['payerName'] ?? '') as String,
    payerDistinctName: json['payerDistinctName'] as String?,
    payerUserId: json['payerUserId'] as int,
    totalAmount: json['totalAmount'] as int,
    amountPerPerson: json['amountPerPerson'] as int,
    accountBank: (json['accountBank'] ?? '') as String,
    accountNumber: (json['accountNumber'] ?? '') as String,
    payments: [
      for (final raw in (json['payments'] as List? ?? const []))
        SettlementPayment.fromJson(Map<String, dynamic>.from(raw as Map)),
    ],
  );

  /// 계좌 정보가 없다 (탈퇴한 결제자의 계좌는 서버가 "-"로 지운다)
  bool get hasAccount {
    bool real(String v) => v.trim().isNotEmpty && v.trim() != '-';
    return real(accountBank) && real(accountNumber);
  }

  /// 송금해야 하는 사람 수 (결제자 제외)
  int get riderCount => payments.length;

  /// 확인된 사람 수
  int get confirmedCount => payments.where((p) => p.isPaid).length;

  /// 받아야 할 금액 합계와, 그중 확인한 금액 (1인당 금액 × 사람 수)
  int get receivableTotal => amountPerPerson * riderCount;
  int get confirmedTotal => amountPerPerson * confirmedCount;

  SettlementPayment? paymentOf(int userId) {
    for (final p in payments) {
      if (p.userId == userId) return p;
    }
    return null;
  }

  SettlementInfo withPayments(List<SettlementPayment> next) => SettlementInfo(
    id: id,
    payerName: payerName,
    payerDistinctName: payerDistinctName,
    payerUserId: payerUserId,
    totalAmount: totalAmount,
    amountPerPerson: amountPerPerson,
    accountBank: accountBank,
    accountNumber: accountNumber,
    payments: next,
  );

  /// 계좌번호가 로그나 오류 보고에 섞이지 않도록 문자열로 바꿔도 계좌를 숨긴다
  @override
  String toString() =>
      'SettlementInfo(id: $id, total: $totalAmount, riders: $riderCount)';
}
