import 'package:app/core/api/api_client.dart';
import 'package:app/core/api/auth_api.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 내 정보가 서버에 보내는 호출이 옛 설정 화면과 같다: 경로, 방식, 보내는 값, 받은 값을 읽는 방법.
void main() {
  late HttpClientAdapter original;
  late FakeHttpAdapter http;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  void serve(Future<ResponseBody> Function(RequestOptions o) handler) {
    http = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = http;
  }

  group('알림 설정 (ApiProfileDataSource)', () {
    const source = ApiProfileDataSource();

    test('읽기는 GET /notification/setting 이고 세 값을 그대로 읽는다', () async {
      serve(
        (o) async => jsonResponse(200, {
          'success': true,
          'data': {
            'pollNotification': false,
            'settlementNotification': true,
            'activityNotification': false,
          },
        }),
      );
      final settings = await source.loadNotificationSettings();
      expect(
        settings,
        const NotificationSettings(
          poll: false,
          settlement: true,
          activity: false,
        ),
      );
      expect(http.requests.single.method, 'GET');
      expect(http.requests.single.path, endsWith('/notification/setting'));
    });

    test('서버가 모르는 값은 켜짐으로 읽는다 (옛 화면과 같다)', () async {
      serve(
        (o) async =>
            jsonResponse(200, {'success': true, 'data': <String, Object>{}}),
      );
      expect(
        await source.loadNotificationSettings(),
        const NotificationSettings(),
      );
    });

    test('읽기가 실패하면 예외를 던진다 (화면이 안내를 띄운다)', () async {
      serve((o) async => jsonResponse(500));
      expect(source.loadNotificationSettings(), throwsA(isA<DioException>()));
    });

    test('저장은 PUT /notification/setting 이고 세 값을 모두 보낸다', () async {
      serve(
        (o) async =>
            jsonResponse(200, {'success': true, 'data': <String, Object>{}}),
      );
      await source.saveNotificationSettings(
        const NotificationSettings(
          poll: false,
          settlement: true,
          activity: false,
        ),
      );
      final request = http.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, endsWith('/notification/setting'));
      expect(request.data, {
        'pollNotification': false,
        'settlementNotification': true,
        'activityNotification': false,
      });
    });

    test('저장이 실패하면 예외를 던진다 (화면이 알림을 띄우고 되돌린다)', () async {
      serve((o) async => jsonResponse(500));
      expect(
        source.saveNotificationSettings(const NotificationSettings()),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('계정 호출 (AuthApi)', () {
    test('비밀번호 변경은 PATCH /auth/password 이고 현재, 새 비밀번호를 보낸다', () async {
      serve((o) async => jsonResponse(200, {'success': true}));
      await AuthApi.changePassword(
        currentPassword: 'old-pw',
        newPassword: 'new-pw-1!',
      );
      final request = http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, endsWith('/auth/password'));
      expect(request.data, {
        'currentPassword': 'old-pw',
        'newPassword': 'new-pw-1!',
      });
    });

    test('탈퇴는 POST /me/withdraw 이고 비밀번호를 보낸다', () async {
      serve((o) async => jsonResponse(200, {'success': true}));
      await AuthApi.withdraw(password: 'my-pw');
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, endsWith('/me/withdraw'));
      expect(request.data, {'password': 'my-pw'});
    });

    test('로그아웃은 POST /auth/logout 이다', () async {
      serve((o) async => jsonResponse(200, {'success': true}));
      await AuthApi.logout();
      expect(http.requests.single.method, 'POST');
      expect(http.requests.single.path, endsWith('/auth/logout'));
    });
  });
}
