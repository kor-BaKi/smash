import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/transport/assign_page.dart';
import 'package:app/features/transport/assign_sheets.dart';
import 'package:app/features/transport/assign_widgets.dart';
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

/// 실제 `routerProvider`와 진짜 배정 notifier, 가짜 서버로 본 호차 배정의 한 바퀴:
/// 운영 탭의 "호차 배정"으로 들어가서, 사람을 눌러 나누고, 저장하고(POST 본문), 저장 뒤 확인 없이 돌아온다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  var serverGroups = <Map<String, Object?>>[];
  Object? postBody;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    serverGroups = [];
    postBody = null;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code, String message) =>
      jsonResponse(status, {
        'success': false,
        'error': {'code': code, 'message': message},
      });

  Map<String, Object?> person(int id, String name, String? travel) => {
    'userId': id,
    'name': name,
    'studentNo': '2026${id.toString().padLeft(4, '0')}',
    'participationType': 'REGULAR',
    'travelType': travel,
  };

  Future<void> start(
    WidgetTester tester, {
    Future<ResponseBody> Function(RequestOptions o)? onPost,
    bool todayEmpty = false,
  }) async {
    http = FakeHttpAdapter((o) async {
      final path = o.path.split('/api/v1').last;
      if (path == '/me/activities/today') {
        return ok(
          todayEmpty
              ? []
              : [
                  {
                    'activityId': 7,
                    'activityDate': '2026-12-10',
                    'groupId': 1,
                    'groupLabel': '목 1-3시',
                    'activityType': 'REGULAR',
                    'isMyGroup': true,
                    'availableButtons': <String>[],
                    'myParticipation': null,
                    'voteClosed': false,
                  },
                ],
        );
      }
      if (path == '/activities/7/transport-groups' && o.method == 'GET') {
        return ok(serverGroups);
      }
      if (path == '/admin/activities/7/participants') {
        return ok([
          person(2, '임원', 'TOGETHER'),
          person(3, '김하늘', 'TOGETHER'),
          person(4, '박바다', 'TOGETHER'),
          person(5, '이구름', 'TOGETHER'),
          person(6, '최노을', 'TOGETHER'),
          person(8, '혼자가', 'ALONE'),
          person(9, '미정이', null),
        ]);
      }
      if (path == '/admin/activities/7/transport-groups' &&
          o.method == 'POST') {
        postBody = o.data;
        if (onPost != null) return onPost(o);
        final groups = (o.data as Map)['groups'] as List;
        serverGroups = [
          for (var i = 0; i < groups.length; i++)
            {
              'groupId': 70 + i,
              'groupNumber': i + 1,
              'members': [
                for (final m in groups[i]['memberIds'] as List)
                  {'userId': m, 'name': '이름$m', 'travelType': null},
              ],
            },
        ];
        return ok(serverGroups);
      }
      return err(404, 'RESOURCE_NOT_FOUND', '없어요');
    });
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 홈의 방학 안내가 학기를 받는 요청은 이 시험이 보는 것이 아니다 (학기 중으로 고정)
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          // 임원 홈의 다음 회비 기간 카드가 회차와 학기를 받는 요청은 이 시험이 보는 것이 아니다 (알릴 것 없음으로 고정)
          duesNextRoundProvider.overrideWith((ref) async => null),
          semesterCurrentRemoteProvider.overrideWithValue(
            FakeSemesterCurrentRemote.inSemester(),
          ),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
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
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
    expect(find.byType(AdminMenuPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('호차 배정')));
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder tile(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(AssignPersonTile),
  );

  testWidgets('운영 탭의 호차 배정으로 들어가면 오늘 활동과 후보가 보인다 (혼자 이동과 이동 방법 미선택은 후보가 아니다)', (
    tester,
  ) async {
    await start(tester);
    expect(find.byType(TransportAssignPage), findsOneWidget);
    expect(find.text('12월 10일 목 1-3시'), findsOneWidget);
    expect(find.text(assignNotifiesText), findsOneWidget, reason: '오늘 활동');
    expect(find.byType(AssignPersonTile), findsNWidgets(5));
    expect(tile('혼자가'), findsNothing);
    expect(tile('미정이'), findsNothing);
    expect(find.text('이동 방법을 아직 고르지 않았어요 1명'), findsOneWidget);
    // 서버 호출: 오늘 활동 → 호차와 응답자
    final paths = [
      for (final r in http.requests)
        '${r.method} ${r.path.split('/api/v1').last}',
    ];
    expect(paths.first, 'GET /me/activities/today');
    expect(paths, contains('GET /activities/7/transport-groups'));
    expect(paths, contains('GET /admin/activities/7/participants'));
  });

  testWidgets('나누고 저장하면 호차 순서와 멤버 id 그대로 POST하고, 저장 뒤에는 확인 없이 운영 탭으로 돌아온다', (
    tester,
  ) async {
    await start(tester);
    for (final name in ['임원', '김하늘', '박바다', '이구름']) {
      await tester.ensureVisible(tile(name));
      await tester.tap(tile(name));
      await tester.pump();
    }
    expect(find.text('가득 찼어요'), findsOneWidget);
    // 넣을 호차는 비어 있는 다음 호차가 없어서 그대로이다: 호차를 더해 최노을을 넣는다
    await tester.ensureVisible(button('호차 추가'));
    await tester.tap(button('호차 추가'));
    await tester.pump();
    await tester.ensureVisible(tile('최노을'));
    await tester.tap(tile('최노을'));
    await tester.pump();
    await tester.tap(button('저장하기'));
    await tester.pumpAndSettle();
    expect(find.text('이대로 저장할까요?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('저장하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(postBody, {
      'groups': [
        {
          'memberIds': [2, 3, 4, 5],
        },
        {
          'memberIds': [6],
        },
      ],
    });
    expect(find.text('호차 배정을 저장했어요.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TransportAssignPage), findsNothing);
    expect(find.text('나갈까요?'), findsNothing);
    expect(find.byType(AdminMenuPage), findsOneWidget);
  });

  testWidgets('저장하지 않고 나가려 하면 확인을 받고, 나가면 서버에는 아무것도 보내지 않는다', (tester) async {
    await start(tester);
    await tester.ensureVisible(tile('임원'));
    await tester.tap(tile('임원'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('나갈까요?'), findsOneWidget);
    await tester.tap(button('나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminMenuPage), findsOneWidget);
    expect(postBody, isNull);
  });

  testWidgets('정산이 있어서 서버가 409로 거절하면 안내하고 내가 나눈 배정은 그대로 남는다', (tester) async {
    await start(
      tester,
      onPost: (o) async => err(
        409,
        'SETTLEMENT_EXISTS',
        '정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.',
      ),
    );
    await tester.ensureVisible(tile('임원'));
    await tester.tap(tile('임원'));
    await tester.pump();
    await tester.tap(button('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('저장하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('정산이 있어서 바꿀 수 없어요'), findsWidgets);
    expect(find.textContaining('결제자에게 정산 삭제를 요청한 뒤 다시 저장해 주세요'), findsWidgets);
    await tester.tap(button('확인'));
    await tester.pumpAndSettle();
    expect(find.byType(AssignMemberChip), findsOneWidget);
    expect(
      find.widgetWithText(SmashInlineNotice, '정산이 있어서 바꿀 수 없어요'),
      findsOneWidget,
    );
  });

  testWidgets('저장이 다른 요청과 겹치면 정산 안내가 아니라 겹쳤다고 알리고 내가 나눈 배정은 남는다', (
    tester,
  ) async {
    await start(
      tester,
      onPost: (o) async => err(409, 'CONCURRENT_REQUEST', '서버 문구'),
    );
    await tester.ensureVisible(tile('임원'));
    await tester.tap(tile('임원'));
    await tester.pump();
    await tester.tap(button('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('저장하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.textContaining('정산이 있어서'), findsNothing);
    expect(find.byType(AssignMemberChip), findsOneWidget);
  });

  testWidgets('저장이 시간 초과로 실패하면 서버를 다시 받아 실제 상태를 맞춘다 (서버에는 저장돼 있었음)', (
    tester,
  ) async {
    await start(
      tester,
      onPost: (o) async {
        serverGroups = [
          {
            'groupId': 70,
            'groupNumber': 1,
            'members': [
              {'userId': 2, 'name': '임원', 'travelType': null},
            ],
          },
        ];
        throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        );
      },
    );
    await tester.ensureVisible(tile('임원'));
    await tester.tap(tile('임원'));
    await tester.pump();
    await tester.tap(button('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: button('저장하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('응답이 늦었지만 서버를 다시 확인했어요. 배정이 저장돼 있어요.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('나갈까요?'), findsNothing, reason: '저장된 것으로 맞췄다');
  });

  testWidgets('오늘 활동이 없으면 안내한다', (tester) async {
    await start(tester, todayEmpty: true);
    expect(find.text('오늘은 활동이 없어요'), findsOneWidget);
  });
}
