/// 은행 이름 목록과 토스 송금 링크의 `bank` 값 변환 (한 곳에 모은다).
///
/// - 서버의 조 계좌 은행 이름은 조장이 직접 쓴 글자(1~30자)라서 "기업", "기업은행", "IBK기업은행"처럼 여러 모양이 온다
/// - 토스 링크의 `bank` 값은 짧은 이름이다 (은행 이름에서 "은행"을 뺀 것, 인터넷은행은 이름 그대로). 목록의 값은 모두 2026-12-23 아이폰에서 확인했다
/// - 은행을 추가할 때는 그 은행의 토스 값을 실기기에서 확인해야 한다 (송금 화면에 은행과 계좌번호가 채워지는지)
/// - 목록은 은행을 목록에서 고르는 화면(조 계좌 등록)의 기반이다: [koreanBanks]의 [KoreanBank.name]을 보여 주고 고른 이름을 서버에 저장한다
class KoreanBank {
  const KoreanBank({
    required this.name,
    required this.toss,
    this.aliases = const [],
  });

  /// 목록에 보이고 서버에 저장되는 이름
  final String name;

  /// 토스 링크의 `bank` 값
  final String toss;

  /// 조장이 다르게 쓸 수 있는 이름 (이름과 [toss]는 따로 적지 않아도 된다)
  final List<String> aliases;
}

const List<KoreanBank> koreanBanks = [
  KoreanBank(
    name: '국민은행',
    toss: '국민',
    aliases: ['KB', 'KB국민', 'KB국민은행', '케이비국민은행'],
  ),
  KoreanBank(name: '신한은행', toss: '신한'),
  KoreanBank(name: '우리은행', toss: '우리'),
  KoreanBank(name: '하나은행', toss: '하나', aliases: ['KEB하나', 'KEB하나은행', '외환은행']),
  KoreanBank(
    name: '농협은행',
    toss: '농협',
    aliases: ['NH', 'NH농협', 'NH농협은행', '농협중앙회'],
  ),
  KoreanBank(
    name: '기업은행',
    toss: '기업',
    aliases: ['IBK', 'IBK기업', 'IBK기업은행', '아이비케이기업은행'],
  ),
  KoreanBank(name: 'SC제일은행', toss: 'SC제일', aliases: ['제일은행', 'SC은행']),
  KoreanBank(name: '씨티은행', toss: '씨티', aliases: ['한국씨티은행']),
  KoreanBank(name: '카카오뱅크', toss: '카카오뱅크', aliases: ['카카오', '카뱅']),
  KoreanBank(name: '토스뱅크', toss: '토스뱅크', aliases: ['토스']),
  KoreanBank(name: '케이뱅크', toss: '케이뱅크', aliases: ['K뱅크']),
  KoreanBank(name: '부산은행', toss: '부산'),
  KoreanBank(name: '대구은행', toss: '대구', aliases: ['iM뱅크', '아이엠뱅크']),
  KoreanBank(name: '광주은행', toss: '광주'),
  KoreanBank(name: '전북은행', toss: '전북'),
  KoreanBank(name: '경남은행', toss: '경남'),
  KoreanBank(name: '제주은행', toss: '제주'),
  KoreanBank(name: '수협은행', toss: '수협', aliases: ['수협중앙회']),
  KoreanBank(name: '산업은행', toss: '산업', aliases: ['KDB', 'KDB산업', 'KDB산업은행']),
  KoreanBank(name: '새마을금고', toss: '새마을', aliases: ['MG새마을금고', '새마을금고중앙회']),
  KoreanBank(name: '신협', toss: '신협', aliases: ['신용협동조합']),
  KoreanBank(name: '우체국', toss: '우체국', aliases: ['우체국예금']),
];

String _normalize(String raw) =>
    raw.replaceAll(RegExp(r'[\s().,\-_/]'), '').toLowerCase();

final Map<String, KoreanBank> _byKey = () {
  final map = <String, KoreanBank>{};
  for (final bank in koreanBanks) {
    for (final key in [bank.name, bank.toss, ...bank.aliases]) {
      map.putIfAbsent(_normalize(key), () => bank);
    }
  }
  return map;
}();

/// 서버에 저장된 은행 이름에 맞는 은행 (공백, 괄호, 대소문자는 무시). 목록에 없는 이름이면 null
KoreanBank? koreanBankOf(String? name) {
  if (name == null) return null;
  final key = _normalize(name);
  if (key.isEmpty) return null;
  return _byKey[key];
}

/// 토스 링크의 `bank` 값. 바꿀 수 없는 이름이면 null (그때는 토스 단추를 숨기고 계좌번호 복사만 보인다)
String? tossBankValue(String? name) => koreanBankOf(name)?.toss;
