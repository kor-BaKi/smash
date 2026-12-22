/// 가입코드 한 건 (서버 `GET /admin/invite-codes` 항목: `id`, `code`, `isActive`)
class InviteCode {
  const InviteCode({
    required this.id,
    required this.code,
    required this.isActive,
  });

  final int id;

  /// 영문 대문자와 숫자 8글자 (서버가 만든 값 그대로)
  final String code;
  final bool isActive;

  /// 모양이 맞지 않으면 null (앱이 깨지지 않게 건너뛴다)
  static InviteCode? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final code = json['code'];
    final active = json['isActive'];
    if (id is! int || code is! String || code.isEmpty || active is! bool) {
      return null;
    }
    return InviteCode(id: id, code: code, isActive: active);
  }

  InviteCode withActive(bool value) =>
      InviteCode(id: id, code: code, isActive: value);

  @override
  bool operator ==(Object other) =>
      other is InviteCode &&
      other.id == id &&
      other.code == code &&
      other.isActive == isActive;

  @override
  int get hashCode => Object.hash(id, code, isActive);
}

/// 4글자씩 끊은 조각 ("ABCD1234" → ["ABCD", "1234"]). 복사되는 값은 끊지 않은 원래 코드이다
List<String> inviteCodeGroups(String code) => [
  for (var i = 0; i < code.length; i += 4)
    code.substring(i, i + 4 > code.length ? code.length : i + 4),
];

const _spoken = {
  'A': '에이',
  'B': '비',
  'C': '씨',
  'D': '디',
  'E': '이',
  'F': '에프',
  'G': '지',
  'H': '에이치',
  'I': '아이',
  'J': '제이',
  'K': '케이',
  'L': '엘',
  'M': '엠',
  'N': '엔',
  'O': '오',
  'P': '피',
  'Q': '큐',
  'R': '알',
  'S': '에스',
  'T': '티',
  'U': '유',
  'V': '브이',
  'W': '더블유',
  'X': '엑스',
  'Y': '와이',
  'Z': '제트',
  '0': '영',
  '1': '일',
  '2': '이',
  '3': '삼',
  '4': '사',
  '5': '오',
  '6': '육',
  '7': '칠',
  '8': '팔',
  '9': '구',
};

/// 스크린리더가 글자 단위로 읽는 말 ("A1B2" → "에이 일 비 이")
String inviteCodeSpoken(String code) => [
  for (final ch in code.split('')) _spoken[ch.toUpperCase()] ?? ch,
].join(' ');
