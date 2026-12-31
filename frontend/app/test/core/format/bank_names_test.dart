import 'package:app/core/format/bank_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('토스 bank 값 변환', () {
    test('기업은행의 여러 모양이 모두 "기업"이 된다 (기기에서 확인한 값)', () {
      for (final name in [
        '기업',
        '기업은행',
        'IBK기업은행',
        'IBK 기업은행',
        'ibk기업',
        ' 기업 은행 ',
        'IBK',
      ]) {
        expect(tossBankValue(name), '기업', reason: name);
      }
    });

    test('주요 시중은행과 인터넷은행', () {
      const expected = {
        '국민은행': '국민',
        'KB국민은행': '국민',
        '신한은행': '신한',
        '신한': '신한',
        '우리은행': '우리',
        '하나은행': '하나',
        'KEB하나은행': '하나',
        '농협은행': '농협',
        'NH농협은행': '농협',
        '카카오뱅크': '카카오뱅크',
        '카뱅': '카카오뱅크',
        '토스뱅크': '토스뱅크',
        '케이뱅크': '케이뱅크',
        'K뱅크': '케이뱅크',
      };
      expected.forEach((input, toss) {
        expect(tossBankValue(input), toss, reason: input);
      });
    });

    test('목록의 모든 은행 이름은 자기 자신으로 바뀌고 이름이 겹치지 않는다', () {
      final seen = <String>{};
      for (final bank in koreanBanks) {
        expect(koreanBankOf(bank.name), same(bank), reason: bank.name);
        expect(koreanBankOf(bank.toss), same(bank), reason: bank.toss);
        expect(seen.add(bank.name), isTrue, reason: '중복 ${bank.name}');
      }
    });

    test('바꿀 수 없는 이름은 null이다 (빈 값, 공백, 모르는 은행, 일부만 맞는 이름)', () {
      for (final name in [
        null,
        '',
        '   ',
        '가짜상호저축',
        '기업은행지점',
        '은행',
        '국민은행 1234',
      ]) {
        expect(tossBankValue(name), isNull, reason: '$name');
      }
    });
  });
}
