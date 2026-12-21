class UserInfo {
  final int id;
  final String name;
  final String role;
  final int? groupId;
  final String studentNo;

  UserInfo({
    required this.id,
    required this.name,
    required this.role,
    this.groupId,
    required this.studentNo,
  });

  // factory 생성자 -> JSON을 객체로 변환할 때 사용
  factory UserInfo.fromJson(Map<String, dynamic> json) {
    return UserInfo(
      id: json['id'],
      name: json['name'],
      role: json['role'],
      groupId: json['groupId'],
      studentNo: json['studentNo'] ?? '',
    );
  }
  bool get isAdmin => role == 'ADMIN';

  /// 화면에 보이는 값이 모두 같으면 같은 사용자 정보다 (조용히 다시 받았을 때 바뀐 것이 없으면 화면을 다시 그리지 않는다)
  @override
  bool operator ==(Object other) =>
      other is UserInfo &&
      other.id == id &&
      other.name == name &&
      other.role == role &&
      other.groupId == groupId &&
      other.studentNo == studentNo;

  @override
  int get hashCode => Object.hash(id, name, role, groupId, studentNo);
}

class AuthResponse {
  final String accessToken;
  final String refreshToken;
  final UserInfo user;

  AuthResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.user,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      accessToken: json['data']['accessToken'],
      refreshToken: json['data']['refreshToken'],
      user: UserInfo.fromJson(json['data']['user']),
    );
  }
}
