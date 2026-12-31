import 'auth_messages.dart';

/// 어긴 규칙. 앞에서부터 검사해서 처음 어긴 하나만 알린다.
enum PasswordRuleViolation { tooShort, noLetter, noDigit }

/// 새 비밀번호 규칙: **8자 이상이고 영문 1자 이상, 숫자 1자 이상을 포함**한다. 특수문자는 있어도 되고 없어도 된다.
///
/// 서버의 `PasswordPolicy`(가입 `SignupRequest`와 비밀번호 변경 `ChangePasswordRequest`가 같이 쓴다)와 같은 규칙이다.
/// 규칙이 바뀌면 서버와 함께 여기와 `password_rule_test.dart`의 표를 바꾼다.
///
/// - 영문은 ASCII 알파벳(a-z, A-Z)만, 숫자는 0-9만 센다 (한글 같은 다른 글자는 길이에만 센다)
/// - 길이는 글자(코드 포인트) 수이다. 서버도 코드 포인트로 센다
/// - 공백뿐인 값과 빈 값은 규칙을 지키지 못한 값이다 (서버는 입력 안내로 거절한다)
/// - **로그인과 탈퇴에는 쓰지 않는다**: 예전에 만든 비밀번호로도 들어오고 탈퇴할 수 있어야 한다
abstract final class PasswordRule {
  static const minLength = 8;

  static PasswordRuleViolation? check(String password) {
    if (password.runes.length < minLength) {
      return PasswordRuleViolation.tooShort;
    }
    final runes = password.runes;
    bool any(bool Function(int r) test) => runes.any(test);
    if (!any(_isLetter)) return PasswordRuleViolation.noLetter;
    if (!any((r) => r >= 0x30 && r <= 0x39)) {
      return PasswordRuleViolation.noDigit;
    }
    return null;
  }

  static bool _isLetter(int r) =>
      (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);

  /// 규칙을 지켰으면 null, 어겼으면 입력창 아래에 보일 문구
  static String? errorOf(String password) => switch (check(password)) {
    null => null,
    PasswordRuleViolation.tooShort => AuthMessages.passwordTooShort,
    PasswordRuleViolation.noLetter => AuthMessages.passwordNeedLetter,
    PasswordRuleViolation.noDigit => AuthMessages.passwordNeedDigit,
  };
}
