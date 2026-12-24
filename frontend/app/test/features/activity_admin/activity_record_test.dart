import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'dart:convert';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_activity_admin.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/activity_admin/activity_day_page.dart';
import 'package:app/features/activity_admin/activity_day_provider.dart';
import 'package:app/features/home/model/activity_admin_model.dart';
import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/page/participation_sheet.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';

/// 날짜별 활동 관리의 "참여 현황": 모든 활동 카드에 버튼, 누를 때만 상세 한 번, 호차 배정과 미응답 없음. 홈에서 여는 시트는 그대로
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ActivitySummaryItem act(
    int id, {
    bool cancelled = false,
    String type = 'REGULAR',
  }) => ActivitySummaryItem(
    activityId: id,
    activityDate: '2026-12-10',
    groupLabel: id == 1 ? '목 1-3시' : '목 3-5시',
    activityType: type,
    isCancelled: cancelled,
    summary: ActivitySummary(
      regular: 5,
      carryover: 1,
      otherGroup: 0,
      freeAttend: 0,
      absent: 2,
    ),
  );

  ActivityDayState dayState(List<ActivitySummaryItem> items) =>
      ActivityDayState(
        phase: DayPhase.ready,
        selectedDate: DateTime(2026, 12, 10),
        serverToday: DateTime(2026, 12, 10),
        activities: items,
      );

  Map<String, Object?> person(int id, String name, [String? travel]) => {
    'userId': id,
    'name': name,
    'travelType': travel,
  };

  Map<String, Object?> detail({
    bool cancelled = false,
    String type = 'REGULAR',
  }) => {
    'activityId': 1,
    'activityDate': '2026-12-10',
    'groupLabel': '목 1-3시',
    'activityType': type,
    'isCancelled': cancelled,
    'summary': {
      'regular': 2,
      'carryover': 1,
      'otherGroup': 1,
      'freeAttend': 1,
      'absent': 1,
    },
    'participants': {
      'regular': [person(1, '다람', 'TOGETHER'), person(2, '탈퇴한 회원', 'ALONE')],
      'carryover': [person(8, '한솔', 'TOGETHER')],
      'otherGroup': [person(10, '윤서진', 'ALONE')],
      'freeAttend': [person(7, '정다온')],
      'absent': [person(13, '신지안')],
    },
  };

  FakeHttpAdapter serve({
    int detailStatus = 200,
    bool cancelled = false,
    String type = 'REGULAR',
  }) {
    final http = FakeHttpAdapter((o) async {
      final path = o.path.split('/api/v1').last;
      if (path == '/activities/1' && detailStatus == 200) {
        return ResponseBody.fromString(
          jsonEncode({
            'success': true,
            'data': detail(cancelled: cancelled, type: type),
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      if (path == '/activities/1') {
        return jsonResponse(detailStatus, {
          'success': false,
          'error': {'code': 'X', 'message': '서버 문구'},
        });
      }
      return jsonResponse(404, {
        'success': false,
        'error': {'code': 'X', 'message': 'x'},
      });
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  List<String> calls(FakeHttpAdapter http) => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  Future<void> openDay(
    WidgetTester tester,
    List<ActivitySummaryItem> items, {
    double height = 844,
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activityDayProvider.overrideWith(
            (r) => FakeActivityDayNotifier(initial: dayState(items)),
          ),
        ],
        child: MaterialApp(home: const ActivityDayPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder record() => find.widgetWithText(SmashButton, '참여 현황');
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  group('버튼', () {
    testWidgets('정규, 자유, 취소된 활동 카드 모두에 있다 (카드 수만큼)', (tester) async {
      await openDay(tester, [
        act(1),
        act(2, type: 'FREE'),
        act(3, cancelled: true),
      ], height: 2400);
      expect(record(), findsNWidgets(3));
    });

    testWidgets('활동이 없는 날에는 없다', (tester) async {
      await openDay(tester, []);
      expect(record(), findsNothing);
    });

    testWidgets('처리 중인 활동의 버튼은 눌러지지 않는다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activityDayProvider.overrideWith(
              (r) => FakeActivityDayNotifier(
                initial: ActivityDayState(
                  phase: DayPhase.ready,
                  selectedDate: DateTime(2026, 12, 10),
                  serverToday: DateTime(2026, 12, 10),
                  activities: [act(1)],
                  busyIds: const {1},
                ),
              ),
            ),
          ],
          child: MaterialApp(home: const ActivityDayPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SmashButton>(record()).onPressed, isNull);
    });
  });

  group('서버 호출', () {
    testWidgets('목록을 열 때는 호출하지 않고, 버튼을 누르면 GET /activities/{id} 한 번만 부른다', (
      tester,
    ) async {
      final http = serve();
      await openDay(tester, [act(1), act(2)]);
      expect(calls(http), isEmpty, reason: '활동마다 상세를 미리 부르지 않는다');
      await tester.tap(record().first);
      await tester.pumpAndSettle();
      expect(calls(http), ['GET /activities/1'], reason: '조 부원 목록과 호차 호출이 없다');
      expect(http.requests.single.queryParameters, isEmpty);
    });

    testWidgets('닫고 다시 열면 새로 받는다 (한 번씩)', (tester) async {
      final http = serve();
      await openDay(tester, [act(1)]);
      for (var i = 0; i < 2; i++) {
        await tester.tap(record());
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(195, 20)); // 시트 바깥(어두운 곳)
        await tester.pumpAndSettle();
      }
      expect(calls(http), ['GET /activities/1', 'GET /activities/1']);
    });
  });

  group('날짜별 관리에서 연 시트', () {
    testWidgets('칸은 참여와 불참 둘뿐이고 호차 배정 단추와 미응답이 없다', (tester) async {
      serve();
      await openDay(tester, [act(1)]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(
        inSheet(find.byKey(const ValueKey('cell-participating'))),
        findsOneWidget,
      );
      expect(
        inSheet(find.byKey(const ValueKey('cell-absent'))),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cell-noResponse')), findsNothing);
      expect(
        inSheet(find.text('12월 10일 목 1-3시')),
        findsOneWidget,
        reason: '날짜 뒤에 요일을 겹쳐 쓰지 않는다 (조 이름에 요일이 있다)',
      );
      expect(inSheet(find.textContaining('호차 배정')), findsNothing);
      expect(inSheet(find.text('미응답')), findsNothing);
    });

    testWidgets('줄마다 응답 종류가 보이고, 탈퇴한 회원은 서버 이름 그대로 보인다', (tester) async {
      serve();
      await openDay(tester, [act(1)]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      for (final kind in ['참여', '이월', '타조참', '자유참석']) {
        expect(inSheet(find.text(kind)), findsWidgets, reason: kind);
      }
      expect(inSheet(find.text('탈퇴한 회원')), findsOneWidget);
      expect(inSheet(find.text('한솔')), findsOneWidget);
    });

    testWidgets('취소된 활동도 시트가 열리고 제목에 취소됨이 붙는다', (tester) async {
      final http = serve(cancelled: true);
      await openDay(tester, [act(1, cancelled: true)]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(calls(http), ['GET /activities/1']);
      expect(inSheet(find.text('12월 10일 목 1-3시 · 취소됨')), findsOneWidget);
      expect(inSheet(find.text('한솔')), findsOneWidget);
    });

    testWidgets('자유 활동도 열린다', (tester) async {
      serve(type: 'FREE');
      await openDay(tester, [act(1, type: 'FREE')]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(inSheet(find.text('정다온')), findsOneWidget);
    });

    testWidgets('불러오기 실패와 404는 안내하고, 다시 시도하면 한 번 더 부른다', (tester) async {
      final http = serve(detailStatus: 500);
      await openDay(tester, [act(1)]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(inSheet(find.text('참여 현황을 불러오지 못했어요')), findsOneWidget);
      await tester.tap(inSheet(find.text('다시 시도')));
      await tester.pumpAndSettle();
      expect(calls(http), ['GET /activities/1', 'GET /activities/1']);
    });

    testWidgets('404는 활동을 찾을 수 없다고 안내한다', (tester) async {
      serve(detailStatus: 404);
      await openDay(tester, [act(1)]);
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(inSheet(find.text('활동을 찾을 수 없어요')), findsOneWidget);
      expect(inSheet(find.textContaining('목록에서 다시 확인해 주세요')), findsOneWidget);
      expect(inSheet(find.textContaining('홈에서')), findsNothing);
    });
  });

  group('홈에서 여는 시트는 그대로', () {
    testWidgets('임원: 미응답 칸과 호차 배정 단추가 있고 조 부원과 호차를 부른다', (tester) async {
      final http = FakeHttpAdapter((o) async {
        final path = o.path.split('/api/v1').last;
        Object? data;
        if (path == '/activities/1') {
          data = detail();
        } else if (path == '/admin/groups/5/members') {
          data = [
            {
              'id': 4,
              'name': '라',
              'studentNo': '20264',
              'status': 'ACTIVE',
              'role': 'MEMBER',
              'groupId': 5,
            },
          ];
        } else if (path == '/activities/1/transport-groups') {
          data = [];
        } else {
          return jsonResponse(404, {'success': false});
        }
        return ResponseBody.fromString(
          jsonEncode({'success': true, 'data': data}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      ApiClient.instance.httpClientAdapter = http;
      tester.view.physicalSize = const Size(390, 844);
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
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showParticipationSheet(
                    context,
                    activityId: 1,
                    groupId: 5,
                    title: '12월 10일 목 1-3시',
                    isAdmin: true,
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cell-noResponse')), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '호차 배정하기'), findsOneWidget);
      expect(calls(http).toSet(), {
        'GET /activities/1',
        'GET /admin/groups/5/members',
        'GET /activities/1/transport-groups',
      });
    });
  });

  group('홈에서 여는 시트의 404 안내는 그대로', () {
    testWidgets('활동을 찾을 수 없으면 "홈에서 다시 확인해 주세요"', (tester) async {
      serve(detailStatus: 404);
      tester.view.physicalSize = const Size(390, 844);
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
                initial: AuthState(user: galleryMemberWithGroup),
              ),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showParticipationSheet(
                    context,
                    activityId: 1,
                    groupId: 5,
                    title: '12월 10일 목 1-3시',
                    isAdmin: false,
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('홈에서 다시 확인해 주세요'), findsOneWidget);
      expect(find.textContaining('목록에서'), findsNothing);
    });
  });

  group('실제 라우터', () {
    testWidgets('운영 탭 → 날짜별 활동 관리 → 참여 현황 시트 열고 닫기 → 뒤로', (tester) async {
      final http = serve();
      tester.view.physicalSize = const Size(390, 844);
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
            activityDayProvider.overrideWith(
              (r) => FakeActivityDayNotifier(initial: dayState([act(1)])),
            ),
          ],
          child: Consumer(
            builder: (context, r, _) =>
                MaterialApp.router(routerConfig: r.watch(routerProvider)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashMenuTile, '날짜별 활동 관리'));
      await tester.pumpAndSettle();
      await tester.tap(record());
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(calls(http), ['GET /activities/1']);
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityDayPage), findsNothing);
    });
  });
}
