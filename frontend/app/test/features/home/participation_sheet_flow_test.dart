import 'dart:io';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/home/page/participation_sheet.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/transport/assign_page.dart';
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

/// 실제 `routerProvider`로 본 홈의 한 바퀴: "참여 현황 보기" → 시트(응답별 이름) → "호차 배정" → 호차 배정 화면 → 돌아오면 홈.
/// 부원 계정은 같은 시트를 열어도 미응답과 호차 배정 버튼이 없다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  var hasGroups = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    hasGroups = false;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});

  Map<String, Object?> who(int id, String name, [String? travel]) => {
    'userId': id,
    'name': name,
    'travelType': travel,
  };

  Future<void> start(WidgetTester tester, {required bool admin}) async {
    http = FakeHttpAdapter((o) async {
      final path = o.path.split('/api/v1').last;
      if (path == '/activities/1') {
        return ok({
          'activityId': 1,
          'activityDate': '2026-11-26',
          'groupLabel': '월 13:30 조',
          'activityType': 'REGULAR',
          'isCancelled': false,
          'summary': {
            'regular': 2,
            'carryover': 0,
            'otherGroup': 0,
            'freeAttend': 0,
            'absent': 1,
          },
          'participants': {
            'regular': [who(2, '임원', 'TOGETHER'), who(3, '김하늘', 'ALONE')],
            'carryover': <Object?>[],
            'otherGroup': <Object?>[],
            'freeAttend': <Object?>[],
            'absent': [who(4, '박바다')],
          },
        });
      }
      if (path == '/admin/groups/1/members') {
        return ok([
          for (final e in [(2, '임원'), (3, '김하늘'), (4, '박바다'), (5, '이구름')])
            {
              'id': e.$1,
              'name': e.$2,
              'studentNo': '2026${e.$1}',
              'status': 'ACTIVE',
              'role': 'MEMBER',
              'groupId': 1,
            },
        ]);
      }
      if (path == '/activities/1/transport-groups') {
        return ok(
          hasGroups
              ? [
                  {
                    'groupId': 9,
                    'groupNumber': 1,
                    'members': [who(2, '임원')],
                  },
                ]
              : [],
        );
      }
      if (path == '/me/activities/today') {
        // 내 조의 활동은 2번이고, 홈에서 누른 활동은 1번이다 (호차 배정이 누른 활동으로 열리는지 가린다)
        return ok([
          for (final e in [(2, '화 15:30 조', true), (1, '월 13:30 조', false)])
            {
              'activityId': e.$1,
              'activityDate': '2026-11-26',
              'groupId': 1,
              'groupLabel': e.$2,
              'activityType': 'REGULAR',
              'isMyGroup': e.$3,
              'availableButtons': <String>[],
              'myParticipation': null,
              'voteClosed': false,
            },
        ]);
      }
      if (path == '/admin/activities/1/participants') {
        return ok([
          {
            'userId': 2,
            'name': '임원',
            'studentNo': '20262',
            'participationType': 'REGULAR',
            'travelType': 'TOGETHER',
          },
        ]);
      }
      return jsonResponse(404, {
        'success': false,
        'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없어요'},
      });
    });
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          // 임원 홈의 다음 회비 기간 카드가 회차와 학기를 받는 요청은 이 시험이 보는 것이 아니다 (알릴 것 없음으로 고정)
          duesNextRoundProvider.overrideWith((ref) async => null),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: admin ? galleryAdminWithGroup : galleryMemberWithGroup,
              ),
            ),
          ),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [galleryActivity(group: '월 13:30 조')],
            ),
          ),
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
  }

  List<String> calls() => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  Finder button(String label) => find.widgetWithText(SmashButton, label);

  testWidgets(
    '임원: 홈에서 시트를 열면 응답별 이름과 미응답이 보이고, 호차 배정을 누르면 그 활동의 호차 배정이 열리고 돌아오면 홈이다',
    (tester) async {
      await start(tester, admin: true);
      await tester.ensureVisible(find.text('참여 현황 보기'));
      await tester.tap(find.text('참여 현황 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(ParticipationSheetBody), findsOneWidget);
      expect(find.text('11월 26일 월 13:30 조'), findsOneWidget);
      // 요약 칸: 참여 2, 불참 1, 미응답 1 (숫자만 있고 "명"은 없다)
      Finder cell(String name, String count) => find.descendant(
        of: find.byKey(ValueKey('cell-$name')),
        matching: find.text(count),
      );
      expect(cell('participating', '2'), findsOneWidget);
      expect(cell('absent', '1'), findsOneWidget);
      expect(cell('noResponse', '1'), findsOneWidget);
      // 서버 호출: 응답, 조 부원, 호차 (기존 경로 그대로, 읽기만)
      expect(calls().toSet(), {
        'GET /activities/1',
        'GET /admin/groups/1/members',
        'GET /activities/1/transport-groups',
      });
      // 한 목록: 참여 쪽(가나다 순)이 먼저, 불참이 맨 밑이다
      expect(find.text('박바다'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('김하늘')).dy,
        lessThan(tester.getTopLeft(find.text('박바다')).dy),
      );
      // 묶음: 함께 이동(임원), 혼자 이동(김하늘), 불참(박바다)
      expect(find.text('함께 이동 1명'), findsOneWidget);
      expect(find.text('혼자 이동 1명'), findsOneWidget);
      expect(find.text('불참 1명'), findsOneWidget);
      expect(find.text('이구름'), findsNothing, reason: '미응답은 전체 목록에 섞이지 않는다');
      await tester.tap(find.byKey(const ValueKey('cell-noResponse')));
      await tester.pump();
      expect(find.text('이구름'), findsOneWidget);
      expect(find.text('김하늘'), findsNothing);

      http.requests.clear();
      await tester.tap(button('호차 배정하기'));
      await tester.pumpAndSettle();
      expect(
        find.byType(ParticipationSheetBody),
        findsNothing,
        reason: '시트는 닫혔다',
      );
      expect(find.byType(TransportAssignPage), findsOneWidget);
      expect(
        find.text('11월 26일 월 13:30 조'),
        findsOneWidget,
        reason: '누른 활동으로 열린다',
      );
      expect(calls(), contains('GET /admin/activities/1/participants'));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsNothing);
      expect(find.text('참여 현황 보기'), findsOneWidget, reason: '돌아오면 홈이 그대로 보인다');
    },
  );

  testWidgets('임원: 이미 호차 배정이 있으면 버튼이 "호차 배정 보기·수정"이다', (tester) async {
    hasGroups = true;
    await start(tester, admin: true);
    await tester.ensureVisible(find.text('참여 현황 보기'));
    await tester.tap(find.text('참여 현황 보기'));
    await tester.pumpAndSettle();
    expect(button('호차 배정 보기·수정'), findsOneWidget);
  });

  testWidgets(
    '부원: 같은 시트에서 불참한 부원의 이름은 보이지만 미응답과 호차 배정 버튼은 없고 조 부원과 호차도 부르지 않는다',
    (tester) async {
      await start(tester, admin: false);
      await tester.ensureVisible(find.text('참여 현황 보기'));
      await tester.tap(find.text('참여 현황 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(ParticipationSheetBody), findsOneWidget);
      expect(find.text('박바다'), findsOneWidget, reason: '불참한 부원의 이름도 부원에게 보인다');
      expect(find.textContaining('미응답'), findsNothing);
      expect(find.textContaining('호차 배정'), findsNothing);
      expect(calls(), ['GET /activities/1']);
    },
  );

  test('옛 대화상자와 옛 상태가 남아 있지 않다 (새 시트로 바뀌었다)', () {
    expect(
      File('lib/features/home/page/activity_detail_dialog.dart').existsSync(),
      isFalse,
    );
    final provider = File(
      'lib/features/home/provider/activity_provider.dart',
    ).readAsStringSync();
    expect(provider.contains('loadActivityDetail'), isFalse);
    expect(provider.contains('selectedDetail'), isFalse);
  });
}
