import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/push/push_source.dart';
import 'package:app/features/settlement/settlement_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';

/// 실제 `routerProvider`와 진짜 정산 notifier, 가짜 서버로 본 정산의 한 바퀴:
/// 알림으로 열기, 등록(GET → POST), 결제자 화면의 확인(PATCH → GET)과 삭제(DELETE), 409와 네트워크 실패 뒤 재시도, 뒤로 가기.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late FakePushSource source;

  /// 서버가 가진 정산 (null이면 아직 없음)
  Map<String, Object?>? stored;
  int? userId;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    stored = null;
  });
  tearDown(() async {
    ApiClient.instance.httpClientAdapter = original;
    await source.close();
  });

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Map<String, Object?> settlement({
    required int payer,
    List<Map<String, Object?>>? payments,
  }) => {
    'id': 7,
    'payerName': payer == 1 ? '테스트' : '김하늘',
    'payerUserId': payer,
    'totalAmount': 12000,
    'amountPerPerson': 3000,
    'accountBank': '국민은행',
    'accountNumber': '123456-01-234567',
    'payments':
        payments ??
        [
          {
            'userId': payer == 1 ? 5 : 1,
            'userName': payer == 1 ? '김하늘' : '테스트',
            'isPaid': false,
            'paidAt': null,
          },
        ],
  };

  Future<void> start(
    WidgetTester tester,
    Future<ResponseBody> Function(RequestOptions o) handler, {
    int me = 1,
  }) async {
    userId = me;
    http = FakeHttpAdapter(handler);
    ApiClient.instance.httpClientAdapter = http;
    source = FakePushSource();
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: UserInfo(
                  id: me,
                  name: '나',
                  role: 'MEMBER',
                  studentNo: '1',
                  groupId: 1,
                ),
              ),
            ),
          ),
          pushSourceProvider.overrideWithValue(source),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [galleryActivity(group: '수 1-3시')],
            ),
          ),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier([
              TransportGroupInfo(
                groupId: 3,
                groupNumber: 2,
                members: [
                  TransportMemberInfo(userId: 1, name: '테스트'),
                  TransportMemberInfo(userId: 5, name: '김하늘'),
                  TransportMemberInfo(userId: 6, name: '박바다'),
                  TransportMemberInfo(userId: 7, name: '이구름'),
                ],
              ),
            ]),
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
    source.tapOpened(FakePushSource.settlement(1, 3));
    await tester.pumpAndSettle();
  }

  List<String> calls() => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];
  const settlementPath = '/activities/1/transport-groups/3/settlement';

  Finder button(String label) => find.widgetWithText(SmashButton, label);

  Future<void> fillAndRegister(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).at(0), '12000');
    await tester.tap(find.widgetWithText(SmashChip, '국민은행'));
    await tester.enterText(find.byType(TextField).at(1), '123456-01-234567');
    await tester.pump();
    await tester.ensureVisible(button('등록하기'));
    await tester.tap(button('등록하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('등록하기'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('알림으로 열면 GET → (정산 없음) 등록 화면 → 등록 POST → 결제자 화면', (tester) async {
    await start(tester, (o) async {
      if (o.method == 'POST' && o.path.endsWith('/settlement')) {
        stored = settlement(
          payer: 1,
          payments: [
            for (final e in [(5, '김하늘'), (6, '박바다'), (7, '이구름')])
              {
                'userId': e.$1,
                'userName': e.$2,
                'isPaid': false,
                'paidAt': null,
              },
          ],
        );
        return ok(stored);
      }
      if (o.method == 'GET' && o.path.endsWith('/settlement')) {
        return stored == null ? err(404, 'RESOURCE_NOT_FOUND') : ok(stored);
      }
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    expect(find.byType(SettlementPage), findsOneWidget);
    expect(calls().where((c) => c == 'GET $settlementPath'), isNotEmpty);
    await fillAndRegister(tester);
    final post = http.requests.firstWhere((r) => r.method == 'POST');
    expect(post.path, endsWith(settlementPath));
    expect(post.data, {
      'totalAmount': 12000,
      'accountBank': '국민은행',
      'accountNumber': '123456-01-234567',
      'sendNotification': true,
    });
    expect(find.text('탑승자별 확인'), findsOneWidget);
    expect(find.text('3명 중 0명 확인'), findsOneWidget);
    // 등록한 뒤에는 확인 없이 나갈 수 있고 홈으로 돌아간다
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SmashDialog), findsNothing);
    expect(find.byType(HomeTabView), findsOneWidget);
  });

  testWidgets('결제자: 확인했어요와 되돌리기 → PATCH로 값을 보내고 GET으로 맞추고, 정산 삭제 → DELETE', (
    tester,
  ) async {
    stored = settlement(
      payer: 1,
      payments: [
        {'userId': 5, 'userName': '김하늘', 'isPaid': false, 'paidAt': null},
        {'userId': 6, 'userName': '박바다', 'isPaid': false, 'paidAt': null},
      ],
    );
    await start(tester, (o) async {
      if (o.method == 'PATCH') {
        // 서버는 뒤집지 않고 보낸 값으로 바꾼다. 값이 없으면 400이다
        final paid = (o.data as Map)['paid'];
        if (paid is! bool) return err(400, 'INVALID_INPUT');
        (stored!['payments'] as List).firstWhere(
            (p) => (p as Map)['userId'] == 5,
          )
          ..['isPaid'] = paid
          ..['paidAt'] = paid ? '2026-12-09T14:30' : null;
        return ok(null);
      }
      if (o.method == 'DELETE') {
        stored = null;
        return ok(null);
      }
      if (o.method == 'GET' && o.path.endsWith('/settlement')) {
        return stored == null ? err(404, 'RESOURCE_NOT_FOUND') : ok(stored);
      }
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    expect(find.text('2명 중 0명 확인'), findsOneWidget);
    http.requests.clear();
    await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
    await tester.pumpAndSettle();
    expect(calls(), ['PATCH /settlements/7/payments/5', 'GET $settlementPath']);
    expect(http.requests.first.data, {'paid': true});
    expect(find.text('2명 중 1명 확인'), findsOneWidget);
    expect(find.text('확인했어요 · 12월 9일 14:30'), findsOneWidget);

    // 되돌리면 false를 보낸다
    http.requests.clear();
    await tester.tap(button('되돌리기'));
    await tester.pumpAndSettle();
    expect(calls(), ['PATCH /settlements/7/payments/5', 'GET $settlementPath']);
    expect(http.requests.first.data, {'paid': false});
    expect(find.text('2명 중 0명 확인'), findsOneWidget);

    http.requests.clear();
    await tester.ensureVisible(button('정산 삭제'));
    await tester.tap(button('정산 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(SmashDialog), matching: button('삭제')),
    );
    await tester.pumpAndSettle();
    expect(calls(), ['DELETE /settlements/7']);
    expect(find.widgetWithText(SmashTextField, '택시비 총액'), findsOneWidget);
  });

  testWidgets('확인했어요가 시간 초과로 실패해도 서버가 처리했으면 서버 값으로 맞추고 알린다', (tester) async {
    stored = settlement(
      payer: 1,
      payments: [
        {'userId': 5, 'userName': '김하늘', 'isPaid': false, 'paidAt': null},
        {'userId': 6, 'userName': '박바다', 'isPaid': false, 'paidAt': null},
      ],
    );
    await start(tester, (o) async {
      if (o.method == 'PATCH') {
        // 서버는 뒤집지 않고 보낸 값으로 바꾼다. 값이 없으면 400이다
        final paid = (o.data as Map)['paid'];
        if (paid is! bool) return err(400, 'INVALID_INPUT');
        (stored!['payments'] as List).firstWhere(
            (p) => (p as Map)['userId'] == 5,
          )
          ..['isPaid'] = paid
          ..['paidAt'] = paid ? '2026-12-09T14:30' : null;
        throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        );
      }
      return ok(stored);
    });
    http.requests.clear();
    await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
    await tester.pumpAndSettle();
    expect(calls(), ['PATCH /settlements/7/payments/5', 'GET $settlementPath']);
    expect(http.requests.first.data, {'paid': true});
    expect(find.text('2명 중 1명 확인'), findsOneWidget);
    expect(find.text('서버 상태를 다시 확인했어요. 확인 상태가 바뀌었어요.'), findsOneWidget);
  });

  testWidgets('확인했어요가 실패하고 서버도 처리하지 않았으면 서버 값 그대로이고 오류로 알린다', (tester) async {
    stored = settlement(payer: 1);
    await start(tester, (o) async {
      if (o.method == 'PATCH') return err(500, 'SERVER_ERROR');
      return ok(stored);
    });
    await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
    await tester.pumpAndSettle();
    expect(find.text('1명 중 0명 확인'), findsOneWidget);
    expect(
      find.text('확인 상태를 바꾸지 못했어요. 서버 상태를 다시 확인했어요. 잠시 후 다시 시도해 주세요.'),
      findsOneWidget,
    );
  });

  testWidgets('탑승자: 큰 문구와 계좌만 보이고 다른 탑승자의 이름과 납부 여부는 없다', (tester) async {
    stored = {
      'id': 8,
      'payerName': '김하늘',
      'payerUserId': 5,
      'totalAmount': 12000,
      'amountPerPerson': 3000,
      'accountBank': '국민은행',
      'accountNumber': '123456-01-234567',
      'payments': [
        {'userId': 1, 'userName': '테스트', 'isPaid': false, 'paidAt': null},
        {
          'userId': 6,
          'userName': '박바다',
          'isPaid': true,
          'paidAt': '2026-12-09T14:30',
        },
        {'userId': 7, 'userName': '이구름', 'isPaid': false, 'paidAt': null},
      ],
    };
    await start(tester, (o) async => ok(stored));
    expect(find.text('김하늘님께 3,000원을 보내 주세요'), findsOneWidget);
    expect(find.textContaining('박바다'), findsNothing);
    expect(find.textContaining('이구름'), findsNothing);
    expect(find.text('3명 중 1명 확인'), findsOneWidget);
  });

  testWidgets('등록이 409면 등록하지 않고 이미 등록된 정산을 다시 불러와 보여 준다', (tester) async {
    var posts = 0;
    await start(tester, (o) async {
      if (o.method == 'POST') {
        posts++;
        stored = settlement(payer: 5);
        return err(409, 'ALREADY_EXISTS');
      }
      if (o.method == 'GET' && o.path.endsWith('/settlement')) {
        return stored == null ? err(404, 'RESOURCE_NOT_FOUND') : ok(stored);
      }
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    await fillAndRegister(tester);
    expect(posts, 1);
    expect(find.text('이미 정산이 등록됐어요. 등록된 정산을 보여 드려요.'), findsOneWidget);
    expect(find.text('김하늘님께 3,000원을 보내 주세요'), findsOneWidget);
  });

  testWidgets('등록이 다른 요청과 겹치면(409 CONCURRENT_REQUEST) 알리고 입력은 그대로 남는다', (
    tester,
  ) async {
    await start(tester, (o) async {
      if (o.method == 'POST') return err(409, 'CONCURRENT_REQUEST');
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    await fillAndRegister(tester);
    expect(find.text('다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('이미 정산이'), findsNothing);
    expect([
      for (final e in tester.widgetList<EditableText>(
        find.byType(EditableText),
      ))
        e.controller.text,
    ], everyElement(isNotEmpty));
  });

  testWidgets('네트워크 실패 뒤 다시 등록하면 먼저 GET으로 확인하고, 이미 등록돼 있으면 POST하지 않는다', (
    tester,
  ) async {
    var posts = 0;
    await start(tester, (o) async {
      if (o.method == 'POST') {
        posts++;
        stored = settlement(
          payer: 1,
          payments: [
            {'userId': 5, 'userName': '김하늘', 'isPaid': false, 'paidAt': null},
          ],
        );
        throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        );
      }
      if (o.method == 'GET' && o.path.endsWith('/settlement')) {
        return stored == null ? err(404, 'RESOURCE_NOT_FOUND') : ok(stored);
      }
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    await fillAndRegister(tester);
    expect(
      find.text('정산을 등록하지 못했어요. 다시 등록하면 먼저 이미 등록됐는지 확인해요.'),
      findsOneWidget,
    );
    expect(find.byType(SettlementPage), findsOneWidget);
    // 다시 등록한다: 입력은 그대로 남아 있다
    http.requests.clear();
    await tester.ensureVisible(button('등록하기'));
    await tester.tap(button('등록하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('등록하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(posts, 1, reason: '두 번째 POST가 없다');
    expect(calls(), ['GET $settlementPath']);
    expect(find.text('탑승자별 확인'), findsOneWidget);
  });

  testWidgets('이 호차의 탑승자가 아니면(403) 안내하고 뒤로 가면 홈이다', (tester) async {
    await start(tester, (o) async => err(403, 'FORBIDDEN'));
    expect(find.text('이 호차의 탑승자만 볼 수 있어요'), findsOneWidget);
    await tester.tap(button('돌아가기'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeTabView), findsOneWidget);
  });

  testWidgets('불러오지 못하면(500) 다시 시도로 다시 불러온다', (tester) async {
    var fail = true;
    await start(tester, (o) async {
      if (fail) return err(500, 'SERVER_ERROR');
      return err(404, 'RESOURCE_NOT_FOUND');
    });
    expect(find.text('정산을 불러오지 못했어요'), findsOneWidget);
    fail = false;
    await tester.tap(button('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SmashTextField, '택시비 총액'), findsOneWidget);
  });

  testWidgets('정산이 새로 부르는 서버 호출은 정산 API 네 개뿐이다 (홈의 투표 조회는 기존, 호차는 기존 가짜)', (
    tester,
  ) async {
    stored = settlement(payer: 1);
    await start(tester, (o) async => ok(stored));
    for (final r in http.requests) {
      final path = r.path.split('/api/v1').last;
      expect(
        path == settlementPath ||
            path.startsWith('/settlements/') ||
            path.startsWith('/polls'), // 홈이 부르는 투표 조회
        isTrue,
        reason: '${r.method} $path',
      );
    }
    expect(userId, 1);
  });
}
