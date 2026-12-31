/// 전화번호 표시와 저장 규칙 (앱에서 전화번호를 보여 주거나 서버로 보내는 곳이 함께 쓴다).
///
/// - 서버에는 숫자만 보낸다 ([phoneDigits])
/// - 화면에는 하이픈으로 끊어 보인다 ([formatPhone]). 저장된 값에 하이픈이 섞여 있어도(옛 데이터) 같은 모양으로 보인다
library;

final RegExp _nonDigit = RegExp(r'[^0-9]');
final RegExp _plainPhone = RegExp(r'^[0-9\-\s]+$');

/// 숫자만 남긴다 (하이픈, 공백, 그 밖의 글자는 지운다). null이면 빈 글자이다
String phoneDigits(String? raw) => (raw ?? '').replaceAll(_nonDigit, '');

/// 화면에 보일 전화번호.
///
/// - 휴대전화와 10자리 지역번호는 3-3-4 또는 3-4-4: `01012345678` → `010-1234-5678`, `0101234567` → `010-123-4567`
/// - 서울(02)은 9자리 2-3-4, 10자리 2-4-4: `021234567` → `02-123-4567`, `0212345678` → `02-1234-5678`
/// - 숫자, 하이픈, 공백만으로 된 값만 다듬는다. 0으로 시작하지 않거나 자릿수가 맞지 않거나 국가번호(+82) 같은 다른 글자가 있으면
///   앞뒤 공백만 지운 입력 그대로 돌려준다 (잘못 끊어서 번호를 틀리게 보이지 않는다)
String formatPhone(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return '';
  if (!_plainPhone.hasMatch(text)) return text;
  final d = phoneDigits(text);
  if (!d.startsWith('0')) return text;
  if (d.startsWith('02')) {
    if (d.length == 9) {
      return '${d.substring(0, 2)}-${d.substring(2, 5)}-${d.substring(5)}';
    }
    if (d.length == 10) {
      return '${d.substring(0, 2)}-${d.substring(2, 6)}-${d.substring(6)}';
    }
    return text;
  }
  if (d.length == 11) {
    return '${d.substring(0, 3)}-${d.substring(3, 7)}-${d.substring(7)}';
  }
  if (d.length == 10) {
    return '${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6)}';
  }
  return text;
}
