import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/page/login_page.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/schedule_tab.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/push/push_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`에서 본 입력 중 보호: 일정 탭의 투표 목록에서 투표 만들기를 열어 쓰다가 나가는 흐름,
/// 등록하면 확인 없이 목록으로 돌아옴, 로그인이 풀리는 경우(세션 만료)의 입력.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeAuthNotifier auth;
  var created = 0;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    created = 0;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});

  Future<void> start(WidgetTester tester) async {
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
      if (o.method == 'POST' && o.path.endsWith('/admin/polls')) {
        created++;
        return ok({
          'id': 5,
          'title': 'x',
          'description': null,
          'isAnonymous': false,
          'isClosed': false,
          'isExpired': false,
          'closedAt': null,
          'createdAt': '2026-12-01T10:00:00',
          'myVotedOptionId': null,
          'options': [],
        });
      }
      if (o.method == 'GET' && o.path.endsWith('/polls')) return ok([]);
      return jsonResponse(404, {
        'success': false,
        'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
      });
    });
    auth = FakeAuthNotifier(initial: AuthState(user: galleryAdminWithGroup));
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
          pushSourceProvider.overrideWithValue(FakePushSource()),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) => MaterialApp.router(
            routerConfig: r.watch(routerProvider),
            locale: const Locale('ko', 'KR'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openCreate(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^일정, ')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSegmentedControl<ScheduleView>),
        matching: find.text('투표'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);

  testWidgets('쓰던 중 뒤로 가기 → 확인 → 계속 작성하기 → 나가기: 나가면 투표 목록으로 돌아온다', (
    tester,
  ) async {
    await start(tester);
    await openCreate(tester);
    expect(find.byType(PollCreatePage), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'MT 날짜');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SmashDialog), findsOneWidget);
    await tester.tap(button('계속 작성하기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollCreatePage), findsOneWidget);
    expect(find.text('MT 날짜'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(button('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(PollCreatePage), findsNothing);
    expect(find.byType(PollListView), findsOneWidget);
    expect(created, 0, reason: '서버에 아무것도 보내지 않았다');
  });

  testWidgets('입력 없이 나가면 확인 없이 목록으로 돌아온다', (tester) async {
    await start(tester);
    await openCreate(tester);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SmashDialog), findsNothing);
    expect(find.byType(PollListView), findsOneWidget);
  });

  testWidgets('등록에 성공하면 확인 없이 목록으로 돌아온다 (POST /admin/polls 한 번)', (
    tester,
  ) async {
    await start(tester);
    await openCreate(tester);
    await tester.enterText(find.byType(TextField).at(0), 'MT 날짜');
    await tester.enterText(find.byType(TextField).at(2), '토요일');
    await tester.enterText(find.byType(TextField).at(3), '일요일');
    await tester.pump();
    await tester.scrollUntilVisible(
      button('등록'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button('등록'));
    await tester.pumpAndSettle();
    expect(created, 1);
    expect(find.byType(SmashDialog), findsNothing);
    expect(find.byType(PollCreatePage), findsNothing);
    expect(find.byType(PollListView), findsOneWidget);
  });

  testWidgets('세션이 만료되어(로그아웃) 로그인 화면으로 가면 쓰던 내용은 사라진다 (현재 한계: 보고서 참고)', (
    tester,
  ) async {
    await start(tester);
    await openCreate(tester);
    await tester.enterText(find.byType(TextField).first, 'MT 날짜');
    await tester.pump();
    await auth.logout();
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(PollCreatePage), findsNothing);
    auth.setUser(galleryAdminWithGroup);
    await tester.pumpAndSettle();
    expect(find.byType(HomeTabView), findsOneWidget);
    expect(find.byType(PollCreatePage), findsNothing);
  });
}
