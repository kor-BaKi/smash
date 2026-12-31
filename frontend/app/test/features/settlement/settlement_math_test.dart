import 'package:app/features/settlement/settlement_math.dart';
import 'package:flutter_test/flutter_test.dart';

/// 정산 금액 계산과 입력 검증. 1인당 금액은 서버(`totalAmount / members.size()`, 정수 나눗셈)와 같아야 한다.
void main() {
  group('1인당 금액은 서버의 정수 나눗셈(내림)과 같다', () {
    // 서버 계산 `int amountPerPerson = totalAmount / members.size()` (Java: 양수는 내림)
    int server(int total, int people) => total ~/ people;

    test('여러 값(총액 × 인원 수)에서 같다', () {
      for (final total in [
        1,
        2,
        3,
        99,
        100,
        1000,
        3333,
        7000,
        9999,
        10000,
        10001,
        12345,
        54321,
        999999,
        1000000,
      ]) {
        for (var people = 1; people <= 12; people++) {
          expect(
            SettlementMath.perPerson(total, people),
            server(total, people),
            reason: '$total원 / $people명',
          );
        }
      }
    });

    test('구체적인 예: 10,000원 / 3명 = 3,333원, 남는 돈 1원', () {
      expect(SettlementMath.perPerson(10000, 3), 3333);
      expect(SettlementMath.leftover(10000, 3), 1);
    });

    test('나누어떨어지면 남는 돈이 없다', () {
      expect(SettlementMath.perPerson(12000, 4), 3000);
      expect(SettlementMath.leftover(12000, 4), 0);
    });

    test('총액이 인원보다 작으면 0원이다 (서버도 0원으로 계산한다)', () {
      expect(SettlementMath.perPerson(3, 4), 0);
      expect(SettlementMath.leftover(3, 4), 3);
    });

    test('1인당 금액 × 인원 + 남는 돈 = 총액', () {
      for (final total in [1, 7, 10001, 77777]) {
        for (var people = 1; people <= 9; people++) {
          expect(
            SettlementMath.perPerson(total, people) * people +
                SettlementMath.leftover(total, people),
            total,
          );
        }
      }
    });

    test('인원이 0명이면 0 (0으로 나누지 않는다)', () {
      expect(SettlementMath.perPerson(1000, 0), 0);
      expect(SettlementMath.leftover(1000, 0), 0);
    });
  });

  group('금액 표시와 읽기', () {
    test('천 단위 구분', () {
      expect(SettlementMath.formatNumber(0), '0');
      expect(SettlementMath.formatNumber(999), '999');
      expect(SettlementMath.formatNumber(1000), '1,000');
      expect(SettlementMath.formatNumber(12345), '12,345');
      expect(SettlementMath.formatNumber(1000000), '1,000,000');
      expect(SettlementMath.won(6500), '6,500원');
    });

    test('입력 글자에서 숫자만 읽는다', () {
      expect(SettlementMath.parseAmount('12,000'), 12000);
      expect(SettlementMath.parseAmount(' 7 000원 '), 7000);
      expect(SettlementMath.parseAmount(''), isNull);
      expect(SettlementMath.parseAmount('abc'), isNull);
      expect(SettlementMath.parseAmount('1234567890'), isNull, reason: '너무 길다');
    });

    test('입력 서식: 숫자만 받고 천 단위 구분을 넣는다', () {
      const f = ThousandsInputFormatter();
      TextEditingValue run(String text) => f.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: text),
      );
      expect(run('12000').text, '12,000');
      expect(run('1a2b3').text, '123');
      expect(run('').text, '');
      expect(run('abc').text, '');
      expect(run('1234567').text, '1,234,567');
      expect(run('12000').selection.baseOffset, 6, reason: '커서는 끝');
      expect(run('99999999999').text.replaceAll(',', '').length, 9);
    });

    test('확인 시각: yyyy-MM-ddTHH:mm → "12월 9일 14:30"', () {
      expect(SettlementMath.paidAtText('2026-12-09T14:30'), '12월 9일 14:30');
      expect(SettlementMath.paidAtText('2026-01-02T05:07'), '1월 2일 05:07');
      expect(SettlementMath.paidAtText(null), isNull);
      expect(SettlementMath.paidAtText('어제'), isNull);
    });
  });

  group('총액 검증', () {
    test('비었으면 입력하라는 안내', () {
      expect(SettlementMath.validateTotal(''), '택시비 총액을 입력해 주세요.');
      expect(SettlementMath.validateTotal('   '), '택시비 총액을 입력해 주세요.');
    });

    test('0원은 막는다 (서버는 막지 않는다)', () {
      expect(SettlementMath.validateTotal('0'), '1원 이상 입력해 주세요.');
      expect(SettlementMath.validateTotal('000'), '1원 이상 입력해 주세요.');
    });

    test('1원부터 상한(1,000,000원)까지 통과한다', () {
      expect(SettlementMath.validateTotal('1'), isNull);
      expect(SettlementMath.validateTotal('12,000'), isNull);
      expect(SettlementMath.validateTotal('1,000,000'), isNull);
    });

    test('상한을 넘으면 막는다', () {
      expect(
        SettlementMath.validateTotal('1,000,001'),
        '1,000,000원 이하로 입력해 주세요.',
      );
      expect(
        SettlementMath.validateTotal('99,999,999'),
        '1,000,000원 이하로 입력해 주세요.',
      );
      expect(
        SettlementMath.validateTotal('1234567890'),
        '1,000,000원 이하로 입력해 주세요.',
      );
    });

    test('숫자가 아닌 글자만 있으면 막는다', () {
      expect(SettlementMath.validateTotal('원'), isNotNull);
    });
  });

  group('은행과 계좌번호 검증', () {
    test('은행은 필수이고 안내가 고르기와 직접 입력에서 다르다', () {
      expect(
        SettlementMath.validateBank('', custom: false),
        '입금 받을 은행을 골라 주세요.',
      );
      expect(
        SettlementMath.validateBank('  ', custom: true),
        '은행 이름을 입력해 주세요.',
      );
      expect(SettlementMath.validateBank('국민은행', custom: false), isNull);
    });

    test('계좌번호: 숫자와 하이픈, 숫자 8~20자리', () {
      expect(SettlementMath.validateAccount(''), '계좌번호를 입력해 주세요.');
      expect(SettlementMath.validateAccount('123456-01-234567'), isNull);
      expect(SettlementMath.validateAccount('12345678'), isNull);
      expect(SettlementMath.validateAccount('12345678901234567890'), isNull);
      expect(SettlementMath.validateAccount('1234567'), '계좌번호를 다시 확인해 주세요.');
      expect(
        SettlementMath.validateAccount('123456789012345678901'),
        '계좌번호를 다시 확인해 주세요.',
      );
      expect(
        SettlementMath.validateAccount('12-34-56'),
        '계좌번호를 다시 확인해 주세요.',
        reason: '숫자 6자리',
      );
      expect(
        SettlementMath.validateAccount('1234 5678 90'),
        '계좌번호는 숫자와 하이픈(-)만 쓸 수 있어요.',
      );
      expect(
        SettlementMath.validateAccount('abc-12345678'),
        '계좌번호는 숫자와 하이픈(-)만 쓸 수 있어요.',
      );
      expect(
        SettlementMath.validateAccount('--------'),
        '계좌번호를 다시 확인해 주세요.',
        reason: '숫자가 없다',
      );
    });

    test('계좌번호 입력 서식은 숫자와 하이픈만 남긴다', () {
      final f = accountInputFormatter;
      final out = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '12 3a-4b'),
      );
      expect(out.text, '123-4');
    });

    test('자주 쓰는 은행 선택칩이 있다', () {
      expect(SettlementMath.banks, containsAll(['국민은행', '신한은행', '카카오뱅크']));
      expect(SettlementMath.banks.toSet().length, SettlementMath.banks.length);
    });
  });

  test('안내 문구에 SUITE가 못 그리는 글자가 없다', () {
    final texts = [
      SettlementMath.validateTotal('')!,
      SettlementMath.validateTotal('0')!,
      SettlementMath.validateTotal('1,000,001')!,
      SettlementMath.validateBank('', custom: false)!,
      SettlementMath.validateAccount('')!,
      SettlementMath.validateAccount('abc12345678')!,
      SettlementMath.validateAccount('1')!,
    ];
    for (final t in texts) {
      expect(RegExp('[–—•～✔✕›‹▾]').hasMatch(t), isFalse, reason: t);
      expect(t, isNot(contains('회원')), reason: t);
    }
  });
}
