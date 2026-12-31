import 'dart:async';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/storage/token_storage.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/page/login_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/push/push_registrar.dart';
import 'package:app/features/push/push_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 진짜 AuthNotifier와 ApiClient로 본 알림 토큰 등록: 401 갱신, 로그인이 풀리는 모든 길에서 취소, 화면과 연결 복귀
void main() {
  late FakeHttpAdapter http;
  late FakeHttpAdapter refresh;
  late StreamController<String> changes;
  late Duration now;

  /// 등록 요청의 답. [access]는 요청에 붙은 액세스 토큰이다
  late Future<ResponseBody> Function(String access) register;

  ResponseBody success([Object? data]) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody unauthorized() => jsonResponse(401, {
    'success': false,
    'error': {'code': 'UNAUTHORIZED', 'message': '서버 문구'},
  });
  Map<String, Object?> user(String no) => {
    'id': 1,
    'name': '테스트',
    'role': 'MEMBER',
    'studentNo': no,
  };

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    now = Duration.zero;
    changes = StreamController<String>.broadcast(sync: true);
    register = (_) async => success();
    http = FakeHttpAdapter((o) async {
      if (o.path.endsWith('/auth/login')) {
        final no = (o.data as Map)['studentNo'] as String;
        return success({
          'accessToken': 'A$no',
          'refreshToken': 'R$no',
          'user': user(no),
        });
      }
      if (o.path.endsWith('/me')) return success(user('1'));
      if (o.path.endsWith('/fcm/token') && o.method == 'POST') {
        return register('${o.headers['Authorization']}');
      }
      return success();
    });
    refresh = FakeHttpAdapter((_) async => refreshOk('A1-new', 'R1-new'));
    final before = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = http;
    ApiClient.refreshAdapterForTest = refresh;
    addTearDown(() {
      ApiClient.instance.httpClientAdapter = before;
      ApiClient.refreshAdapterForTest = null;
      return changes.close();
    });
  });

  AuthNotifier auth() => AuthNotifier(
    uptime: () => now,
    pushToken: () async => 'fake-token',
    deletePushToken: () async {},
    pushTokenChanges: () => changes.stream,
  );

  /// [d]만큼 시간이 흐르고, 그때 보낸 요청이 끝난다 (Dio가 짧은 타이머를 쓴다)
  Future<void> pass(WidgetTester tester, Duration d) async {
    now += d;
    await tester.pump(d);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  /// 가짜 시계에서 [work]가 끝날 때까지 돌린다 (끝나지 않으면 실패)
  Future<void> finish(WidgetTester tester, Future<void> work) async {
    var done = false;
    unawaited(work.then((_) => done = true));
    for (var i = 0; i < 100 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(done, isTrue);
  }

  Future<void> login(WidgetTester tester, AuthNotifier n, [String no = '1']) =>
      finish(tester, n.login(no, 'fake-input'));

  /// 등록 요청에 붙은 액세스 토큰들
  List<String> registered() => [
    for (final r in http.requests)
      if (r.path.endsWith('/fcm/token') && r.method == 'POST')
        '${r.headers['Authorization']}'.replaceFirst('Bearer ', ''),
  ];

  Future<ResponseBody> error(String _) async => jsonResponse(500);
  final total = PushRegistrar.retryDelays.fold(Duration.zero, (a, b) => a + b);

  test('401이면 로그인을 갱신해 다시 보내고, 등록되면 끝이다', () async {
    register = (access) async =>
        access == 'Bearer A1' ? unauthorized() : success();
    final n = auth();
    addTearDown(n.dispose);
    await n.login('1', 'fake-input');
    expect(refresh.requests, hasLength(1));
    expect(registered(), hasLength(2));
    expect(registered().last, 'A1-new');
    expect(await TokenStorage.getRefreshToken(), 'R1-new');
    expect(n.state.isLoggedIn, isTrue);
  });

  testWidgets('갱신도 거절되면 안내와 함께 로그인 화면으로 가고 더 시도하지 않는다', (tester) async {
    register = (_) async => unauthorized();
    refresh = FakeHttpAdapter((_) async => jsonResponse(401));
    ApiClient.refreshAdapterForTest = refresh;
    final push = FakePushSource();
    addTearDown(push.close);
    late AuthNotifier n;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => n = auth()),
          pushSourceProvider.overrideWithValue(push),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
        ],
        child: const SmashApp(),
      ),
    );
    await tester.pumpAndSettle();
    await login(tester, n);
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text(AuthMessages.sessionExpired), findsOneWidget);
    expect(refresh.requests, hasLength(1));
    final sent = registered().length;
    await pass(tester, total);
    expect(registered(), hasLength(sent));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('앱이 화면으로 돌아오면 다시 등록한다', (tester) async {
    register = error;
    final push = FakePushSource();
    addTearDown(push.close);
    late AuthNotifier n;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => n = auth()),
          pushSourceProvider.overrideWithValue(push),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
        ],
        child: const SmashApp(),
      ),
    );
    await tester.pumpAndSettle();
    await login(tester, n);
    for (final d in PushRegistrar.retryDelays) {
      await pass(tester, d);
    }
    final sent = registered().length;
    expect(sent, PushRegistrar.retryDelays.length + 1);
    await pass(tester, const Duration(minutes: 10));
    register = (_) async => success();
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    await pass(tester, const Duration(milliseconds: 1));
    expect(registered(), hasLength(sent + 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('연결이 끊겨 실패했으면, 다른 요청이 응답을 받을 때 다시 등록한다', (tester) async {
    register = (_) async => throw DioException(
      requestOptions: RequestOptions(),
      type: DioExceptionType.connectionError,
    );
    final n = auth();
    addTearDown(n.dispose);
    await login(tester, n);
    for (final d in PushRegistrar.retryDelays) {
      await pass(tester, d);
    }
    final sent = registered().length;
    await pass(tester, const Duration(minutes: 10));
    expect(registered(), hasLength(sent));
    register = (_) async => success();
    unawaited(ApiClient.instance.get('/polls'));
    await pass(tester, const Duration(milliseconds: 1));
    await tester.pump();
    expect(registered(), hasLength(sent + 1));
  });

  testWidgets('로그인이 풀리는 모든 길에서 남은 재시도가 취소된다', (tester) async {
    register = error;
    for (final (name, leave) in <(String, Future<void> Function(AuthNotifier))>[
      ('로그아웃', (n) => n.logout()),
      ('만료', (n) async => n.expireSession()),
      ('탈퇴', (n) => n.withdraw('x')),
      ('탈퇴 정리', (n) => n.clearSessionAfterWithdrawal()),
      ('화면이 사라짐', (n) async => n.dispose()),
    ]) {
      final n = auth();
      await login(tester, n);
      final sent = registered().length;
      await finish(tester, leave(n));
      changes.add('changed-token');
      await pass(tester, total);
      expect(registered(), hasLength(sent), reason: name);
      if (name != '화면이 사라짐') n.dispose();
    }
    expect(ApiClient.onConnection, isNull);
  });

  testWidgets('로그아웃하고 다른 계정으로 로그인하면 그 계정으로만 등록한다', (tester) async {
    register = error;
    final n = auth();
    addTearDown(n.dispose);
    await login(tester, n);
    await finish(tester, n.logout());
    await login(tester, n, '2');
    await pass(tester, total);
    expect(registered().first, 'A1');
    expect(registered().skip(1).toSet(), {'A2'});
  });

  test('갱신하는 사이에 로그인이 풀리면 다시 보내지 않고, 앞 계정의 토큰도 저장하지 않는다', () async {
    final gate = Completer<ResponseBody>();
    final asked = Completer<void>();
    ApiClient.refreshAdapterForTest = FakeHttpAdapter((_) {
      asked.complete();
      return gate.future;
    });
    register = (access) async =>
        access == 'Bearer A1' ? unauthorized() : success();
    final n = auth();
    addTearDown(n.dispose);
    final first = n.login('1', 'fake-input');
    await asked.future;
    n.expireSession();
    await TokenStorage.deleteAll();
    await n.login('2', 'fake-input');
    gate.complete(refreshOk('A1-new', 'R1-new'));
    await first;
    await pumpEventQueue();
    expect(registered(), ['A1', 'A2']);
    expect(await TokenStorage.getAccessToken(), 'A2');
    expect(await TokenStorage.getRefreshToken(), 'R2');
    expect(n.state.isLoggedIn, isTrue);
  });

  test('앞 계정의 갱신이 늦게 거절돼도 새 계정의 로그인을 풀지 않는다', () async {
    final gate = Completer<ResponseBody>();
    final asked = Completer<void>();
    ApiClient.refreshAdapterForTest = FakeHttpAdapter((_) {
      asked.complete();
      return gate.future;
    });
    register = (access) async =>
        access == 'Bearer A1' ? unauthorized() : success();
    final n = auth();
    addTearDown(n.dispose);
    final first = n.login('1', 'fake-input');
    await asked.future;
    n.expireSession();
    await n.login('2', 'fake-input');
    gate.complete(jsonResponse(401));
    await first;
    await pumpEventQueue();
    expect(await TokenStorage.getAccessToken(), 'A2');
    expect(n.state.isLoggedIn, isTrue);
  });

  test('보내는 중에 계정이 바뀌면, 앞 요청이 늦게 401을 받아도 새 계정으로 다시 보내지 않는다', () async {
    final gate = Completer<ResponseBody>();
    register = (access) =>
        access == 'Bearer A1' ? gate.future : Future.value(success());
    final n = auth();
    addTearDown(n.dispose);
    final first = n.login('1', 'fake-input');
    while (registered().isEmpty) {
      await pumpEventQueue();
    }
    n.expireSession();
    await n.login('2', 'fake-input');
    gate.complete(unauthorized());
    await first;
    await pumpEventQueue();
    expect(registered(), ['A1', 'A2']);
    expect(refresh.requests, isEmpty);
  });
}
