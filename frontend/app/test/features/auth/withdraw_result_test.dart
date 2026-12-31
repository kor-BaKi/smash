import 'package:app/core/api/api_client.dart';
import 'package:app/features/auth/withdraw_result.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 탈퇴 실패를 서버의 답과 연결 상태로 나눈다 (진짜 AuthNotifier + 가짜 서버)
void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'a'});
    final before = ApiClient.instance.httpClientAdapter;
    addTearDown(() => ApiClient.instance.httpClientAdapter = before);
  });

  Future<ResponseBody> Function(RequestOptions) answer(
    int status,
    String code,
  ) =>
      (_) async => jsonResponse(status, {
        'success': false,
        'error': {'code': code, 'message': '서버 문구'},
      });
  Future<ResponseBody> Function(RequestOptions) broken(DioExceptionType type) =>
      (o) async => throw DioException(requestOptions: o, type: type);

  for (final (name, handler, result) in [
    (
      '성공',
      (RequestOptions _) async => jsonResponse(200, {'success': true}),
      WithdrawResult.done,
    ),
    ('틀린 비밀번호', answer(400, 'INVALID_PASSWORD'), WithdrawResult.wrongPassword),
    ('겹침', answer(409, 'CONCURRENT_REQUEST'), WithdrawResult.concurrent),
    ('마지막 임원', answer(400, 'LAST_ADMIN'), WithdrawResult.lastAdmin),
    ('너무 많이 시도', answer(429, 'TOO_MANY_ATTEMPTS'), WithdrawResult.tooMany),
    ('앞 요청으로 이미 탈퇴됨', answer(404, 'RESOURCE_NOT_FOUND'), WithdrawResult.done),
    ('입력 오류', answer(400, 'INVALID_INPUT'), WithdrawResult.failed),
    ('서버 오류', answer(500, 'SERVER_ERROR'), WithdrawResult.failed),
    ('연결 끊김', broken(DioExceptionType.connectionError), WithdrawResult.offline),
    (
      '연결 시간 초과',
      broken(DioExceptionType.connectionTimeout),
      WithdrawResult.offline,
    ),
    (
      '보낸 뒤 답이 없음',
      broken(DioExceptionType.receiveTimeout),
      WithdrawResult.unknown,
    ),
  ]) {
    test(name, () async {
      final http = FakeHttpAdapter(handler);
      ApiClient.instance.httpClientAdapter = http;
      final n = AuthNotifier();
      addTearDown(n.dispose);
      expect(await n.withdraw('a'), result);
      expect(http.count('/me/withdraw'), 1);
      expect(result.message, isNot(contains('서버 문구')));
      expect(result.message == null, result == WithdrawResult.done);
    });
  }
}
