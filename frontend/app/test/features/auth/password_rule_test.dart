import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/password_rule.dart';
import 'package:flutter_test/flutter_test.dart';

/// 새 비밀번호 규칙 표. 서버(`PasswordPolicy`)의 규칙과 어긋나지 않도록 같은 값으로 고정한다:
/// 8자 이상, 영문(a-z, A-Z) 1자 이상, 숫자(0-9) 1자 이상. 특수문자는 있어도 없어도 된다.
/// 서버의 `PasswordPolicyTest`와 같은 통과, 거부 값을 쓴다 (서버 규칙을 바꿀 때는 이 표도 같이 바꾼다).
void main() {
  group('통과 (규칙을 모두 지킨다)', () {
    for (final p in [
      'abcd1234', // 영문+숫자 8자, 특수문자 없음
      'ABCD1234', // 대문자만 있어도 영문이다
      'a1aaaaaa', // 정확히 8자
      'Passw0rd#2025', // 영문+숫자+특수문자
      'abcd1234!',
      'abcd1234~', // 특수문자의 종류는 상관없다
      'abcd 1234', // 공백이 들어 있어도 된다
      '한글비밀번호a1', // 다른 글자는 길이에만 센다
      'a1가나다라마바사아',
      'abcdefghijklmnopqrstuvwxyz0123456789', // 긴 비밀번호
    ]) {
      test('"$p"', () {
        expect(PasswordRule.check(p), isNull);
        expect(PasswordRule.errorOf(p), isNull);
      });
    }
  });

  group('길이: 8자 미만', () {
    for (final p in ['', 'a', 'a1', 'abc1234', 'a1!a1!a', 'a1aaaaa']) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.tooShort);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordTooShort);
      });
    }

    test('옛 가입 규칙(4자 이상)을 지킨 비밀번호는 규칙에 안 맞는다', () {
      expect(PasswordRule.check('pass'), PasswordRuleViolation.tooShort);
      expect(PasswordRule.check('pw12'), PasswordRuleViolation.tooShort);
    });

    test('글자 수는 코드 포인트로 센다 (서버와 같다)', () {
      // a1 + 이모지 5개 = 7자, 6개 = 8자
      expect(
        PasswordRule.check('a1😀😀😀😀😀'),
        PasswordRuleViolation.tooShort,
      );
      expect(PasswordRule.check('a1😀😀😀😀😀😀'), isNull);
    });
  });

  group('영문 없음', () {
    for (final p in [
      '12345678',
      '123456789012',
      '!!!!1111',
      '1234!@#\$',
      '한글한글한글한글1',
      '１２３４５６７８',
    ]) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.noLetter);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordNeedLetter);
      });
    }

    test('공백만 8자 이상이어도 거부한다 (영문이 없다)', () {
      expect(PasswordRule.check('        '), PasswordRuleViolation.noLetter);
    });
  });

  group('숫자 없음', () {
    for (final p in [
      'abcdefgh',
      'abcdefghijk',
      'ABCDEFGH#',
      'abcdefgh한글',
      'abcdefg１!',
      'abcd!@#\$',
    ]) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.noDigit);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordNeedDigit);
      });
    }
  });

  group('특수문자는 필수가 아니다 (있어도 없어도 통과)', () {
    for (final ch in ['', '!', '@', '#', '~', '`', ' ', '€', '※']) {
      test('"abcd123$ch"', () {
        expect(PasswordRule.check('abcd123$ch'.padRight(8, 'z')), isNull);
      });
    }

    test('규칙 위반 종류에 특수문자 항목이 없다', () {
      expect(PasswordRuleViolation.values.map((v) => v.name), [
        'tooShort',
        'noLetter',
        'noDigit',
      ]);
    });
  });

  group('여러 규칙을 어기면 앞에서부터 하나만 알린다 (길이 → 영문 → 숫자)', () {
    test('길이와 영문과 숫자를 모두 어기면 길이', () {
      expect(PasswordRule.check('가나'), PasswordRuleViolation.tooShort);
    });
    test('영문과 숫자를 어기면 영문', () {
      expect(PasswordRule.check('가나다라마바사아'), PasswordRuleViolation.noLetter);
    });
    test('숫자만 어기면 숫자', () {
      expect(PasswordRule.check('abcdefgh'), PasswordRuleViolation.noDigit);
    });
  });

  group('문구', () {
    test('안내와 오류 문구는 해요체이고 규칙을 그대로 말하며 "특수문자"가 없다', () {
      expect(AuthMessages.passwordRuleHelp, '8자 이상이며 영문과 숫자를 포함해야 해요');
      expect(AuthMessages.passwordTooShort, '8자 이상으로 입력해 주세요.');
      expect(AuthMessages.passwordNeedLetter, '영문을 포함해 주세요.');
      expect(AuthMessages.passwordNeedDigit, '숫자를 포함해 주세요.');
      for (final m in [
        AuthMessages.passwordRuleHelp,
        AuthMessages.passwordSubtitle,
        AuthMessages.passwordTooShort,
        AuthMessages.passwordNeedLetter,
        AuthMessages.passwordNeedDigit,
      ]) {
        expect(m, isNot(contains('특수문자')));
      }
    });
    test('가입 화면의 부제는 도움말과 같은 문구이다', () {
      expect(AuthMessages.passwordSubtitle, AuthMessages.passwordRuleHelp);
    });
  });
}
