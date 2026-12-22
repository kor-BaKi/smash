import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/invite_code_admin/invite_code_page.dart';
import 'package:app/features/invite_code_admin/invite_code_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 가입코드의 서버 호출(실제 ApiClient, 네트워크만 가짜)과, 실제 routerProvider로 운영 탭에서 열어 쓰는 흐름
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late List<Map<String, dynamic>> rows;
  Object? lastPatchBody;
  var made = 0;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    rows = [
      {'id': 7, 'code': 'K7P2M9QX', 'isActive': true},
    ];
    lastPatchBody = null;
    made = 0;
    adapter = FakeHttpAdapter((o) async {
      final path = o.path;
      if (path.endsWith('/admin/invite-codes')) {
        if (o.method == 'GET') {
          return jsonResponse(200, {'success': true, 'data': rows});
        }
        if (o.method == 'POST') {
          final code = ['R4T8W3ZB', 'H6N5C2DL'][made++ % 2];
          rows = [
            {
              'id': rows.isEmpty ? 7 : rows.first['id'],
              'code': code,
              'isActive': true,
            },
          ];
          return jsonResponse(200, {'success': true, 'data': rows.first});
        }
      }
      final one = RegExp(r'/admin/invite-codes/(\d+)$').firstMatch(path);
      if (one != null && o.method == 'PATCH') {
        lastPatchBody = o.data;
        rows = [
          {...rows.first, 'isActive': (o.data as Map)['isActive']},
        ];
        return jsonResponse(200, {'success': true, 'data': null});
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = adapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  group('ApiInviteCodeRemote (실제 ApiClient)', () {
    test(
      'GET: {success, data:[{id, code, isActive}]}를 읽고, 모양이 어긋난 항목은 건너뛴다',
      () async {
        rows.add({'id': 'x'});
        final list = await const ApiInviteCodeRemote().fetch();
        expect(list.length, 1);
        expect(list.single.id, 7);
        expect(list.single.code, 'K7P2M9QX');
        expect(list.single.isActive, isTrue);
        expect(adapter.requests.single.path, endsWith('/admin/invite-codes'));
      },
    );

    test('POST: 본문 없이 보내고 응답의 data를 코드로 읽는다', () async {
      final code = await const ApiInviteCodeRemote().create();
      expect(code.code, 'R4T8W3ZB');
      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.path, endsWith('/admin/invite-codes'));
    });

    test('PATCH: 경로 /admin/invite-codes/{id}, 본문 {isActive}', () async {
      await const ApiInviteCodeRemote().setActive(7, false);
      expect(adapter.requests.single.method, 'PATCH');
      expect(adapter.requests.single.path, endsWith('/admin/invite-codes/7'));
      expect(lastPatchBody, {'isActive': false});
    });
  });

  group('실제 routerProvider: 홈 → 운영 탭 → 가입코드 관리', () {
    Future<void> startApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeAuthNotifier(
        initial: AuthState(user: FakeAuthNotifier.fakeAdmin),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((r) => fake)],
          child: Consumer(
            builder: (context, r, _) => MaterialApp.router(
              locale: const Locale('ko', 'KR'),
              routerConfig: r.watch(routerProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('가입코드 관리'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('가입코드 관리'));
      await tester.pump();
      await tester.tap(find.text('가입코드 관리'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('열면 코드가 보이고, 복사와 끄기와 다시 만들기가 서버에 이어진다. 뒤로 가면 운영 탭이다', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await startApp(tester);
      expect(find.byType(InviteCodeAdminPage), findsOneWidget);
      expect(find.text('K7P2'), findsOneWidget);

      await tester.tap(find.widgetWithText(SmashButton, '복사'));
      await tester.pumpAndSettle();
      expect(copied, 'K7P2M9QX');

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(lastPatchBody, {'isActive': false});
      expect(find.text('꺼져 있어요'), findsOneWidget);

      await tester.tap(find.widgetWithText(SmashButton, '코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '다시 만들기'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'POST').length, 1);
      expect(find.text('R4T8'), findsOneWidget);
      expect(find.text('사용 중'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(InviteCodeAdminPage), findsNothing);
      expect(find.byType(AdminMenuPage), findsOneWidget);
    });

    testWidgets('서버가 실패하면 불러오기 실패와 다시 시도가 보인다', (tester) async {
      adapter = FakeHttpAdapter((o) async => jsonResponse(500));
      ApiClient.instance.httpClientAdapter = adapter;
      await startApp(tester);
      expect(find.text('가입코드를 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });
  });
}
