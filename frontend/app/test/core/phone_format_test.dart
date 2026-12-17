import 'package:app/core/format/phone_format.dart';
import 'package:flutter_test/flutter_test.dart';

/// 전화번호 표시(하이픈으로 끊기)와 저장(숫자만) 규칙
void main() {
  group('formatPhone', () {
    for (final (raw, shown) in [
      ('01012345678', '010-1234-5678'),
      ('0101234567', '010-123-4567'),
      ('021234567', '02-123-4567'),
      ('0212345678', '02-1234-5678'),
      ('0311234567', '031-123-4567'),
      ('031-123-4567', '031-123-4567'),
    ]) {
      test('$raw → $shown', () => expect(formatPhone(raw), shown));
    }

    test('이미 하이픈이 섞여 저장된 값(옛 데이터)도 같은 모양이 된다', () {
      expect(formatPhone('010-12345678'), '010-1234-5678');
      expect(formatPhone('01-0123-45678'), '010-1234-5678');
      expect(formatPhone('010-1234-5678'), '010-1234-5678');
      expect(formatPhone('02-12345678'), '02-1234-5678');
      expect(
        formatPhone('010 1234 5678'),
        '010-1234-5678',
        reason: '공백도 같은 규칙',
      );
    });

    test('규칙에 안 맞는 값은 앞뒤 공백만 지운 입력 그대로 돌려준다', () {
      for (final raw in [
        '1234',
        '0101234',
        '010123456789',
        '02012345678',
        '+82 10-1234-5678',
        '821012345678',
        '010-1234-abcd',
        '(010) 1234-5678',
      ]) {
        expect(formatPhone(raw), raw, reason: raw);
      }
      expect(formatPhone('  +821012345678  '), '+821012345678');
    });

    test('null과 빈 값은 빈 글자이다', () {
      expect(formatPhone(null), '');
      expect(formatPhone(''), '');
      expect(formatPhone('   '), '');
    });
  });

  group('phoneDigits', () {
    test('숫자만 남긴다', () {
      expect(phoneDigits('010-1234-5678'), '01012345678');
      expect(phoneDigits(' 010 1234 5678 '), '01012345678');
      expect(phoneDigits('+82 10-1234-5678'), '821012345678');
      expect(phoneDigits(null), '');
      expect(phoneDigits('---'), '');
    });
  });
}
