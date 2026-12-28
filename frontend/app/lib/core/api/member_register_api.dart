import 'package:dio/dio.dart';

import 'api_client.dart';

class MemberRegisterApi {
  static final Dio _dio = ApiClient.instance;

  // 단건 등록
  static Future<Map<String, dynamic>> registerOne({
    required String name,
    required String studentNo,
    String? department,
    String? phone,
    String? joinTerm,
  }) async {
    final response = await _dio.post(
      '/admin/members',
      data: {
        'name': name,
        'studentNo': studentNo,
        if (department != null) 'department': department,
        if (phone != null) 'phone': phone,
        if (joinTerm != null) 'joinTerm': joinTerm,
      },
    );
    return response.data['data'];
  }

  // 대량 등록
  static Future<Map<String, dynamic>> registerBulk(
    List<Map<String, String>> members,
  ) async {
    final response = await _dio.post(
      '/admin/members/bulk',
      data: {'members': members},
    );
    return response.data['data'];
  }

  // 지원자(PENDING) 목록 조회
  static Future<List<dynamic>> getPendingApplicants() async {
    final response = await _dio.get('/admin/members/pending');
    return response.data['data'];
  }

  // 불합격 처리
  static Future<void> reject(int userId) async {
    await _dio.patch('/admin/members/$userId/reject');
  }

  // 불합격 취소(복구)
  static Future<void> restore(int userId) async {
    await _dio.patch('/admin/members/$userId/restore');
  }

  // 전체 유저 목록 조회
  static Future<List<dynamic>> getAllMembers() async {
    final response = await _dio.get('/admin/members');
    return response.data['data'];
  }

  // 특정 조 소속 부원 목록
  static Future<List<dynamic>> getGroupMembers(int groupId) async {
    final response = await _dio.get('/admin/groups/$groupId/members');
    return response.data['data'];
  }

  // 가입 대기 계정(가입 전, 불합격) 삭제. 서버가 PENDING 또는 REJECTED이고 삭제되지 않은 계정만 지운다.
  // 가입 대기 관리가 쓴다 (활동 중인 부원은 지우지 못한다: 409 MEMBER_NOT_PENDING)
  static Future<void> deletePendingMember(int userId) async {
    await _dio.delete('/admin/members/pending/$userId');
  }

  // 부원 삭제. 활동 중인 부원도 지운다 (부원 상세와 부원 관리가 쓴다).
  // 가입 대기 관리는 더 이상 쓰지 않는다: 가입 대기 삭제는 [deletePendingMember]를 쓴다
  static Future<void> deleteMember(int userId) async {
    await _dio.delete('/admin/members/$userId');
  }

  // 부원 상세 조회
  static Future<Map<String, dynamic>> getMember(int userId) async {
    final response = await _dio.get('/admin/members/$userId');
    return response.data['data'];
  }

  // 권한 변경
  static Future<void> changeRole(int userId, String role) async {
    await _dio.patch(
      '/admin/members/$userId/role',
      queryParameters: {'role': role},
    );
  }

  // 개인 메모 추가
  static Future<void> addNote(int userId, String content) async {
    await _dio.post(
      '/admin/members/$userId/notes',
      queryParameters: {'content': content},
    );
  }

  // 개인 메모 삭제
  static Future<void> deleteNote(int noteId) async {
    await _dio.delete('/admin/members/notes/$noteId');
  }

  // 부원 정보 수정
  static Future<void> updateMemberInfo(
    int userId, {
    String? department,
    String? phone,
  }) async {
    await _dio.patch(
      '/admin/members/$userId/info',
      data: {
        if (department != null) 'department': department,
        if (phone != null) 'phone': phone,
      },
    );
  }

  // 구분 이름 정하기, 고치기 (이름이 같은 부원을 가려 보이는 이름)
  static Future<void> setDistinctName(int userId, String distinctName) async {
    await _dio.put(
      '/admin/members/$userId/distinct-name',
      data: {'distinctName': distinctName},
    );
  }

  // 구분 이름 지우기 (정한 것이 없어도 성공한다)
  static Future<void> clearDistinctName(int userId) async {
    await _dio.delete('/admin/members/$userId/distinct-name');
  }

  // 부조장 지정
  static Future<void> assignViceLeader(int groupId, int userId) async {
    await _dio.patch(
      '/admin/groups/$groupId/vice-leader',
      data: {'viceLeaderUserId': userId},
    );
  }

  // 부조장 해제
  static Future<void> removeViceLeader(int groupId) async {
    await _dio.delete('/admin/groups/$groupId/vice-leader');
  }
}
