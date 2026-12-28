import 'package:app/core/api/api_client.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 홈의 호차 다시 받기: 당겨서 새로고침, 앱 복귀(30초 간격), 깜빡임 없음, 실패와 늦은 응답
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late int car;
  late DateTime now;
  bool fail = false;
  Duration delay = Duration.zero;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    car = 1;
    now = DateTime(2026, 12, 10, 12);
    fail = false;
    delay = Duration.zero;
    http = FakeHttpAdapter((o) async {
      if (!o.path.contains('transport')) return jsonResponse(500);
      final number = car;
      final failed = fail;
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (failed) return jsonResponse(500);
      return jsonResponse(200, {
        'success': true,
        'data': [
          {
            'groupId': 1,
            'groupNumber': number,
            'members': [
              {'userId': 1, 'name': '테스트'},
            ],
          },
        ],
      });
    });
    ApiClient.instance.httpClientAdapter = http;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  int calls() =>
      http.requests.where((r) => r.path.contains('transport')).length;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryMemberWithGroup),
            ),
          ),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [
                galleryActivity(
                  group: '수 1-3시',
                  response: 'REGULAR',
                  travel: 'TOGETHER',
                ),
              ],
            ),
          ),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => TransportNotifier(now: () => now),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HomeTabView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1호차'), findsOneWidget);
    expect(calls(), 1);
  }

  void resume(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets('당겨서 새로고침하면 호차도 다시 받는다', (tester) async {
    await start(tester);
    car = 2;
    await tester.fling(find.text('오늘 활동'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(calls(), 2);
    expect(find.text('2호차'), findsOneWidget);
  });

  testWidgets('앱으로 돌아오면 다시 받되 30초 안에는 받지 않는다', (tester) async {
    await start(tester);
    car = 2;
    now = now.add(const Duration(seconds: 29));
    resume(tester);
    await tester.pumpAndSettle();
    expect(calls(), 1);
    now = now.add(const Duration(seconds: 2));
    resume(tester);
    await tester.pumpAndSettle();
    expect(calls(), 2);
    expect(find.text('2호차'), findsOneWidget);
  });

  testWidgets('다시 받는 동안 보이던 호차가 그대로 있고, 실패해도 그대로이다', (tester) async {
    await start(tester);
    car = 2;
    delay = const Duration(seconds: 1);
    now = now.add(const Duration(minutes: 1));
    resume(tester);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('1호차'), findsOneWidget);
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('2호차'), findsOneWidget);
    fail = true;
    now = now.add(const Duration(minutes: 1));
    resume(tester);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(calls(), 3);
    expect(find.text('2호차'), findsOneWidget);
    expect(find.text('호차를 불러오지 못했어요'), findsNothing);
  });

  test('조용한 다시 받기는 "불러오는 중"을 켜지 않고, 늦게 온 옛 응답은 버린다', () async {
    final n = TransportNotifier(now: () => now);
    addTearDown(n.dispose);
    await n.loadGroups(1);
    final loading = <bool>[];
    n.addListener((s) => loading.add(s.isLoading), fireImmediately: false);
    delay = const Duration(milliseconds: 60);
    car = 2;
    final old = n.loadGroups(1, silent: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    delay = Duration.zero;
    car = 3;
    await n.loadGroups(1, silent: true);
    await old;
    expect(n.state.groups.single.groupNumber, 3);
    expect(loading, everyElement(isFalse));
    fail = true;
    await n.loadGroups(1, silent: true);
    expect(n.state.errorMessage, isNull, reason: '보이던 것을 그대로 둔다');
    expect(n.state.groups.single.groupNumber, 3);
  });
}
