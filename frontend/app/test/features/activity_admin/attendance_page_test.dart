import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/activity_admin/attendance_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/guarantee_revision.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_attendance_server.dart';
import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import '../../support/chip_row_checks.dart';

/// 출석 현황 화면: 실제 routerProvider로 운영 탭에서 들어가 진짜 상태와 가짜 서버로 본다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeAttendanceServer server;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    server = FakeAttendanceServer();
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(server.handle);
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Finder text(String t) => find.text(t);

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: FakeAuthNotifier.fakeAdmin),
            ),
          ),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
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
    final tile = find.widgetWithText(SmashMenuTile, '출석 현황');
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(AttendanceStatusPage), findsOneWidget);
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  testWidgets('진행 중인 기간: 이름과 날짜 범위, 남은 횟수만 있고 "미달"과 빨간 표시가 없다', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(text('겨울 1차 회비'), findsOneWidget);
    expect(text('12월 7일 ~ 2027년 1월 15일'), findsOneWidget);
    expect(text('지금 진행 중인 기간'), findsOneWidget);
    expect(text('충족 0 / 보장 3'), findsOneWidget);
    expect(text('남은 3회'), findsOneWidget);
    expect(text('남은 횟수가 있는 부원 3명'), findsOneWidget);
    void noShortfall() {
      expect(find.textContaining('미달'), findsNothing);
      expect(
        tester
            .widgetList<SmashBadge>(find.byType(SmashBadge))
            .where(
              (b) =>
                  b.tone == SmashBadgeTone.danger ||
                  b.tone == SmashBadgeTone.warning,
            ),
        isEmpty,
      );
    }

    noShortfall();
    double top(String name) => tester.getTopLeft(text(name)).dy;
    expect(top('하하'), lessThan(top('가가')));
    expect(top('가가'), lessThan(top('나나')));
    expect(top('나나'), lessThan(top('다다')));
    expect(find.bySemanticsLabel('하하, 보장 3회 중 0회 충족, 남은 3회'), findsOneWidget);
    await tester.tap(text('남은 횟수'));
    await tester.pumpAndSettle();
    expect(text('남은 횟수가 있는 부원 3명'), findsOneWidget);
    noShortfall();
    handle.dispose();
  });

  testWidgets('조가 많으면 한 줄로 놓이고, 밀어서 마지막 조를 고르면 그 조를 받고 칩이 보인다', (tester) async {
    server.groups = [
      for (final (i, day) in ['월', '화', '수', '목', '금'].indexed)
        for (final (j, time) in ['1-3시', '3-5시'].indexed)
          {
            'id': i * 2 + j + 1,
            'label': '$day $time',
            'dayOfWeek': const ['MON', 'TUE', 'WED', 'THU', 'FRI'][i],
            'timeSlot': 'S${j + 1}',
          },
    ];
    await open(tester);
    final chips = find.byType(SmashChip);
    expect(chips, findsNWidgets(10));
    expect({
      for (final e in chips.evaluate())
        tester.getRect(find.byWidget(e.widget)).top,
    }, hasLength(1));
    expect(find.byKey(SmashChipRow.moreAfterKey), findsOneWidget);
    await tester.drag(chips.first, const Offset(-3000, 0));
    await tester.pumpAndSettle();
    server.calls.clear();
    await tester.tap(find.widgetWithText(SmashChip, '금 3-5시'));
    await tester.pumpAndSettle();
    expect(server.calls.single, contains('groupId: 10'));
    expect(
      tester
          .widgetList<SmashChip>(chips)
          .where((c) => c.selected)
          .map((c) => c.label),
      ['금 3-5시'],
    );
    expect(expectChipRowsFit(tester, 390), 1);
  });

  testWidgets('이전 기간으로 가면 끝난 기간이라 미달을 표시하고, 다음으로 돌아온다', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    SmashIconButton next() => tester.widget<SmashIconButton>(
      find.widgetWithIcon(SmashIconButton, Icons.chevron_right),
    );
    expect(next().onPressed, isNull, reason: '오늘이 든 기간이 마지막이다');
    await tapLabel(tester, '이전 기간');
    expect(text('12월 1일 ~ 12월 6일'), findsOneWidget);
    expect(text('끝난 기간'), findsOneWidget);
    expect(text('남은 횟수'), findsNothing, reason: '끝난 기간의 탭 이름은 미달이다');
    expect(text('미달 3명'), findsOneWidget);
    expect(
      find.widgetWithText(SmashBadge, '미달'),
      findsNWidgets(3),
      reason: '다 채운 부원에게는 없다',
    );
    expect(find.widgetWithText(SmashBadge, '충족'), findsOneWidget);
    expect(
      find.bySemanticsLabel('하하, 보장 3회 중 0회 충족, 남은 3회, 미달'),
      findsOneWidget,
    );
    expect(next().onPressed, isNotNull);
    await tapLabel(tester, '다음 기간');
    expect(text('겨울 1차 회비'), findsOneWidget);
    expect(find.textContaining('미달'), findsNothing);
    handle.dispose();
  });

  testWidgets('넘기는 동안 보던 내용이 그대로이고, 빨리 오면 흐려지지도 않는다', (tester) async {
    await open(tester);
    final gate = server.hold('/admin/attendance', '2026-12-06');
    await tester.tap(find.widgetWithIcon(SmashIconButton, Icons.chevron_left));
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byType(AnimatedOpacity),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(text('겨울 1차 회비'), findsOneWidget);
      expect(text('하하'), findsOneWidget);
      expect(find.byType(SmashSkeleton), findsNothing);
      expect(opacity(), 1);
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(opacity(), 0.5, reason: '오래 걸리면 흐려져서 받는 중임을 알린다');
    gate.complete();
    await tester.pumpAndSettle();
    expect(text('12월 1일 ~ 12월 6일'), findsOneWidget);
    expect(opacity(), 1);
  });

  testWidgets('옮기지 못하면 보던 기간에 남고 알린다', (tester) async {
    await open(tester);
    server
      ..failing = {'/admin/attendance'}
      ..shortfallNames = {};
    await tester.tap(find.widgetWithIcon(SmashIconButton, Icons.chevron_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(text('기간을 옮기지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(text('겨울 1차 회비'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('회차가 바뀌었다는 신호를 받으면 보던 날짜로 다시 받는다', (tester) async {
    await open(tester);
    server.roundName = '이름 바꾼 회비';
    ProviderScope.containerOf(
      tester.element(find.byType(AttendanceStatusPage)),
    ).read(guaranteeRevisionProvider.notifier).bump();
    await tester.pumpAndSettle();
    expect(text('이름 바꾼 회비'), findsOneWidget);
  });

  testWidgets('끝난 기간에 미달이 없으면 없다고 알린다', (tester) async {
    server.shortfallNames = {};
    await open(tester);
    await tester.tap(text('남은 횟수'));
    await tester.pumpAndSettle();
    expect(text('남은 횟수가 있는 부원이 없어요'), findsOneWidget);
    await tester.tap(find.widgetWithIcon(SmashIconButton, Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(text('미달 부원이 없어요'), findsOneWidget);
  });
}
