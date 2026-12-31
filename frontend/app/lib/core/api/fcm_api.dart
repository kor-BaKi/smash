import 'package:dio/dio.dart';

import 'api_client.dart';

class FcmApi {
  static final Dio _dio = ApiClient.instance;

  // FCM 토큰 저장
  static Future<void> saveToken(
    String token,
    String deviceType, {
    CancelToken? cancelToken,
  }) async {
    await _dio.post(
      '/fcm/token',
      data: {'token': token, 'deviceType': deviceType},
      cancelToken: cancelToken,
    );
  }

  // FCM 토큰 삭제 (로그아웃 시, 이 기기 토큰만). 토큰 없이 부르면 서버가 모든 기기의 토큰을 지우므로 반드시 넣는다
  static Future<void> deleteToken(String token, {Options? options}) async {
    await _dio.delete(
      '/fcm/token',
      data: {'token': token},
      options: options,
    );
  }
}
