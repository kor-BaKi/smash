import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 알림 토큰 요청이 끝나지 않아도 Android에서 로그아웃과 탈퇴가 끝난다 (Google Play 서비스가 없는 기기)
void main() {
  late FakeHttpAdapter http;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'access_token': 'a'});
    http = FakeHttpAdapter(
      (_) async => jsonResponse(200, {'success': true, 'data': null}),
    );
    final before = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = http;
    addTearDown(() => ApiClient.instance.httpClientAdapter = before);
    addTearDown(() => ApiClient.onSessionExpired = null);
  });

  AuthNotifier auth({
    Future<String?> Function()? token,
    Future<void> Function()? delete,
  }) => AuthNotifier(
    initial: AuthState(user: FakeAuthNotifier.fakeUser),
    pushToken: token,
    deletePushToken: delete,
  );

  Future<T> never<T>() => Completer<T>().future;

  /// [platform]에서 [action]을 시작하고 [wait]만큼 시간이 흐른 뒤 끝났는지
  Future<bool> finished(
    WidgetTester tester,
    TargetPlatform platform,
    Future<void> Function() action,
    Duration wait,
  ) async {
    var done = false;
    debugDefaultTargetPlatformOverride = platform;
    try {
      action().then((_) => done = true, onError: (Object _) => done = true);
      await tester.pump(wait);
      await tester.pump();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    return done;
  }

  const justBefore = Duration(milliseconds: 4900);
  const rest = Duration(milliseconds: 200);

  testWidgets('Android 로그아웃: 토큰을 5초까지만 기다리고, 서버 로그아웃까지 한 뒤 끝난다', (
    tester,
  ) async {
    final n = auth(token: never);
    expect(
      await finished(tester, TargetPlatform.android, n.logout, justBefore),
      isFalse,
    );
    expect(n.state.isLoggedIn, isTrue);
    await tester.pump(rest);
    await tester.pump();
    expect(n.state.isLoggedIn, isFalse);
    expect(http.count('/fcm/token'), 0, reason: '토큰을 모르면 지우기 요청은 보내지 않는다');
    expect(http.count('/auth/logout'), 1);
  });

  testWidgets('Android 로그아웃: 토큰을 바로 받으면 기다리지 않고 그 토큰만 지운다', (tester) async {
    final n = auth(token: () async => 'fake-token');
    expect(
      await finished(
        tester,
        TargetPlatform.android,
        n.logout,
        const Duration(milliseconds: 100),
      ),
      isTrue,
    );
    final delete = http.requests.firstWhere((r) => r.path == '/fcm/token');
    expect(delete.data, {'token': 'fake-token'});
    expect(delete.uri.query, isEmpty, reason: '토큰은 주소에 넣지 않는다');
    expect(http.count('/auth/logout'), 1);
  });

  testWidgets('Android 탈퇴 정리: 토큰 지우기가 끝나지 않아도 5초 뒤 로그인이 풀린다', (tester) async {
    final n = auth(delete: never);
    expect(
      await finished(
        tester,
        TargetPlatform.android,
        n.clearSessionAfterWithdrawal,
        justBefore,
      ),
      isFalse,
    );
    expect(n.state.isLoggedIn, isTrue);
    await tester.pump(rest);
    await tester.pump();
    expect(n.state.isLoggedIn, isFalse);
  });

  testWidgets('iPhone은 시간 제한 없이 전처럼 기다린다', (tester) async {
    expect(
      await finished(
        tester,
        TargetPlatform.iOS,
        auth(token: never).logout,
        const Duration(minutes: 1),
      ),
      isFalse,
    );
    expect(
      await finished(
        tester,
        TargetPlatform.iOS,
        auth(delete: never).clearSessionAfterWithdrawal,
        const Duration(minutes: 1),
      ),
      isFalse,
    );
  });

  test('등록할 때 쓴 토큰을 기억했다가, 로그아웃 때 다시 받지 않고 그것을 지운다', () async {
    http = FakeHttpAdapter(
      (o) async => jsonResponse(200, {
        'success': true,
        'data': o.path.endsWith('/auth/login')
            ? {
                'accessToken': 'a',
                'refreshToken': 'r',
                'user': {
                  'id': 1,
                  'name': '테스트',
                  'role': 'MEMBER',
                  'studentNo': '3',
                },
              }
            : null,
      }),
    );
    ApiClient.instance.httpClientAdapter = http;
    var asked = 0;
    final n = AuthNotifier(pushToken: () async => 'fake-token-${++asked}');
    await n.login('3', 'fake-input');
    expect(n.state.isLoggedIn, isTrue);
    expect(asked, 1);
    await n.logout();
    expect(n.state.isLoggedIn, isFalse);
    expect(asked, 1);
    final delete = http.requests.lastWhere(
      (r) => r.path == '/fcm/token' && r.method == 'DELETE',
    );
    expect(delete.data, {'token': 'fake-token-1'});

    // 다음 로그아웃에는 앞사람의 토큰을 쓰지 않는다
    n.state = AuthState(user: FakeAuthNotifier.fakeUser);
    await n.logout();
    expect(asked, 2, reason: '기억한 토큰이 없으니 다시 묻는다');
    expect(
      http.requests
          .lastWhere((r) => r.path == '/fcm/token' && r.method == 'DELETE')
          .data,
      {'token': 'fake-token-2'},
    );
  });

  for (final (name, token) in [('null', null), ('빈 글자', '')]) {
    test('토큰을 알 수 없으면($name) 지우기 요청을 보내지 않는다 (보내면 다른 기기의 알림까지 끊긴다)', () async {
      final n = auth(token: () async => token);
      await n.logout();
      expect(http.count('/fcm/token'), 0);
      expect(http.count('/auth/logout'), 1);
      expect(n.state.isLoggedIn, isFalse);
    });
  }

  test('처리 중에 또 부르면 새로 요청하지 않고, 처리 중인지 상태로 알린다', () async {
    final token = Completer<String?>();
    final n = auth(token: () => token.future);
    expect(n.state.loggingOut, isFalse);
    final first = n.logout();
    final second = n.logout();
    expect(n.state.loggingOut, isTrue);
    expect(n.state.isLoggedIn, isTrue);
    token.complete('fake-token');
    await Future.wait([first, second]);
    expect(n.state.isLoggedIn, isFalse);
    expect(n.state.loggingOut, isFalse);
    expect(http.count('/fcm/token'), 1);
    expect(http.count('/auth/logout'), 1);
  });
}
