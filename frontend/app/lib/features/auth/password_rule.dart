import 'auth_messages.dart';

/// 어긴 규칙. 앞에서부터 검사해서 처음 어긴 하나만 알린다.
enum PasswordRuleViolation { tooShort, noLetter, noDigit, noSpecial }

/// 새 비밀번호 규칙: **8자 이상이고 영문, 숫자, 특수문자를 모두 포함**한다.
///
/// 서버(`ChangePasswordRequest.newPassword`의 `@Pattern`, 비밀번호 변경 API)의 규칙을 그대로 옮긴 것이다.
/// 가입과 비밀번호 변경이 이 함수 하나를 쓴다. 규칙이 바뀌면 서버와 함께 여기와 `password_rule_test.dart`의 표를 바꾼다.
///
/// - 영문은 ASCII 알파벳(a-z, A-Z)만, 숫자는 0-9만 센다 (한글 같은 다른 글자는 길이에만 센다)
/// - 특수문자는 [specialChars]만 센다 (`~`, 백틱, 공백은 센 글자가 아니다). 서버의 허용 범위와 같다
/// - 길이는 글자(코드 포인트) 수이다. 서버의 정규식 `.{8,}`와 같다
/// - **로그인과 탈퇴에는 쓰지 않는다**: 예전에 더 약한 규칙으로 만든 비밀번호로도 들어오고 탈퇴할 수 있어야 한다
abstract final class PasswordRule {
  static const minLength = 8;

  /// 서버 정규식 `[!@#$%^&*()_+\-=\[\]{};':"\\|,.<>\/?]`의 글자들
  static const specialChars = r'''!@#$%^&*()_+-=[]{};':"\|,.<>/?''';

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
    final specials = specialChars.runes.toSet();
    if (!any(specials.contains)) return PasswordRuleViolation.noSpecial;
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
    PasswordRuleViolation.noSpecial => AuthMessages.passwordNeedSpecial,
  };
}
