import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/dues_member/dues_history_page.dart';
import 'package:app/features/dues_member/dues_member_card.dart';
import 'package:app/features/dues_member/dues_member_models.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/settlement/settlement_toss.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 부원 쪽 회비의 서버 호출(실제 ApiClient, 네트워크만 가짜)과, 실제 routerProvider로 홈의 카드와 내 정보의 회비 내역을 쓰는 흐름.
/// 경로와 응답 모양은 서버 코드(MyDuesController, MyDuesResponses, MyDuesService)에 맞춘다:
/// - GET /api/v1/me/dues/current, GET /api/v1/me/dues/history, POST /api/v1/me/dues/rounds/{id}/opened, POST .../confirm (본문 없음)
/// - 응답은 ApiResponse {success, data}; opened와 confirm의 data는 {roundId, level}; 대상이 아니면 404 RESOURCE_NOT_FOUND
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  late FakeHttpAdapter adapter;
  late List<Map<String, dynamic>> current;
  var failConfirmWith404 = false;

  // 가짜 계좌 (명백한 가짜 값)
  Map<String, dynamic> round(int id, {String level = 'NONE'}) => {
    'roundId': id,
    'name': '12월 회비',
    'startDate': '2026-12-01',
    'endDate': '2026-12-31',
    'dueDate': '2026-12-24',
    'today': '2026-12-22',
    'overdue': false,
    'sessionCount': 4,
    'baseFee': 5000,
    'perSessionFee': 2000,
    'amount': 13000,
    'level': level,
    'reverted': false,
    'myGroup': {'groupId': 3, 'dayOfWeek': 'MONDAY', 'timeSlot': 'SLOT_1'},
    'account': {
      'bankName': '기업은행',
      'accountNumber': '000-000-000000',
      'accountHolder': '가나다',
    },
  };

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    current = [round(7)];
    failConfirmWith404 = false;
    adapter = FakeHttpAdapter((o) async {
      final path = o.path;
      if (path.endsWith('/me/dues/current')) {
        return jsonResponse(200, {'success': true, 'data': current});
      }
      if (path.endsWith('/me/dues/history')) {
        return jsonResponse(200, {
          'success': true,
          'data': [
            {
              'roundId': 7,
              'name': '12월 회비',
              'startDate': '2026-12-01',
              'endDate': '2026-12-31',
              'dueDate': '2026-12-24',
              'amount': 13000,
              'sessionCount': 4,
              'level': 'OPENED',
            },
          ],
        });
      }
      final w = RegExp(
        r'/me/dues/rounds/(\d+)/(opened|confirm)$',
      ).firstMatch(path);
      if (w != null && o.method == 'POST') {
        if (w.group(2) == 'confirm') {
          if (failConfirmWith404) {
            return jsonResponse(404, {
              'success': false,
              'error': {
                'code': 'RESOURCE_NOT_FOUND',
                'message': '회비 대상이 아닙니다.',
              },
            });
          }
          current.removeWhere((r) => r['roundId'] == int.parse(w.group(1)!));
        }
        return jsonResponse(200, {
          'success': true,
          'data': {
            'roundId': int.parse(w.group(1)!),
            'level': w.group(2) == 'confirm' ? 'CONFIRMED' : 'OPENED',
          },
        });
      }
      if (path.endsWith('/me/activities/today')) {
        return jsonResponse(200, {'success': true, 'data': []});
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = adapter;
  });

  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  int count(String method, String suffix) => adapter.requests
      .where((r) => r.method == method && r.path.endsWith(suffix))
      .length;

  group('ApiMyDuesRemote (실제 ApiClient)', () {
    test('GET /me/dues/current: 경로와 필드, 계좌', () async {
      final list = await const ApiMyDuesRemote().fetchCurrent();
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, endsWith('/me/dues/current'));
      expect(list.single.roundId, 7);
      expect(list.single.level, MyDuesLevel.none);
      expect(list.single.account!.accountHolder, '가나다');
    });

    test('빈 목록과 account null', () async {
      current = [];
      expect(await const ApiMyDuesRemote().fetchCurrent(), isEmpty);
      current = [round(1)..['account'] = null];
      expect(
        (await const ApiMyDuesRemote().fetchCurrent()).single.account,
        isNull,
      );
    });

    test('모양이 어긋난 항목은 건너뛰고, 목록이 아니면 FormatException', () async {
      current = [
        round(1),
        {'x': 1},
      ];
      expect(await const ApiMyDuesRemote().fetchCurrent(), hasLength(1));
      adapter = FakeHttpAdapter(
        (o) async => jsonResponse(200, {'success': true, 'data': 'x'}),
      );
      ApiClient.instance.httpClientAdapter = adapter;
      await expectLater(
        const ApiMyDuesRemote().fetchCurrent(),
        throwsA(isA<FormatException>()),
      );
    });

    test('POST opened와 confirm: 경로, 본문 없음, level', () async {
      expect(await const ApiMyDuesRemote().opened(7), MyDuesLevel.opened);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.path, endsWith('/me/dues/rounds/7/opened'));
      expect(adapter.requests.last.data, isNull);
      expect(await const ApiMyDuesRemote().confirm(7), MyDuesLevel.confirmed);
      expect(adapter.requests.last.path, endsWith('/me/dues/rounds/7/confirm'));
      expect(adapter.requests.last.data, isNull);
    });

    test('confirm이 404이면 DioException(404)이다', () async {
      failConfirmWith404 = true;
      await expectLater(
        const ApiMyDuesRemote().confirm(7),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            404,
          ),
        ),
      );
    });

    test('GET /me/dues/history', () async {
      final list = await const ApiMyDuesRemote().fetchHistory();
      expect(adapter.requests.single.path, endsWith('/me/dues/history'));
      expect(list.single.level, MyDuesLevel.opened);
    });
  });

  group('실제 routerProvider: 홈 카드와 내 정보 회비 내역', () {
    late List<Uri> launched;
    var tossOpens = true;

    Future<void> startApp(WidgetTester tester) async {
      launched = [];
      tossOpens = true;
      tester.view.physicalSize = const Size(402, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeAuthNotifier(
        initial: AuthState(user: FakeAuthNotifier.fakeUser),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((r) => fake),
            semesterCurrentRemoteProvider.overrideWithValue(
              FakeSemesterCurrentRemote.inSemester(),
            ),
            tossLauncherProvider.overrideWithValue((uri) async {
              launched.add(uri);
              return tossOpens;
            }),
          ],
          child: Consumer(
            builder: (context, r, _) => MaterialApp.router(
              locale: const Locale('ko', 'KR'),
              routerConfig: r.watch(routerProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('카드가 보이고, 송금했어요는 확인 시트를 거쳐 POST confirm 뒤 카드가 사라진다', (
      tester,
    ) async {
      await startApp(tester);
      expect(find.byType(MyDuesCard), findsOneWidget);
      expect(find.text('13,000원'), findsOneWidget);
      expect(count('POST', '/confirm'), 0);

      await tester.ensureVisible(find.widgetWithText(SmashButton, '송금했어요'));
      await tester.tap(find.widgetWithText(SmashButton, '송금했어요'));
      await tester.pumpAndSettle();
      expect(find.text('송금을 마쳤나요?'), findsOneWidget);
      expect(count('POST', '/confirm'), 0, reason: '시트를 거치기 전에는 서버에 알리지 않는다');

      await tester.tap(find.widgetWithText(SmashButton, '송금했어요').last);
      await tester.pumpAndSettle();
      expect(count('POST', '/me/dues/rounds/7/confirm'), 1);
      expect(find.byType(MyDuesCard), findsNothing);
      expect(find.text('송금 확인이 끝났어요.'), findsOneWidget);
    });

    testWidgets('토스로 송금하기: 링크를 열고 opened를 부른다 (링크에 가짜 계좌와 금액, origin=qr)', (
      tester,
    ) async {
      await startApp(tester);
      await tester.ensureVisible(find.widgetWithText(SmashButton, '토스로 송금하기'));
      await tester.tap(find.widgetWithText(SmashButton, '토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(launched.single.scheme, 'supertoss');
      expect(launched.single.queryParameters, {
        'bank': '기업',
        'accountNo': '000000000000',
        'amount': '13000',
        'origin': 'qr',
      });
      expect(count('POST', '/me/dues/rounds/7/opened'), 1);
    });

    testWidgets('토스를 열 수 없으면 opened를 부르지 않고 안내한다', (tester) async {
      await startApp(tester);
      tossOpens = false;
      await tester.ensureVisible(find.widgetWithText(SmashButton, '토스로 송금하기'));
      await tester.tap(find.widgetWithText(SmashButton, '토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(count('POST', '/opened'), 0);
      expect(find.text('토스를 열 수 없어요. 계좌번호를 복사해서 송금해 주세요.'), findsOneWidget);
    });

    testWidgets('계좌번호 복사: 클립보드에 복사하고 opened를 부른다', (tester) async {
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
      await tester.ensureVisible(find.widgetWithText(SmashButton, '계좌번호 복사'));
      await tester.tap(find.widgetWithText(SmashButton, '계좌번호 복사'));
      await tester.pumpAndSettle();
      expect(copied, '000-000-000000');
      expect(count('POST', '/me/dues/rounds/7/opened'), 1);
      expect(find.text('계좌번호를 복사했어요.'), findsOneWidget);
    });

    testWidgets('송금했어요가 404이면 목록을 다시 받고 안내한다 (완료 안내는 없다)', (tester) async {
      await startApp(tester);
      failConfirmWith404 = true;
      current = [];
      await tester.ensureVisible(find.widgetWithText(SmashButton, '송금했어요'));
      await tester.tap(find.widgetWithText(SmashButton, '송금했어요'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '송금했어요').last);
      await tester.pumpAndSettle();
      expect(find.byType(MyDuesCard), findsNothing);
      expect(find.text('회비 대상이 아니에요. 최신 내용으로 바꿨어요.'), findsOneWidget);
      expect(find.text('송금 확인이 끝났어요.'), findsNothing);
    });

    testWidgets('내 정보 → 회비 내역', (tester) async {
      await startApp(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^내 정보, ')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('회비 내역'));
      await tester.tap(find.text('회비 내역'));
      await tester.pumpAndSettle();
      expect(find.byType(DuesHistoryPage), findsOneWidget);
      expect(find.text('12월 회비'), findsOneWidget);
      expect(find.text('확인 전'), findsOneWidget);
      expect(count('GET', '/me/dues/history'), 1);
    });
  });
}
