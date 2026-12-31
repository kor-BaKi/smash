/// 가입 대기 목록의 상태 (서버 값 PENDING / REJECTED). 활성(ACTIVE) 계정은 이 목록에 오지 않는다
enum WaitingStatus {
  beforeSignup('PENDING', '가입 전'),
  rejected('REJECTED', '불합격');

  const WaitingStatus(this.serverName, this.label);

  final String serverName;
  final String label;

  /// 모르는 상태이면 null (그 항목은 건너뛴다)
  static WaitingStatus? fromServer(Object? name) {
    for (final s in values) {
      if (s.serverName == name) return s;
    }
    return null;
  }
}

/// 아직 가입하지 않은 사람 한 명 (`GET /admin/members/pending`의 항목).
/// 합격으로 만들어졌거나 임원이 직접 등록한 계정이고, 지원자가 가입코드와 학번으로 가입하면 부원이 된다
class WaitingMember {
  const WaitingMember({
    required this.id,
    required this.name,
    required this.studentNo,
    required this.status,
  });

  final int id;
  final String name;
  final String studentNo;
  final WaitingStatus status;

  static WaitingMember? tryFromJson(Map<String, dynamic> json) {
    final status = WaitingStatus.fromServer(json['status']);
    if (status == null) return null;
    return WaitingMember(
      id: json['id'] as int,
      name: (json['name'] ?? '') as String,
      studentNo: (json['studentNo'] ?? '') as String,
      status: status,
    );
  }
}

/// 직접 등록 입력의 형식 확인.
///
/// - 이름과 학번: 앱이 이미 쓰는 규칙 그대로 "앞뒤 공백을 지우고 비어 있지 않을 것"이다
///   (가입 화면 `signup_page.dart`와 로그인 화면 `login_page.dart`의 학번 확인, 지원 폼 `apply.html`의 필수 확인과 같다. 학번 형식 규칙은 앱과 지원 폼 어디에도 없다)
/// - 전화번호: 비워 두는 것은 되고, 입력했다면 숫자와 하이픈(-)만 쓰고 숫자가 하나 이상 있어야 한다
///   (지원 폼과 부원 상세에는 전화번호 형식 규칙이 없어서 이 정도만 확인한다)
class WaitingRegisterRules {
  const WaitingRegisterRules._();

  static const phoneFormatMessage = '전화번호는 숫자와 하이픈(-)만 쓸 수 있어요.';

  static final _phoneChars = RegExp(r'^[0-9-]+$');
  static final _hasDigit = RegExp(r'[0-9]');

  /// 오류가 없으면 null. 문구에는 입력한 값을 넣지 않는다
  static String? phoneError(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return _phoneChars.hasMatch(t) && _hasDigit.hasMatch(t)
        ? null
        : phoneFormatMessage;
  }
}

/// 직접 등록 입력 (서버 계약의 필드만: 이름, 학번, 학과, 전화번호)
class WaitingRegisterInput {
  const WaitingRegisterInput({
    required this.name,
    required this.studentNo,
    this.department = '',
    this.phone = '',
  });

  final String name;
  final String studentNo;
  final String department;
  final String phone;
}
