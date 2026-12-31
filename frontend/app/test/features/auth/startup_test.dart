import 'dart:async';
import 'dart:io';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/storage/token_storage.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/auth/page/login_page.dart';
import 'package:app/features/auth/page/startup_page.dart';
import 'package:app/features/auth/startup_check.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/push/push_permission.dart';
import 'package:app/features/push/push_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 앱을 켤 때의 로그인 확인: 진짜 로그인 상태, 진짜 라우터와 앱 껍데기, 가짜 서버. `main()`과 같은 순서로 켠다
void main() {
  late FakeHttpAdapter http;
  late FakeHttpAdapter refresh;
  late ProviderContainer container;
  late int asked;

  /// `GET /me`의 답
  late Future<ResponseBody> Function(RequestOptions o) me;

  ResponseBody success([Object? data]) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody failure(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });
  final user = {'id': 1, 'name': '테스트', 'role': 'MEMBER', 'studentNo': '1'};
  const poll = {
    'id': 1,
    'title': '가짜 투표',
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': false,
    'createdAt': '2026-12-01T10:00:00',
    'options': <Object?>[],
  };
  Future<ResponseBody> offline(RequestOptions o) async => throw DioException(
    requestOptions: o,
    type: DioExceptionType.connectionError,
    error: const SocketException('x'),
  );
  Future<ResponseBody> Function(RequestOptions) broken(DioExceptionType type) =>
      (o) async => throw DioException(requestOptions: o, type: type);

  int count(String path) => http.count(path);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'A',
      'refresh_token': 'R',
    });
    asked = 0;
    me = (_) async => success(user);
    http = FakeHttpAdapter((o) async {
      if (o.path.endsWith('/me')) return me(o);
      if (o.path.endsWith('/polls/1')) return success(poll);
      if (o.path.endsWith('/polls')) return success(<Object?>[]);
      return success();
    });
    refresh = FakeHttpAdapter((_) async => jsonResponse(401));
    final before = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = http;
    ApiClient.refreshAdapterForTest = refresh;
    addTearDown(() {
      ApiClient.instance.httpClientAdapter = before;
      ApiClient.refreshAdapterForTest = null;
    });
  });

  AuthNotifier auth() => AuthNotifier(
    pushToken: () async => 'fake-token',
    deletePushToken: () async {},
    pushTokenChanges: () => const Stream.empty(),
  );
  AuthState state() => container.read(authProvider);

  Future<void> pass(WidgetTester tester, Duration d) async {
    await tester.pump(d);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  Future<void> launch(WidgetTester tester, {Map<String, Object?>? push}) async {
    final source = FakePushSource(initial: push);
    addTearDown(source.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((r) => auth()),
        pushSourceProvider.overrideWithValue(source),
        profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
        activityProvider.overrideWith((r) => FakeActivityNotifier()),
      ],
    );
    unawaited(container.read(authProvider.notifier).checkToken());
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const SmashApp()),
    );
    askPushPermissionWhenReady(container, () async => asked++);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
  }

  final retry = find.widgetWithText(SmashButton, '다시 시도');
  bool on(Type page) => find.byType(page).evaluate().isNotEmpty;

  /// 첫 프레임부터 [d] 동안 보인 화면들
  Future<Set<String>> watch(WidgetTester tester, Duration d) async {
    final seen = <String>{};
    for (var t = 0; t <= d.inMilliseconds; t += 8) {
      if (on(LoginPage)) seen.add('로그인');
      if (on(HomePage)) seen.add('홈');
      if (on(CircularProgressIndicator) && on(StartupPage)) seen.add('표시');
      if (retry.evaluate().isNotEmpty) seen.add('실패');
      await tester.pump(const Duration(milliseconds: 8));
    }
    return seen;
  }

  group('정상 연결', () {
    testWidgets('로그인 화면도 불러오는 표시도 보이지 않고, 움직임 없이 홈이 나온다', (tester) async {
      me = (_) => Future.delayed(
        const Duration(milliseconds: 200),
        () => success(user),
      );
      await launch(tester);
      expect(on(StartupPage), isTrue, reason: '서버의 답을 기다리지 않고 첫 화면을 그린다');
      expect(asked, 0);
      while (!on(HomePage)) {
        expect(on(LoginPage), isFalse);
        expect(on(CircularProgressIndicator), isFalse);
        await tester.pump(const Duration(milliseconds: 8));
      }
      final route = ModalRoute.of(tester.element(find.byType(HomePage)))!;
      expect(route.animation!.value, 1);
      expect(tester.getTopLeft(find.byType(HomePage)), Offset.zero);
      await tester.pump(const Duration(milliseconds: 16));
      expect(on(StartupPage), isFalse);
      await close(tester);
    });

    testWidgets('저장된 로그인이 없으면 서버를 부르지 않고 바로 로그인 화면이다', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await launch(tester);
      expect(await watch(tester, const Duration(seconds: 1)), {'로그인'});
      expect(count('/me'), 0);
      expect(find.text(AuthMessages.sessionExpired), findsNothing);
      await close(tester);
    });

    testWidgets('답이 늦으면 0.5초 뒤에 불러오는 표시가 보인다', (tester) async {
      final gate = Completer<ResponseBody>();
      me = (_) => gate.future;
      await launch(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(on(CircularProgressIndicator), isFalse);
      await tester.pump(const Duration(milliseconds: 200));
      expect(on(CircularProgressIndicator), isTrue);
      gate.complete(success(user));
      await pass(tester, Duration.zero);
      expect(on(HomePage), isTrue);
      await close(tester);
    });

    testWidgets('로그인 화면에서 로그인할 때의 화면 전환은 전과 같이 움직인다', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await launch(tester);
      await pass(tester, const Duration(seconds: 1));
      final n = container.read(authProvider.notifier);
      // ignore: invalid_use_of_protected_member
      n.state = AuthState(user: UserInfo.fromJson(user));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final route = ModalRoute.of(tester.element(find.byType(HomePage)))!;
      expect(route.animation!.value, lessThan(1));
      await tester.pumpAndSettle();
      await close(tester);
    });
  });

  group('실패의 종류', () {
    for (final (name, answer, kind) in [
      ('연결 끊김', offline, StartupCheck.offline),
      (
        '시간 초과',
        broken(DioExceptionType.connectionTimeout),
        StartupCheck.server,
      ),
      ('답이 없음', broken(DioExceptionType.receiveTimeout), StartupCheck.server),
      ('500', (_) async => jsonResponse(500), StartupCheck.server),
      ('502', (_) async => jsonResponse(502), StartupCheck.server),
      ('429', (_) async => jsonResponse(429), StartupCheck.server),
      (
        '로그인 정보가 아닌 다른 페이지(공용 와이파이 등)',
        (_) async => jsonResponse(200, 'x'),
        StartupCheck.server,
      ),
    ]) {
      testWidgets('$name: 로그인 화면으로 가지 않고 로그인 정보가 남는다', (tester) async {
        me = answer;
        await launch(tester);
        final seen = await watch(tester, const Duration(seconds: 1));
        expect(seen, isNot(contains('로그인')));
        expect(state().startup, kind);
        expect(
          find.text(
            kind == StartupCheck.offline
                ? '연결을 확인해 주세요'
                : StartupMessages.serverTitle,
          ),
          findsOneWidget,
        );
        expect(await TokenStorage.getRefreshToken(), 'R');
        expect(asked, 0, reason: '연결을 기다리는 화면에서는 알림 권한을 묻지 않는다');
        await close(tester);
      });
    }

    testWidgets('401이고 갱신도 거절되면 안내와 함께 로그인 화면이다', (tester) async {
      me = (_) async => failure(401, 'UNAUTHORIZED');
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      expect(on(LoginPage), isTrue);
      expect(find.text(AuthMessages.sessionExpired), findsOneWidget);
      expect(await TokenStorage.getAccessToken(), isNull);
      await close(tester);
    });

    testWidgets('401인데 갱신 요청이 서버에 닿지 못하면(배포 중) 로그인 정보를 지우지 않는다', (
      tester,
    ) async {
      me = (o) async => o.headers['Authorization'] == 'Bearer A2'
          ? success(user)
          : failure(401, 'UNAUTHORIZED');
      for (final (answer, kind) in [
        ((RequestOptions _) async => jsonResponse(502), StartupCheck.server),
        ((RequestOptions _) async => jsonResponse(503), StartupCheck.server),
        (offline, StartupCheck.offline),
      ]) {
        ApiClient.refreshAdapterForTest = FakeHttpAdapter(answer);
        await launch(tester);
        await pass(tester, const Duration(milliseconds: 100));
        expect(state().startup, kind);
        expect(await TokenStorage.getRefreshToken(), 'R');
        if (kind != StartupCheck.offline) {
          await close(tester);
          continue;
        }
        ApiClient.refreshAdapterForTest = FakeHttpAdapter(
          (_) async => refreshOk('A2', 'R2'),
        );
        await tester.tap(retry);
        await pass(tester, const Duration(milliseconds: 100));
        expect(on(HomePage), isTrue);
        await close(tester);
      }
    });
  });

  group('다시 시도', () {
    testWidgets('하는 동안 단추가 잠기고, 여러 번 눌러도 요청은 하나다', (tester) async {
      me = offline;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      final gate = Completer<ResponseBody>();
      me = (_) => gate.future;
      final before = count('/me');
      await tester.tap(retry);
      await tester.tap(retry);
      await pass(tester, Duration.zero);
      final button = tester.widget<SmashButton>(retry);
      expect(button.onPressed, isNull);
      expect(button.isLoading, isTrue);
      expect(find.text('연결을 확인해 주세요'), findsOneWidget);
      unawaited(container.read(authProvider.notifier).checkToken());
      await pass(tester, const Duration(minutes: 1));
      expect(count('/me'), before + 1);
      gate.complete(success(user));
      await pass(tester, Duration.zero);
      expect(on(HomePage), isTrue);
      await close(tester);
    });

    testWidgets('서버가 16초 멈췄다 돌아오면 누르지 않아도 들어간다', (tester) async {
      var up = false;
      me = (_) async => up ? success(user) : jsonResponse(502);
      await launch(tester);
      var seconds = 0;
      while (!on(HomePage) && seconds < 60) {
        if (seconds == 16) up = true;
        expect(on(LoginPage), isFalse);
        await pass(tester, const Duration(seconds: 1));
        seconds++;
      }
      expect(seconds, inInclusiveRange(17, 28));
      expect(count('/me'), lessThanOrEqualTo(6));
      await close(tester);
    });

    testWidgets('오래 끊겨 있어도 요청이 몰리지 않는다. 연결이 끊긴 동안은 자주 확인한다', (tester) async {
      Future<int> perTenMinutes() async {
        await launch(tester);
        final before = count('/me');
        for (var i = 0; i < 600; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        final n = count('/me') - before;
        await close(tester);
        return n;
      }

      me = (_) async => jsonResponse(502);
      expect(await perTenMinutes(), inInclusiveRange(30, 45));
      me = offline;
      expect(await perTenMinutes(), inInclusiveRange(95, 125));
    });

    testWidgets('보이지 않는 동안은 쉬고, 화면으로 돌아오면 곧 다시 한다', (tester) async {
      me = offline;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      final before = count('/me');
      await pass(tester, const Duration(minutes: 5));
      expect(count('/me'), before);
      me = (_) async => success(user);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await pass(tester, StartupPage.minInterval);
      expect(on(HomePage), isTrue);
      expect(count('/me'), before + 1);
      await close(tester);
    });

    testWidgets('확인하는 중에 앱이 가려지고 실패하면, 돌아올 때까지 다시 하지 않는다', (tester) async {
      final gate = Completer<ResponseBody>();
      me = (_) => gate.future;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      me = (_) async => jsonResponse(502);
      gate.complete(jsonResponse(502));
      await pass(tester, const Duration(minutes: 5));
      expect(count('/me'), 1);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await pass(tester, StartupPage.minInterval);
      expect(count('/me'), 2);
      await close(tester);
    });
  });

  group('알림을 눌러 켠 경우', () {
    testWidgets('연결된 뒤 원래 가려던 투표로 가고, 뒤로 가면 홈이다', (tester) async {
      me = offline;
      await launch(tester, push: {'type': 'POLL', 'pollId': '1'});
      await pass(tester, const Duration(seconds: 1));
      expect(on(PollDetailPage), isFalse);
      me = (_) async => success(user);
      await tester.tap(retry);
      await pass(tester, const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(on(PollDetailPage), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(on(PollDetailPage), isFalse);
      expect(find.byType(HomePage).hitTestable(), findsOneWidget);
      await close(tester);
    });

    testWidgets('정상 연결이면 바로 투표로 간다', (tester) async {
      await launch(tester, push: {'type': 'POLL', 'pollId': '1'});
      final seen = await watch(tester, const Duration(milliseconds: 600));
      expect(seen, isNot(contains('로그인')));
      await tester.pumpAndSettle();
      expect(on(PollDetailPage), isTrue);
      await close(tester);
    });
  });

  group('이 화면에서 로그아웃', () {
    Future<void> logout(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(SmashButton, '로그아웃'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(SmashButton, '로그아웃').last);
      await pass(tester, const Duration(milliseconds: 500));
    }

    testWidgets('서버에 닿지 않아도 이 기기의 로그인 정보가 지워지고 로그인 화면이다', (tester) async {
      me = offline;
      http = FakeHttpAdapter(offline);
      ApiClient.instance.httpClientAdapter = http;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      await logout(tester);
      expect(on(LoginPage), isTrue);
      expect(await TokenStorage.getAccessToken(), isNull);
      expect(await TokenStorage.getRefreshToken(), isNull);
      final n = count('/me');
      await pass(tester, const Duration(minutes: 5));
      expect(count('/me'), n, reason: '더 확인하지 않는다');
      await close(tester);
    });

    testWidgets('할 수 있으면 서버의 로그인과 알림 토큰도 지운다 (지운 계정의 토큰으로)', (tester) async {
      me = (_) async => jsonResponse(500);
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      await logout(tester);
      for (final path in ['/fcm/token', '/auth/logout']) {
        final r = http.requests.lastWhere((r) => r.path.endsWith(path));
        expect(r.headers['Authorization'], 'Bearer A', reason: path);
      }
      expect(refresh.requests, isEmpty);
      await close(tester);
    });

    testWidgets('확인 창이 떠 있는 동안 연결되면 창이 사라지고 로그인된 채 홈이다', (tester) async {
      me = offline;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(SmashButton, '로그아웃'));
      await pass(tester, const Duration(milliseconds: 300));
      expect(find.textContaining('이 기기에서 로그아웃'), findsOneWidget);
      me = (_) async => success(user);
      await pass(tester, const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byType(HomePage).hitTestable(), findsOneWidget);
      expect(find.textContaining('이 기기에서 로그아웃'), findsNothing);
      expect(await TokenStorage.getAccessToken(), 'A');
      await close(tester);
    });

    testWidgets('다시 시도하는 중에 로그아웃하면 늦게 온 답으로 로그인되지 않는다', (tester) async {
      me = offline;
      await launch(tester);
      await pass(tester, const Duration(milliseconds: 100));
      final gate = Completer<ResponseBody>();
      me = (_) => gate.future;
      await tester.tap(retry);
      await pass(tester, Duration.zero);
      await logout(tester);
      gate.complete(success(user));
      await pass(tester, const Duration(seconds: 1));
      expect(on(LoginPage), isTrue);
      expect(state().isLoggedIn, isFalse);
      await close(tester);
    });
  });

  testWidgets('알림 권한은 홈이나 로그인 화면이 보인 뒤에 한 번만 묻는다', (tester) async {
    final gate = Completer<ResponseBody>();
    me = (_) => gate.future;
    await launch(tester);
    await pass(tester, const Duration(seconds: 3));
    expect(asked, 0);
    gate.complete(success(user));
    while (asked == 0) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(on(HomePage), isTrue);
    await container.read(authProvider.notifier).logoutFromStartup();
    await pass(tester, const Duration(seconds: 1));
    expect(asked, 1);
    await close(tester);
  });

  test('지운 로그인의 정리 요청은 그 사이 로그인한 사람의 토큰으로 바뀌지 않는다', () async {
    await ApiClient.instance.post(
      '/auth/logout',
      options: ApiClient.withToken('OLD'),
    );
    expect(http.requests.single.headers['Authorization'], 'Bearer OLD');
  });
}
