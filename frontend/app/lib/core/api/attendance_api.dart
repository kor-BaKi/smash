import 'package:dio/dio.dart';

import 'api_client.dart';

/// 임원 출석 현황. 세 조회는 모두 `date`(yyyy-MM-dd)만 보낸다: 서버가 그 날짜가 든 보장 기간을 찾아서 센다
class AttendanceApi {
  static final Dio _dio = ApiClient.instance;

  /// 전체 조 목록 (`GET /groups`)과 응답 머리글의 시각 (서버의 오늘을 아는 데 쓴다)
  static Future<({List<dynamic> groups, String? dateHeader})>
  getGroups() async {
    final response = await _dio.get('/groups');
    return (
      groups: response.data['data'] as List,
      dateHeader: response.headers.value('date'),
    );
  }

  // E-1. 조별 충족 현황
  static Future<Map<String, dynamic>> getAttendance({
    required int groupId,
    required String date,
  }) async {
    final response = await _dio.get(
      '/admin/attendance',
      queryParameters: {'groupId': groupId, 'date': date},
    );
    return response.data['data'];
  }

  // E-2. 아직 덜 채운 부원 (끝난 기간이면 미달 부원)
  static Future<List<dynamic>> getShortfall(String date) async {
    final response = await _dio.get(
      '/admin/attendance/shortfall',
      queryParameters: {'date': date},
    );
    return response.data['data'];
  }

  // E-3. 타조참 인원
  static Future<List<dynamic>> getOtherGroup(String date) async {
    final response = await _dio.get(
      '/admin/attendance/other-group',
      queryParameters: {'date': date},
    );
    return response.data['data'];
  }
}
