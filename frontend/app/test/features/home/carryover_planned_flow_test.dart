import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';
import 'package:app/features/home/page/carryover_sheet.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/schedule_calendar_text.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/guarantee_fixtures.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`와 진짜 활동, 참여 기록 notifier, 상태를 가진 가짜 서버로 본 미래 날짜 이월:
/// 예정 날짜(활동 id가 없다)를 골라 확정하고, 홈 카드와 일정 탭에 보이고, 취소하면 둘 다 돌아온다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;

  /// 서버가 가진 오늘 활동의 응답 (없으면 null)
  Map<String, Object?>? response;
  bool reject = false;

  /// 오늘(12월 30일)이 이미 미리 이월에 쓴 날이라 정규 참여 단추가 없는가
  bool usedToday = false;
  late List<Map<String, Object?>> candidates;

  Map<String, Object?> candidate(int? id, String date, String status) => {
    'targetActivityId': id,
    'date': date,
    'status': status,
  };

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    response = null;
    reject = false;
    usedToday = false;
    candidates = [
      candidate(9, '2026-12-31', 'FUTURE'),
      candidate(7, '2026-12-23', 'PAST_ABSENT'),
      candidate(null, '2027-01-05', 'FUTURE'),
      candidate(null, '2027-01-08', 'FUTURE'),
    ];
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});

  Future<ResponseBody> server(RequestOptions o) async {
    final path = o.path.split('/api/v1').last;
    if (path == '/me/activities/today') {
      return ok([
        {
          'activityId': 1,
          'activityDate': '2026-12-30',
          'groupId': 1,
          'groupLabel': '수 1-3시',
          'activityType': 'REGULAR',
          'isMyGroup': true,
          'availableButtons': usedToday
              ? ['CARRYOVER', 'OTHER_GROUP']
              : ['REGULAR', 'CARRYOVER', 'ABSENT'],
          'myParticipation': response,
          'voteClosed': false,
        },
      ]);
    }
    if (path == '/me/activities/1/carryover-candidates') {
      return ok([
        for (final c in candidates)
          if (c['targetActivityId'] != null ||
              '${o.queryParameters['includePlanned']}' == 'true')
            c,
      ]);
    }
    if (path == '/me/activities/1/participation') {
      if (o.method == 'DELETE') {
        response = null;
        return ok(null);
      }
      final body = o.data as Map;
      if (reject) {
        candidates.removeWhere((c) => c['date'] == body['targetDate']);
        return jsonResponse(400, {
          'success': false,
          'error': {'code': 'INVALID_CARRYOVER_TARGET', 'message': '서버 문구'},
        });
      }
      final id = body['targetActivityId'];
      response = {
        'participationId': 5,
        'type': body['type'],
        'travelType': null,
        'targetDate': body['type'] != 'CARRYOVER'
            ? null
            : body['targetDate'] ??
                  candidates.firstWhere(
                    (c) => c['targetActivityId'] == id,
                  )['date'],
      };
      return ok(null);
    }
    if (path == '/me/participations') {
      final to = o.queryParameters['to'] as String;
      return ok({
        'from': o.queryParameters['from'],
        'to': to,
        'items': [
          if (response != null)
            {
              'activityId': 1,
              'activityDate': '2026-12-30',
              'groupId': 1,
              'groupLabel': '수 1-3시',
              'timeSlot': 'SLOT_13_15',
              'timeSlotLabel': '1-3시',
              'type': response!['type'],
              'carryoverTargetActivityId': null,
              'carryoverTargetDate': response!['targetDate'],
              'isFree': false,
            },
        ],
        'today': '2026-12-30',
        'periods': [
          periodJson(
            '2026-12-07',
            '2027-01-15',
            round: '겨울 1차 회비',
            guaranteed: 5,
            done: response == null ? 1 : 2,
          ),
        ],
      });
    }
    if (path == '/calendar') return ok([]);
    return jsonResponse(404, {
      'success': false,
      'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
    });
  }

  Future<void> start(WidgetTester tester) async {
    http = FakeHttpAdapter(server);
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1700);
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
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          semesterCurrentRemoteProvider.overrideWithValue(
            FakeSemesterCurrentRemote.inSemester(),
          ),
          scheduleClockProvider.overrideWithValue(() => DateTime(2026, 12, 30)),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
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

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$label, ')));
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^이월, ')));
    await tester.pumpAndSettle();
    expect(find.text('이월할 날짜를 골라 주세요'), findsOneWidget);
  }

  /// 이월 시트의 날짜 줄이 골라져 있는가 (스크린리더가 읽는 값)
  bool selected(WidgetTester tester, String day) => tester
      .getSemantics(find.text(day))
      .flagsCollection
      .isSelected
      .toString()
      .contains('isTrue');

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
    await tester.pumpAndSettle();
  }

  Object? lastPost() => http.requests
      .where((r) => r.method == 'POST' && r.path.endsWith('/participation'))
      .last
      .data;

  /// 이어서 뜨는 이동 방법 시트를 닫는다
  Future<void> skipTravel(WidgetTester tester) async {
    expect(find.text('이동 방법을 골라 주세요'), findsOneWidget);
    await tester.tap(find.widgetWithText(SmashButton, '나중에 정할게요'));
    await tester.pumpAndSettle();
  }

  testWidgets('예정 날짜 이월 → 홈 카드와 일정 탭에 보임 → 취소하면 둘 다 돌아온다', (tester) async {
    await start(tester);
    await openSheet(tester);
    expect(
      http.requests
          .lastWhere((r) => r.path.endsWith('/carryover-candidates'))
          .queryParameters,
      {'includePlanned': true},
    );
    expect(find.text('1월 5일 (화)'), findsOneWidget);
    expect(find.textContaining('미리 쓰는'), findsNothing, reason: '고르기 전');

    await tester.tap(find.text('1월 8일 (금)'));
    await tester.pumpAndSettle();
    expect(
      find.text('1월 8일 활동을 미리 쓰는 거예요. 그날은 정규 참여를 할 수 없어요.'),
      findsOneWidget,
    );
    await confirm(tester);
    expect(lastPost(), {'type': 'CARRYOVER', 'targetDate': '2027-01-08'});
    await skipTravel(tester);
    expect(find.text('이월로 응답했어요'), findsOneWidget);
    expect(find.text('1월 8일 (금) 활동을 이월했어요'), findsOneWidget);

    // 일정 탭: 다음 달의 그날을 누르면 미리 쓴 날이라고 알린다
    await goTab(tester, '일정');
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^1월 8일')));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleCalendarText.usedAheadTitle), findsOneWidget);
    expect(
      find.text('12월 30일 활동에 이월했어요. 이 날은 정규 참여를 할 수 없어요.'),
      findsOneWidget,
    );
    expect(find.text('이 날은 일정이 없어요'), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('^1월 5일')));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleCalendarText.usedAheadTitle), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('^1월 8일')));
    await tester.pumpAndSettle();

    // 취소
    await goTab(tester, '홈');
    await tester.tap(find.widgetWithText(SmashButton, '다시 선택'));
    await tester.pumpAndSettle();
    expect(find.textContaining('활동을 이월했어요'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^이월, ')), findsOneWidget);
    await goTab(tester, '일정');
    expect(find.text('1월 8일 금요일'), findsOneWidget, reason: '보던 날은 그대로');
    expect(find.text(ScheduleCalendarText.usedAheadTitle), findsNothing);
  });

  testWidgets('이월 뒤 다른 응답으로 바꾸면 홈 카드와 일정이 그 응답으로 바뀐다', (tester) async {
    response = {
      'participationId': 5,
      'type': 'CARRYOVER',
      'travelType': null,
      'targetDate': '2026-12-31',
    };
    await start(tester);
    expect(find.text('12월 31일 (목) 활동을 이월했어요'), findsOneWidget);
    await goTab(tester, '일정');
    await tester.tap(find.bySemanticsLabel(RegExp('^12월 31일')));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleCalendarText.usedAheadTitle), findsOneWidget);

    await goTab(tester, '홈');
    await tester.tap(find.widgetWithText(SmashButton, '다시 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^참여, ')));
    await tester.pumpAndSettle();
    await skipTravel(tester);
    expect(find.text('참여로 응답했어요'), findsOneWidget);
    expect(find.textContaining('활동을 이월했어요'), findsNothing);
    await goTab(tester, '일정');
    expect(find.text(ScheduleCalendarText.usedAheadTitle), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('^12월 30일')));
    await tester.pumpAndSettle();
    expect(find.text('1-3시 · 참여'), findsOneWidget);
  });

  testWidgets('예정 날짜가 여럿이어도 하나만 골라지고, 과거 날짜로 바꾸면 안내가 사라지며 활동 id로 보낸다', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    await openSheet(tester);
    await tester.tap(find.text('1월 5일 (화)'));
    await tester.pumpAndSettle();
    expect(selected(tester, '1월 5일 (화)'), isTrue);
    expect(selected(tester, '1월 8일 (금)'), isFalse);
    expect(find.text(carryoverAheadNotice('2027-01-05')), findsOneWidget);

    await tester.tap(find.text('12월 23일 (수)'));
    await tester.pumpAndSettle();
    expect(selected(tester, '1월 5일 (화)'), isFalse);
    expect(find.textContaining('미리 쓰는'), findsNothing, reason: '지난 날짜');
    await confirm(tester);
    expect(lastPost(), {'type': 'CARRYOVER', 'targetActivityId': 7});
    await skipTravel(tester);
    expect(find.text('12월 23일 (수) 활동을 이월했어요'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('활동이 이미 있는 미래 날짜는 안내가 보이고 활동 id로 보낸다', (tester) async {
    await start(tester);
    await openSheet(tester);
    await tester.tap(find.text('12월 31일 (목)'));
    await tester.pumpAndSettle();
    expect(find.text(carryoverAheadNotice('2026-12-31')), findsOneWidget);
    await confirm(tester);
    expect(lastPost(), {'type': 'CARRYOVER', 'targetActivityId': 9});
  });

  testWidgets('서버가 날짜를 거절하면 후보를 다시 받고 시트 안에서 이유를 알린다', (tester) async {
    reject = true;
    await start(tester);
    await openSheet(tester);
    await tester.tap(find.text('1월 8일 (금)'));
    await tester.pumpAndSettle();
    final before = http.count('/carryover-candidates');
    await confirm(tester);
    expect(http.count('/carryover-candidates'), before + 1);
    expect(find.text('이월할 날짜를 골라 주세요'), findsOneWidget);
    expect(find.textContaining('이월할 수 없는 날짜'), findsOneWidget);
    expect(find.text('1월 8일 (금)'), findsNothing, reason: '후보에서 빠졌다');
    expect(find.textContaining('미리 쓰는'), findsNothing);
    expect(
      tester
          .widget<SmashButton>(find.widgetWithText(SmashButton, '이월하기'))
          .onPressed,
      isNull,
    );
    expect(find.text('이월로 응답했어요'), findsNothing);
  });

  testWidgets('미리 이월에 쓴 날의 내 조 카드는 참여 단추가 없는 이유를 보여 준다', (tester) async {
    usedToday = true;
    await start(tester);
    expect(find.bySemanticsLabel(RegExp('^참여, ')), findsNothing);
    expect(find.textContaining('이월해서 쓴 날이에요'), findsOneWidget);
  });
}
