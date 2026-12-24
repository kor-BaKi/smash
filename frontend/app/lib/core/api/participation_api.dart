import 'package:dio/dio.dart';

import 'api_client.dart';

class ParticipationApi {
  static final Dio _dio = ApiClient.instance;

  /// 내 참여 기록 조회 (달력 탭): `GET /me/participations?from=yyyy-MM-dd&to=yyyy-MM-dd`.
  /// 서버는 로그인한 본인의 기록만 주고, 응답의 `periods`에 요청한 날짜와 겹치는 보장 기간마다 보장 횟수와 참여 횟수를,
  /// `today`에 서버의 오늘을 담아 준다.
  static Future<Map<String, dynamic>> getMine(String from, String to) async {
    final response = await _dio.get(
      '/me/participations',
      queryParameters: {'from': from, 'to': to},
    );
    return Map<String, dynamic>.from(response.data['data'] as Map);
  }
}
