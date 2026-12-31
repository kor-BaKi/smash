import 'package:flutter/services.dart';

/// 정산 입력의 계산, 검증, 표시. 화면 없이 테스트할 수 있게 분리했다.
abstract final class SettlementMath {
  /// 총액의 상한(원). 택시 한 대의 요금으로는 넉넉하고 자릿수를 잘못 누른 입력은 걸러 낸다 (서버는 상한이 없다)
  static const int maxTotal = 1000000;

  /// 계좌번호의 숫자 길이 범위 (하이픈은 세지 않는다)
  static const int accountMinDigits = 8;
  static const int accountMaxDigits = 20;

  /// 자주 쓰는 은행 (선택칩). 이 밖의 은행은 직접 입력한다
  static const List<String> banks = [
    '국민은행',
    '신한은행',
    '우리은행',
    '하나은행',
    '농협은행',
    '기업은행',
    '카카오뱅크',
    '토스뱅크',
    '케이뱅크',
  ];

  /// 1인당 금액: **서버와 같다** — 총액을 탑승자 수(결제자 포함)로 나눈 몫 (정수 내림)
  static int perPerson(int total, int people) =>
      people <= 0 ? 0 : total ~/ people;

  /// 나누고 남는 금액
  static int leftover(int total, int people) =>
      people <= 0 ? 0 : total - perPerson(total, people) * people;

  /// 입력 글자에서 숫자만 뽑아 금액으로. 숫자가 없거나 너무 길면 null
  static int? parseAmount(String text) {
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty || digits.length > 9) return null;
    return int.parse(digits);
  }

  /// 천 단위 구분 표시: 1234567 → "1,234,567"
  static String formatNumber(int value) {
    final negative = value < 0;
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return '${negative ? '-' : ''}$buffer';
  }

  static String won(int value) => '${formatNumber(value)}원';

  /// 총액 검증 문구 (통과하면 null)
  static String? validateTotal(String text) {
    if (text.trim().isEmpty) return '택시비 총액을 입력해 주세요.';
    final value = parseAmount(text);
    if (value == null) return '${won(maxTotal)} 이하로 입력해 주세요.';
    if (value < 1) return '1원 이상 입력해 주세요.';
    if (value > maxTotal) return '${won(maxTotal)} 이하로 입력해 주세요.';
    return null;
  }

  static String? validateBank(String bank, {required bool custom}) {
    if (bank.trim().isEmpty) {
      return custom ? '은행 이름을 입력해 주세요.' : '입금 받을 은행을 골라 주세요.';
    }
    return null;
  }

  /// 계좌번호는 숫자와 하이픈(-)만 쓰고, 숫자가 [accountMinDigits]~[accountMaxDigits]자리여야 한다
  static String? validateAccount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '계좌번호를 입력해 주세요.';
    if (!RegExp(r'^[0-9-]+$').hasMatch(trimmed)) {
      return '계좌번호는 숫자와 하이픈(-)만 쓸 수 있어요.';
    }
    final digits = trimmed.replaceAll('-', '').length;
    if (digits < accountMinDigits || digits > accountMaxDigits) {
      return '계좌번호를 다시 확인해 주세요.';
    }
    return null;
  }

  /// 확인 시각 `yyyy-MM-ddTHH:mm` → "12월 9일 14:30" (모르는 모양이면 null)
  static String? paidAtText(String? paidAt) {
    if (paidAt == null) return null;
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})',
    ).firstMatch(paidAt);
    if (match == null) return null;
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    return '$month월 $day일 ${match.group(4)}:${match.group(5)}';
  }
}

/// 숫자만 받고 천 단위 구분(,)을 자동으로 넣는다. 커서는 항상 끝에 둔다
class ThousandsInputFormatter extends TextInputFormatter {
  const ThousandsInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    // 아주 긴 입력은 더 받지 않는다 (상한의 자릿수를 넘으면 검증이 알린다)
    final trimmed = digits.length > 9 ? digits.substring(0, 9) : digits;
    final text = SettlementMath.formatNumber(int.parse(trimmed));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// 숫자와 하이픈만 받는다
final accountInputFormatter = FilteringTextInputFormatter.allow(
  RegExp(r'[0-9-]'),
);
