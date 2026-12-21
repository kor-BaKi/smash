import 'package:app/core/api/api_client.dart';
import 'package:dio/dio.dart';

class AvailabilityApi {
  static final Dio _dio = ApiClient.instance;

  /// 전체 조 목록 조회: `GET /groups` (출석 현황이 쓴다)
  static Future<List<dynamic>> getGroups() async {
    final response = await _dio.get('/groups');
    return response.data['data'];
  }

  /// 가능 요일 제출 (전체 교체): `PUT /me/availability`. 서버가 저장한 가능 요일의 조 번호를 돌려준다
  static Future<List<int>> submitAvailability(List<int> groupIds) async {
    final response = await _dio.put(
      '/me/availability',
      data: {'groupIds': groupIds},
    );
    return _groupIds(response.data['data']);
  }

  /// 내 가능 요일 조회: `GET /me/availability` → 조 번호 목록
  static Future<List<int>> getMyAvailability() async {
    final response = await _dio.get('/me/availability');
    return _groupIds(response.data['data']);
  }

  /// 가능 요일 제출 현황 (관리자): `GET /admin/availability/status`
  static Future<Map<String, dynamic>> getStatus() async {
    final response = await _dio.get('/admin/availability/status');
    return (response.data['data'] as Map).cast<String, dynamic>();
  }

  static List<int> _groupIds(Object? data) => [
    for (final e in (data as List? ?? const []))
      if (e is Map && e['groupId'] is int) e['groupId'] as int,
  ];
}
