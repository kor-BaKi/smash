import 'package:app/core/api/api_client.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 내 정보 조용히 다시 받기 (`GET /me`): 사용자 정보만 바꾸고, 로그인 여부와 로딩, 오류 문구는 건드리지 않는다.
/// 바뀐 것이 없으면 상태를 다시 만들지 않고, 실패하면 보이던 정보를 그대로 둔다. 앱 복귀에서는 최소 간격을 지킨다.
void main() {
  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late Map<String, Object?> meBody;
  var meStatus = 200;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    meStatus = 200;
    meBody = {
      'success': true,
      'data': {
        'id': 1,
        'name': '테스트',
        'role': 'MEMBER',
        'groupId': null,
        'studentNo': '3',
      },
    };
    http = FakeHttpAdapter((o) async => jsonResponse(meStatus, meBody));
    ApiClient.instance.httpClientAdapter = http;
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    ApiClient.onSessionExpired = null;
  });

  UserInfo user({int id = 1, int? groupId}) => UserInfo(
    id: id,
    name: '테스트',
    role: 'MEMBER',
    studentNo: '3',
    groupId: groupId,
  );

  void serverGroup(int? groupId, {int id = 1}) {
    meBody = {
      'success': true,
      'data': {
        'id': id,
        'name': '테스트',
        'role': 'MEMBER',
        'groupId': groupId,
        'studentNo': '3',
      },
    };
  }

  AuthNotifier make({AuthState? initial, Duration Function()? uptime}) {
    final n = AuthNotifier(
      initial: initial ?? AuthState(user: user()),
      uptime: uptime,
    );
    addTearDown(n.dispose);
    return n;
  }

  group('refreshUser', () {
    test('조가 생기면 사용자 정보만 바꾼다 (로그인 여부, 로딩, 오류 문구는 그대로)', () async {
      final auth = make(
        initial: AuthState(user: user(), errorMessage: '옛 문구'),
      );
      serverGroup(4);
      await auth.refreshUser();
      expect(auth.state.user!.groupId, 4);
      expect(auth.state.isLoggedIn, isTrue);
      expect(auth.state.isLoading, isFalse);
      expect(auth.state.errorMessage, '옛 문구');
      expect(http.count('/me'), 1);
    });

    test('받는 동안 로딩 상태로 바뀌지 않는다 (화면이 깜빡이지 않는다)', () async {
      final auth = make();
      final seen = <bool>[];
      auth.addListener((s) => seen.add(s.isLoading), fireImmediately: false);
      serverGroup(2);
      await auth.refreshUser();
      expect(seen, [false], reason: '상태 변화는 사용자 정보가 바뀐 한 번뿐이다');
    });

    test('바뀐 것이 없으면 상태를 다시 만들지 않는다 (화면을 다시 그리지 않는다)', () async {
      final auth = make();
      var notified = 0;
      auth.addListener((_) => notified++, fireImmediately: false);
      final before = auth.state;
      await auth.refreshUser();
      expect(notified, 0);
      expect(identical(auth.state, before), isTrue);
    });

    test('실패하면 조용히 무시하고 보이던 정보를 그대로 둔다 (로그아웃되지 않는다)', () async {
      final auth = make(initial: AuthState(user: user(groupId: 2)));
      meStatus = 500;
      await auth.refreshUser();
      expect(auth.state.user!.groupId, 2);
      expect(auth.state.isLoggedIn, isTrue);
      expect(auth.state.errorMessage, isNull);
    });

    test('네트워크 오류도 같다', () async {
      final auth = make(initial: AuthState(user: user(groupId: 2)));
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      await auth.refreshUser();
      expect(auth.state.user!.groupId, 2);
    });

    test('응답 모양이 이상해도 무시한다', () async {
      final auth = make();
      meBody = {'success': true, 'data': 'x'};
      await auth.refreshUser();
      expect(auth.state.user!.groupId, isNull);
    });

    test('로그인하지 않았으면 서버를 부르지 않는다', () async {
      final auth = make(initial: const AuthState());
      await auth.refreshUser();
      expect(http.requests, isEmpty);
      expect(auth.state.isLoggedIn, isFalse);
    });

    test('받는 사이 다른 계정이 되었으면 받은 값을 쓰지 않는다', () async {
      final auth = make();
      serverGroup(9, id: 77);
      await auth.refreshUser();
      expect(auth.state.user!.id, 1);
      expect(auth.state.user!.groupId, isNull);
    });

    test('받는 사이 로그아웃했으면 다시 로그인 상태가 되지 않는다', () async {
      final auth = make();
      serverGroup(3);
      final future = auth.refreshUser();
      auth.state = const AuthState();
      await future;
      expect(auth.state.isLoggedIn, isFalse);
    });

    test('UserInfo는 값이 같으면 같다', () {
      expect(user(groupId: 1), user(groupId: 1));
      expect(user(groupId: 1) == user(groupId: 2), isFalse);
      expect(user(groupId: 1).hashCode, user(groupId: 1).hashCode);
    });
  });

  group('refreshUserIfStale (앱 복귀)', () {
    test('처음에는 받고, 30초가 지나기 전에 또 부르면 받지 않는다', () async {
      var now = Duration.zero;
      final auth = make(uptime: () => now);
      expect(await auth.refreshUserIfStale(), isTrue);
      expect(http.count('/me'), 1);

      now = const Duration(seconds: 29);
      expect(await auth.refreshUserIfStale(), isFalse);
      expect(http.count('/me'), 1);
    });

    test('30초가 지나면 다시 받는다', () async {
      var now = Duration.zero;
      final auth = make(uptime: () => now);
      await auth.refreshUserIfStale();
      now = userRefreshMinInterval;
      expect(await auth.refreshUserIfStale(), isTrue);
      expect(http.count('/me'), 2);
    });

    test('최소 간격은 30초이다', () {
      expect(userRefreshMinInterval, const Duration(seconds: 30));
    });

    test('당겨서 새로고침(refreshUser)은 간격과 상관없이 받고, 그 시각부터 간격을 센다', () async {
      var now = Duration.zero;
      final auth = make(uptime: () => now);
      await auth.refreshUserIfStale();
      now = const Duration(seconds: 10);
      await auth.refreshUser();
      expect(http.count('/me'), 2);
      now = const Duration(seconds: 35);
      expect(
        await auth.refreshUserIfStale(),
        isFalse,
        reason: '마지막 받은 10초 뒤에서 25초',
      );
      now = const Duration(seconds: 41);
      expect(await auth.refreshUserIfStale(), isTrue);
    });

    test('받지 못해도 간격은 지킨다 (실패가 연달아 서버를 두드리지 않는다)', () async {
      var now = Duration.zero;
      final auth = make(uptime: () => now);
      meStatus = 500;
      await auth.refreshUserIfStale();
      now = const Duration(seconds: 5);
      expect(await auth.refreshUserIfStale(), isFalse);
      expect(http.count('/me'), 1);
    });
  });
}
