import 'package:dio/dio.dart';

import '../../core/api/api_client.dart';
import '../../core/error/error_messages.dart';

/// 앱을 켤 때 저장된 로그인 정보를 서버에서 확인하는 일의 상태. [done]이 아니면 시작 화면(`/start`)에 머문다
enum StartupCheck {
  /// 끝났다: 로그인됐거나, 로그인 정보가 없거나 거절됐다
  done,

  /// 처음 확인하는 중
  checking,

  /// 연결이 되지 않는다
  offline,

  /// 서버가 답하지 않거나 오류로 답했다 (배포 중에도 이렇다)
  server;

  bool get failed => this == offline || this == server;

  /// 확인이 실패한 까닭. 로그인이 거절된 것(401)이면 [done]
  static StartupCheck ofFailure(Object error) {
    if (error is! DioException) return server;
    if (error.response?.statusCode == 401) {
      final refresh = ApiClient.refreshFailureOf(error);
      return refresh == null ? done : ofFailure(refresh);
    }
    return ErrorMessages.of(error) == ErrorMessages.offline ? offline : server;
  }
}
