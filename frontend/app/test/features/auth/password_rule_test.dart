import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/password_rule.dart';
import 'package:flutter_test/flutter_test.dart';

/// 새 비밀번호 규칙 표. 서버(`ChangePasswordRequest.newPassword`의 `@Pattern`)의 규칙과 어긋나지 않도록 고정한다:
/// `^(?=.*[a-zA-Z])(?=.*[0-9])(?=.*[!@#$%^&*()_+\-=\[\]{};':"\\|,.<>\/?]).{8,}$`
/// 서버 규칙을 바꿀 때는 이 표도 같이 바꾼다.
void main() {
  group('통과 (규칙을 모두 지킨다)', () {
    for (final p in [
      'abcd1234!', // 가장 흔한 모양
      'ABCD1234!', // 대문자만 있어도 영문이다
      'a1!aaaaa', // 정확히 8자
      'Passw0rd#2025',
      'a1!한글비밀번호', // 다른 글자는 길이에만 센다
      '!1aaaaaaaaaaaaaaaaaaaa', // 긴 비밀번호
      '      a1!', // 공백은 글자 수에는 센다 (서버의 `.`도 공백을 센다)
    ]) {
      test('"$p"', () {
        expect(PasswordRule.check(p), isNull);
        expect(PasswordRule.errorOf(p), isNull);
      });
    }
  });

  group('길이: 8자 미만', () {
    for (final p in ['', 'a', 'a1!', 'abc1!', 'abcd12!', 'a1!aaaa']) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.tooShort);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordTooShort);
      });
    }

    test('옛 가입 규칙(4자 이상)을 지킨 비밀번호는 이제 규칙에 안 맞는다', () {
      expect(PasswordRule.check('pass'), PasswordRuleViolation.tooShort);
      expect(PasswordRule.check('pw12'), PasswordRuleViolation.tooShort);
    });

    test('글자 수는 코드 포인트로 센다 (서버 정규식의 `.`과 같다)', () {
      // 이모지 하나는 UTF-16으로 2칸이지만 한 글자다: a1! + 이모지 4개 = 7자
      expect(PasswordRule.check('a1!😀😀😀😀'), PasswordRuleViolation.tooShort);
      expect(PasswordRule.check('a1!😀😀😀😀😀'), isNull);
    });
  });

  group('영문 없음', () {
    for (final p in ['12345678!', '!!!!1111', '가나다라1234!', '１２３４５６７８!']) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.noLetter);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordNeedLetter);
      });
    }
  });

  group('숫자 없음', () {
    for (final p in ['abcdefgh!', 'ABCDEFGH#', 'abcdefgh한글!', 'abcdefg１!']) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.noDigit);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordNeedDigit);
      });
    }
  });

  group('특수문자 없음', () {
    for (final p in [
      'abcd1234',
      'ABCD1234',
      'abcd 1234', // 공백은 특수문자가 아니다
      'abcd1234~', // ~ 는 서버가 특수문자로 세지 않는다
      'abcd1234`', // 백틱도 아니다
      'abcd1234한글',
    ]) {
      test('"$p"', () {
        expect(PasswordRule.check(p), PasswordRuleViolation.noSpecial);
        expect(PasswordRule.errorOf(p), AuthMessages.passwordNeedSpecial);
      });
    }
  });

  group('허용하는 특수문자는 서버 정규식의 글자와 같다', () {
    const allowed = r'''!@#$%^&*()_+-=[]{};':"\|,.<>/?''';
    for (final ch in allowed.split('')) {
      test('"$ch" 통과', () => expect(PasswordRule.check('abcd123$ch'), isNull));
    }
    test('글자 수가 서버의 문자 목록과 같다 (한 글자도 빠지거나 늘지 않았다)', () {
      expect(PasswordRule.specialChars, allowed);
      expect(allowed.length, 30);
    });
    for (final ch in ['~', '`', ' ', '€', '※']) {
      test('"$ch" 는 특수문자가 아니다', () {
        expect(
          PasswordRule.check('abcd123$ch'),
          PasswordRuleViolation.noSpecial,
        );
      });
    }
  });

  group('여러 규칙을 어기면 앞에서부터 하나만 알린다 (길이 → 영문 → 숫자 → 특수문자)', () {
    test('길이와 영문과 숫자와 특수문자를 모두 어기면 길이', () {
      expect(PasswordRule.check('가나'), PasswordRuleViolation.tooShort);
    });
    test('영문과 숫자와 특수문자를 어기면 영문', () {
      expect(PasswordRule.check('가나다라마바사아'), PasswordRuleViolation.noLetter);
    });
    test('숫자와 특수문자를 어기면 숫자', () {
      expect(PasswordRule.check('abcdefgh'), PasswordRuleViolation.noDigit);
    });
    test('특수문자만 어기면 특수문자', () {
      expect(PasswordRule.check('abcdefg1'), PasswordRuleViolation.noSpecial);
    });
  });

  group('문구', () {
    test('도움말과 오류 문구는 해요체이고 규칙을 그대로 말한다', () {
      expect(AuthMessages.passwordRuleHelp, '8자 이상, 영문, 숫자, 특수문자를 모두 포함해 주세요');
      expect(AuthMessages.passwordTooShort, '8자 이상으로 입력해 주세요.');
      expect(AuthMessages.passwordNeedLetter, '영문을 포함해 주세요.');
      expect(AuthMessages.passwordNeedDigit, '숫자를 포함해 주세요.');
      expect(AuthMessages.passwordNeedSpecial, '특수문자(!, @, # 등)를 포함해 주세요.');
    });
    test('가입 화면의 부제는 도움말과 같은 문구이다', () {
      expect(AuthMessages.passwordSubtitle, AuthMessages.passwordRuleHelp);
    });
  });
}
