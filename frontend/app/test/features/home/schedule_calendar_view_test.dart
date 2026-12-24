import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/colors.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/calendar_event_model.dart';
import 'package:app/features/home/model/guarantee_period.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/guarantee_revision.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/schedule_calendar_text.dart';
import 'package:app/features/home/widget/home_tab_scope.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/guarantee_fixtures.dart';
import '../../support/screen_pump.dart';

/// 일정 탭의 달력 화면: 요약(서버 값 그대로), 표시(참여, 이월, 타조참, 행사, 투표), 날짜 목록, 상태, 요청 규칙, 행사 관리.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final today = DateTime(2026, 12, 9);
  DateTime d(int y, int m, int day) => DateTime(y, m, day);

  MyParticipation item(
    int id,
    DateTime date,
    ParticipationKind kind, {
    String group = '금 3-5시',
    String slot = '3-5시',
    DateTime? target,
  }) => MyParticipation(
    activityId: id,
    date: date,
    groupLabel: group,
    timeSlotLabel: slot,
    kind: kind,
    carryoverTargetDate: target,
  );

  ParticipationMonth month(
    int guaranteed,
    int participated,
    List<MyParticipation> items, {
    int year = 2026,
    int mon = 12,
  }) => ParticipationMonth(
    items: items,
    periods: [monthPeriod(year, mon, guaranteed, participated)],
    today: DateTime(2026, 12, 9),
  );

  final ordinary = month(4, 2, [
    item(1, d(2026, 12, 4), ParticipationKind.regular),
    item(
      2,
      d(2026, 12, 10),
      ParticipationKind.carryover,
      group: '목 1-3시',
      slot: '1-3시',
      target: d(2026, 12, 11),
    ),
    item(
      3,
      d(2026, 12, 9),
      ParticipationKind.otherGroup,
      group: '수 1-3시',
      slot: '1-3시',
    ),
    item(4, d(2026, 12, 8), ParticipationKind.absent),
    item(5, d(2026, 12, 5), ParticipationKind.freeAttend),
  ]);

  PollInfo poll(
    int id,
    String title,
    String createdAt,
    String? closedAt, {
    bool expired = false,
    bool ended = false,
  }) => galleryPoll(
    id: id,
    title: title,
    createdAt: createdAt,
    closedAt: closedAt,
    expired: expired,
    ended: ended,
  );

  late FakeParticipationNotifier part;
  late FakeCalendarEventsNotifier events;
  late FakePollNotifier pollNotifier;

  Future<void> open(
    WidgetTester tester, {
    UserInfo? user,
    ParticipationState? participation,
    ParticipationMonth? data,
    List<CalendarEvent>? eventList,
    List<PollInfo> polls = const [],
    Size size = const Size(390, 1400),
    double scale = 1.0,
    DateTime? initialMonth,
    DateTime? selected,
    ParticipationMonth Function(DateTime)? monthBuilder,
    Future<void> Function(FakeParticipationNotifier, DateTime, bool)? onLoad,
    bool createResult = true,
    bool deleteResult = true,
    Widget Function(Widget child)? wrap,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget view = ScheduleCalendarView(
      initialMonth: initialMonth,
      initialSelectedDay: selected,
    );
    if (wrap != null) view = wrap(view);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          scheduleClockProvider.overrideWithValue(() => today),
          participationProvider.overrideWith(
            (r) => part = FakeParticipationNotifier(
              initial:
                  participation ??
                  ParticipationState(
                    months: {if (data != null) monthKey(d(2026, 12, 1)): data},
                    today: today,
                  ),
              monthBuilder: monthBuilder,
              onLoad: onLoad,
            ),
          ),
          calendarEventsProvider.overrideWith(
            (r) => events = FakeCalendarEventsNotifier(
              initial: CalendarEventsState(
                months: {monthKey(d(2026, 12, 1)): eventList ?? const []},
              ),
              monthBuilder: (_) => const [],
              createResult: createResult,
              deleteResult: deleteResult,
            ),
          ),
          pollProvider.overrideWith(
            (r) => pollNotifier = FakePollNotifier(PollState(polls: polls)),
          ),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          locale: const Locale('ko', 'KR'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: view),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);

  /// 달력 머리의 달 이름 (요약의 기간 이름과 글자가 같을 수 있다)
  Finder monthTitle(String t) =>
      find.descendant(of: find.byType(SmashCalendar), matching: text(t));
  Finder markerKey(int y, int m, int day, String shape) =>
      find.byKey(ValueKey('marker|$y-$m-$day|$shape'));

  group('요약: 보장 기간별 횟수, 서버 값을 그대로 쓴다', () {
    ParticipationMonth periods(List<PeriodSummary> list) =>
        ParticipationMonth(items: const [], periods: list, today: today);
    Finder card(String start, {required bool now}) =>
        find.byKey(ValueKey('period|$start|${now ? 'now' : 'other'}'));

    testWidgets('기간 이름, 날짜 범위, 횟수, 진행 막대', (tester) async {
      await open(tester, data: ordinary);
      expect(text('12월 1일 ~ 12월 31일'), findsOneWidget);
      expect(text('2/4회 참여'), findsOneWidget);
      expect(text('지금'), findsOneWidget);
      final bar = tester.widget<FractionallySizedBox>(
        find.byType(FractionallySizedBox),
      );
      expect(bar.widthFactor, 0.5);
      expect(find.textContaining('이번 달'), findsNothing);
    });

    for (final (g, n) in [(5, 3), (3, 2), (4, 0), (4, 1), (6, 5)]) {
      testWidgets('분모와 분자는 서버가 준 숫자이다: $n/$g (4로 고정하지 않는다)', (tester) async {
        await open(tester, data: month(g, n, const []));
        expect(text('$n/$g회 참여'), findsOneWidget);
        expect(find.textContaining('모두 채'), findsNothing);
      });
    }

    testWidgets('앱이 목록을 세지 않는다: 항목이 3개여도 요약은 서버의 참여 횟수이다', (tester) async {
      await open(
        tester,
        data: month(4, 1, [
          item(1, d(2026, 12, 4), ParticipationKind.regular),
          item(2, d(2026, 12, 11), ParticipationKind.regular),
          item(3, d(2026, 12, 18), ParticipationKind.regular),
        ]),
      );
      expect(text('1/4회 참여'), findsOneWidget);
    });

    for (final (g, n, line) in [
      (4, 4, '4회를 모두 채웠어요'),
      (4, 5, '4회를 모두 채우고 1회 더 참여했어요'),
      (1, 1, '1회를 모두 채웠어요'),
    ]) {
      testWidgets('채웠으면($n/$g) "$line"와 체크, 가득 찬 막대', (tester) async {
        await open(tester, data: month(g, n, const []));
        expect(text(line), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        final bar = tester.widget<FractionallySizedBox>(
          find.byType(FractionallySizedBox),
        );
        expect(bar.widthFactor, 1.0, reason: '막대는 가득을 넘지 않는다');
      });
    }

    testWidgets('기간이 둘이면 시작일 순서로, 오늘이 든 기간만 크게(막대와 "지금") 보인다', (tester) async {
      await open(
        tester,
        data: periods([
          PeriodSummary(
            period: GuaranteePeriod(
              start: d(2026, 12, 1),
              end: d(2026, 12, 8),
              label: '12월',
            ),
            guaranteedCount: 1,
            participatedCount: 1,
          ),
          roundPeriod(d(2026, 12, 9), d(2027, 1, 15), 5, 2),
        ]),
      );
      final before = card('2026-12-01', now: false);
      final now = card('2026-12-09', now: true);
      expect(before, findsOneWidget);
      expect(now, findsOneWidget);
      expect(tester.getTopLeft(before).dy, lessThan(tester.getTopLeft(now).dy));
      Finder inCard(Finder c, Finder f) => find.descendant(of: c, matching: f);
      expect(inCard(before, text('12월 1일 ~ 12월 8일')), findsOneWidget);
      expect(inCard(now, text('12월 9일 ~ 2027년 1월 15일')), findsOneWidget);
      expect(inCard(now, text('1차 회비')), findsOneWidget);
      expect(inCard(now, find.byType(FractionallySizedBox)), findsOneWidget);
      expect(inCard(before, find.byType(FractionallySizedBox)), findsNothing);
      expect(inCard(now, text('지금')), findsOneWidget);
      expect(inCard(before, text('지금')), findsNothing);
      double size(Finder f) => tester.widget<Text>(f).style!.fontSize!;
      expect(
        size(inCard(now, text('2/5회 참여'))),
        greaterThan(size(inCard(before, text('1회를 모두 채웠어요')))),
      );
    });

    testWidgets('지금 기간은 기기 시계가 아니라 서버의 오늘로 가린다', (tester) async {
      // 기기 시계는 12월 9일, 서버의 오늘은 12월 20일
      final data = periods([
        roundPeriod(d(2026, 12, 1), d(2026, 12, 14), 2, 1, name: '앞 회차'),
        roundPeriod(d(2026, 12, 15), d(2026, 12, 31), 2, 0, name: '뒤 회차'),
      ]);
      await open(
        tester,
        participation: ParticipationState(
          months: {'2026-12': data},
          today: d(2026, 12, 20),
        ),
      );
      expect(card('2026-12-01', now: false), findsOneWidget);
      expect(card('2026-12-15', now: true), findsOneWidget);
      expect(
        tester.widget<SmashCalendar>(find.byType(SmashCalendar)).today,
        d(2026, 12, 20),
      );
    });

    testWidgets('횟수가 모두 0인 기간은 숨긴다', (tester) async {
      await open(
        tester,
        data: periods([
          roundPeriod(d(2026, 12, 1), d(2026, 12, 14), 2, 1, name: '앞 회차'),
          roundPeriod(d(2026, 12, 15), d(2026, 12, 31), 0, 0, name: '빈 회차'),
        ]),
      );
      expect(text('앞 회차'), findsOneWidget);
      expect(text('빈 회차'), findsNothing);
      expect(find.textContaining('0/0'), findsNothing);
    });

    testWidgets('보일 기간이 없으면(방학 등) 안내이다 (진행 막대도 없다)', (tester) async {
      await open(tester, data: month(0, 0, const []));
      expect(text('이번 달에는 채울 정규 활동이 없어요.'), findsOneWidget);
      expect(find.textContaining('조가 정해지면'), findsNothing);
      expect(find.byType(FractionallySizedBox), findsNothing);
    });

    testWidgets('조가 없는 부원은 조가 정해지면 보인다고 알린다', (tester) async {
      await open(
        tester,
        user: UserInfo(id: 5, name: '새부원', role: 'MEMBER', studentNo: '9'),
        data: month(0, 0, const []),
      );
      expect(text('조가 정해지면 채울 활동 횟수가 여기에 보여요.'), findsOneWidget);
    });

    testWidgets('보장 횟수 0인데 참여가 있으면 "1회 참여"만 보인다', (tester) async {
      await open(tester, data: month(0, 1, const []));
      expect(text('1회 참여'), findsOneWidget);
      expect(find.byType(FractionallySizedBox), findsNothing);
    });

    testWidgets('서버 응답에 기간이 없으면 카드를 보이지 않는다', (tester) async {
      await open(tester, data: periods(const []));
      expect(find.textContaining('회 참여'), findsNothing);
      expect(find.textContaining('정규 활동이 없어요'), findsNothing);
      expect(find.byType(SmashCalendar), findsOneWidget);
    });

    testWidgets('실제 시각과 아주 먼 서버의 오늘에서도 그 기간이 "지금"이다', (tester) async {
      await open(
        tester,
        initialMonth: d(2031, 3, 1),
        participation: ParticipationState(
          months: {
            '2031-03': ParticipationMonth(
              items: const [],
              periods: [monthPeriod(2031, 3, 4, 2)],
              today: d(2031, 3, 5),
            ),
          },
          today: d(2031, 3, 5),
        ),
      );
      expect(text('지금'), findsOneWidget);
    });

    testWidgets('다른 달을 보면 그 달의 기간이고 "지금"이 없다. 올해가 아니면 연도가 붙는다', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(5, 4, const [], year: m.year, mon: m.month),
      );
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(text('11월 1일 ~ 11월 30일'), findsOneWidget);
      expect(text('4/5회 참여'), findsOneWidget);
      expect(text('지금'), findsNothing);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(card('2027-01-01', now: false), findsOneWidget);
      expect(text('2027년 1월 1일 ~ 2027년 1월 31일'), findsOneWidget);
    });

    testWidgets('스크린리더: 기간이 한 문장으로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, data: ordinary);
      expect(
        find.bySemanticsLabel('12월, 12월 1일부터 12월 31일까지, 지금 기간, 4회 중 2회 참여'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('서버의 오늘과 갱신 신호', () {
    Future<void> serverToday(FakeParticipationNotifier self, DateTime m) async {
      self.setMonth(m, month(4, 1, const [], year: m.year, mon: m.month));
      self.setToday(d(2027, 1, 2));
    }

    SmashCalendar calendar(WidgetTester tester) =>
        tester.widget<SmashCalendar>(find.byType(SmashCalendar));

    testWidgets('기기 시계가 틀리면 처음 받은 서버의 오늘로 달과 날짜를 맞춘다', (tester) async {
      await open(
        tester,
        participation: const ParticipationState(),
        onLoad: (self, m, r) => serverToday(self, m),
      );
      expect(calendar(tester).month, d(2027, 1, 1));
      expect(calendar(tester).selectedDay, d(2027, 1, 2));
      expect(calendar(tester).today, d(2027, 1, 2));
    });

    testWidgets('이미 달을 옮겼으면 옮긴 달을 그대로 둔다', (tester) async {
      var answer = false;
      await open(
        tester,
        participation: const ParticipationState(),
        onLoad: (self, m, r) async {
          if (answer) return serverToday(self, m);
          self.setMonth(m, month(4, 1, const []));
        },
      );
      answer = true;
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(calendar(tester).month, d(2026, 11, 1));
    });

    testWidgets('회차, 자유활동 기간, 학기가 바뀌었다는 신호를 받으면 보는 달을 새로 받고 다른 달은 버린다', (
      tester,
    ) async {
      await open(tester, data: ordinary);
      part.loadCalls.clear();
      part.keepOnlyCalls.clear();
      ProviderScope.containerOf(
        tester.element(find.byType(ScheduleCalendarView)),
      ).read(guaranteeRevisionProvider.notifier).bump();
      await tester.pumpAndSettle();
      expect(part.loadCalls, [('2026-12', true)]);
      expect(part.keepOnlyCalls, ['2026-12']);
    });
  });

  group('달력 표시: 모양이 다른 표시', () {
    testWidgets('참여는 원, 이월은 마름모, 타조참은 삼각형, 행사는 네모이다', (tester) async {
      await open(
        tester,
        data: ordinary,
        eventList: [CalendarEvent(id: 1, title: '송년회', date: d(2026, 12, 19))],
      );
      expect(markerKey(2026, 12, 4, 'circle'), findsOneWidget);
      expect(markerKey(2026, 12, 10, 'diamond'), findsOneWidget);
      expect(markerKey(2026, 12, 9, 'triangle'), findsOneWidget);
      expect(markerKey(2026, 12, 19, 'square'), findsOneWidget);
    });

    testWidgets('이월은 내가 실제로 간 날(activityDate)에 찍고 대신한 날에는 찍지 않는다', (
      tester,
    ) async {
      await open(tester, data: ordinary);
      expect(markerKey(2026, 12, 10, 'diamond'), findsOneWidget);
      expect(markerKey(2026, 12, 11, 'diamond'), findsNothing);
      expect(markerKey(2026, 12, 11, 'circle'), findsNothing);
    });

    testWidgets('불참과 자유활동 참석한 날에는 아무 표시도 없다', (tester) async {
      await open(tester, data: ordinary);
      for (final shape in ['circle', 'diamond', 'triangle', 'square']) {
        expect(
          markerKey(2026, 12, 8, shape),
          findsNothing,
          reason: '불참 $shape',
        );
        expect(
          markerKey(2026, 12, 5, shape),
          findsNothing,
          reason: '자유활동 $shape',
        );
      }
    });

    testWidgets('한 날에 참여와 타조참이 같이 있으면 표시가 둘 다 찍힌다', (tester) async {
      await open(
        tester,
        data: month(4, 1, [
          item(1, d(2026, 12, 4), ParticipationKind.regular),
          item(
            2,
            d(2026, 12, 4),
            ParticipationKind.otherGroup,
            group: '수 1-3시',
            slot: '1-3시',
          ),
        ]),
      );
      expect(markerKey(2026, 12, 4, 'circle'), findsOneWidget);
      expect(markerKey(2026, 12, 4, 'triangle'), findsOneWidget);
    });

    testWidgets('투표는 기존 띠(기간 띠)로 보인다', (tester) async {
      await open(
        tester,
        data: ordinary,
        polls: [poll(1, 'MT 날짜', '2026-12-07T10:00:00', '2026-12-14T14:00:00')],
      );
      expect(
        find.byKey(const ValueKey('period-band|2026-12-7|lane0')),
        findsOneWidget,
        reason: '12월 7일에서 시작하는 띠',
      );
    });

    testWidgets('투표 띠 색은 투표 번호로 정해져 투표가 늘어도 색이 바뀌지 않는다', (tester) async {
      await open(
        tester,
        data: ordinary,
        polls: [poll(2, 'A', '2026-12-07T10:00:00', '2026-12-08T10:00:00')],
      );
      final band = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('period-band|2026-12-7|lane0')),
      );
      expect(
        (band.decoration as BoxDecoration).color,
        SmashColors.pollBand(2 % SmashColors.pollBandColors.length),
      );
    });

    testWidgets('범례: 참여, 이월, 타조참, 행사, 투표 기간과 "오늘" 버튼', (tester) async {
      await open(tester, data: ordinary);
      for (final label in ['참여', '이월', '타조참', '행사', '투표 기간']) {
        expect(text(label), findsOneWidget, reason: label);
      }
      expect(find.widgetWithText(SmashButton, '오늘'), findsOneWidget);
    });

    testWidgets('참여 표시에 투표의 청록이나 성공 초록을 쓰지 않는다', (tester) async {
      for (final marker in [
        ScheduleMarks.regular,
        ScheduleMarks.carryover,
        ScheduleMarks.otherGroup,
      ]) {
        expect(marker.color, isNot(SmashColors.poll));
        expect(marker.color, isNot(SmashColors.success));
        expect(marker.color, isNot(SmashColors.pollBar));
      }
    });

    testWidgets('날짜 칸 읽기: 날짜, 오늘, 표시, 투표 순서', (tester) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        data: ordinary,
        polls: [poll(1, 'MT 날짜', '2026-12-07T10:00:00', '2026-12-14T14:00:00')],
      );
      expect(
        find.bySemanticsLabel(RegExp(r"^12월 9일 수요일, 오늘, 타조참, 투표 'MT 날짜' 진행 중")),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^12월 10일 목요일, 이월')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp(r'^12월 4일 금요일, 참여')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^12월 15일 화요일$')), findsOneWidget);
      handle.dispose();
    });
  });

  group('날짜 선택과 목록', () {
    testWidgets('처음에는 오늘이 선택되어 그날의 목록이 보인다', (tester) async {
      await open(tester, data: ordinary);
      expect(text('12월 9일 수요일'), findsOneWidget);
      expect(text('수 1-3시'), findsOneWidget);
      expect(text('1-3시 · 타조참'), findsOneWidget);
    });

    testWidgets('참여한 날: 조 이름과 시간대와 "참여"가 글자로 보인다', (tester) async {
      await open(tester, data: ordinary);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 4일')));
      await tester.pumpAndSettle();
      expect(text('12월 4일 금요일'), findsOneWidget);
      expect(text('금 3-5시'), findsOneWidget);
      expect(text('3-5시 · 참여'), findsOneWidget);
    });

    testWidgets('이월한 날: "N일 활동을 대신했어요"로 대신한 날을 설명한다', (tester) async {
      await open(tester, data: ordinary);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 10일')));
      await tester.pumpAndSettle();
      expect(text('목 1-3시'), findsOneWidget);
      expect(text('1-3시 · 이월 · 12월 11일 활동을 대신했어요'), findsOneWidget);
    });

    testWidgets('대신한 날(12월 11일)을 누르면 이월 기록이 없다', (tester) async {
      await open(tester, data: ordinary);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 11일')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('participation-row|2')),
        findsNothing,
        reason: '대신한 날에는 기록이 없다',
      );
      expect(text('이 날은 일정이 없어요'), findsOneWidget);
    });

    testWidgets('불참과 자유활동 참석한 날을 눌러도 목록에 나오지 않는다', (tester) async {
      await open(tester, data: ordinary);
      for (final day in [8, 5]) {
        await tester.tap(find.bySemanticsLabel(RegExp('^12월 $day일')));
        await tester.pumpAndSettle();
        expect(text('이 날은 일정이 없어요'), findsOneWidget, reason: '$day일');
        expect(find.textContaining('불참'), findsNothing);
        expect(find.textContaining('자유활동'), findsNothing);
      }
    });

    testWidgets('투표와 행사가 있는 날: 제목, 상태 배지, 행사 제목과 메모', (tester) async {
      await open(
        tester,
        data: ordinary,
        eventList: [
          CalendarEvent(
            id: 1,
            title: '송년회',
            date: d(2026, 12, 12),
            memo: '저녁 6시',
          ),
        ],
        polls: [
          poll(1, 'MT 날짜', '2026-12-07T10:00:00', '2026-12-14T14:00:00'),
          poll(
            2,
            '지난 투표',
            '2026-12-01T10:00:00',
            '2026-12-12T14:00:00',
            expired: true,
          ),
          poll(
            3,
            '종료한 투표',
            '2026-12-10T10:00:00',
            '2026-12-13T14:00:00',
            ended: true,
          ),
        ],
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 12일')));
      await tester.pumpAndSettle();
      Finder inRow(String key, String t) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.text(t),
      );
      expect(inRow('poll-row|1', 'MT 날짜'), findsOneWidget);
      expect(inRow('poll-row|2', '지난 투표'), findsOneWidget);
      expect(inRow('poll-row|3', '종료한 투표'), findsOneWidget);
      expect(inRow('event-row|1', '송년회'), findsOneWidget);
      expect(inRow('event-row|1', '저녁 6시'), findsOneWidget);
      expect(inRow('poll-row|1', '진행 중'), findsOneWidget);
      expect(inRow('poll-row|2', '마감'), findsOneWidget);
      expect(inRow('poll-row|3', '종료'), findsOneWidget);
    });

    testWidgets('마감 시각이 없는 투표는 만든 날에만 걸린다', (tester) async {
      await open(
        tester,
        data: ordinary,
        polls: [poll(1, '마감 없음', '2026-12-07T10:00:00', null)],
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 7일')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('poll-row|1')), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 8일')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('poll-row|1')), findsNothing);
    });

    testWidgets('아무것도 없는 날은 "이 날은 일정이 없어요"', (tester) async {
      await open(tester, data: ordinary);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 22일')));
      await tester.pumpAndSettle();
      expect(text('12월 22일 화요일'), findsOneWidget);
      expect(text('이 날은 일정이 없어요'), findsOneWidget);
    });

    testWidgets('선택한 날은 선택 상태로 읽히고 모양(채운 원)도 다르다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, data: ordinary);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 22일')));
      await tester.pumpAndSettle();
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^12월 22일')).first,
      );
      expect(node.flagsCollection.isSelected.name, 'isTrue');
      handle.dispose();
    });

    testWidgets('투표 항목을 누르면 투표 상세가 열리고 돌아오면 목록을 다시 받는다', (tester) async {
      await open(
        tester,
        data: ordinary,
        polls: [poll(1, 'MT 날짜', '2026-12-09T10:00:00', '2026-12-14T14:00:00')],
      );
      final before = pollNotifier.listLoadCalls.length;
      await tester.tap(find.byKey(const ValueKey('poll-row|1')));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsNothing);
      expect(find.byType(ScheduleCalendarView), findsOneWidget);
      expect(pollNotifier.listLoadCalls.length, before + 1);
      expect(text('12월 9일 수요일'), findsOneWidget, reason: '고른 날이 그대로이다');
    });
  });

  group('월 이동', () {
    testWidgets('제목, 이전/다음 달 아이콘 버튼, "오늘" 버튼', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(4, 0, const [], year: m.year, mon: m.month),
      );
      expect(monthTitle('2026년 12월'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(monthTitle('2027년 1월'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(monthTitle('2026년 11월'), findsOneWidget);
    });

    testWidgets('가로로 밀어도 달이 넘어간다', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(4, 0, const [], year: m.year, mon: m.month),
      );
      await tester.fling(
        find.byType(SmashCalendar),
        const Offset(-300, 0),
        1500,
      );
      await tester.pumpAndSettle();
      expect(monthTitle('2027년 1월'), findsOneWidget);
    });

    testWidgets('달을 넘기면 그 달 한 번만 요청하고 고른 날이 풀린다', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(4, 0, const [], year: m.year, mon: m.month),
      );
      expect(part.loadCalls, [('2026-12', false)]);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(part.loadCalls.last, ('2027-01', false));
      expect(part.loadCalls, hasLength(2));
      expect(events.loadCalls.last, ('2027-01', false));
      expect(text('날짜를 누르면 그날의 일정을 볼 수 있어요'), findsOneWidget);
      expect(find.textContaining('이 날은 일정이 없어요'), findsNothing);
    });

    testWidgets('"오늘"을 누르면 오늘이 있는 달로 돌아와 오늘이 선택된다', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(4, 0, const [], year: m.year, mon: m.month),
      );
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(monthTitle('2027년 2월'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '오늘'));
      await tester.pumpAndSettle();
      expect(monthTitle('2026년 12월'), findsOneWidget);
      expect(text('12월 9일 수요일'), findsOneWidget);
      expect(text('2/4회 참여'), findsOneWidget);
    });

    testWidgets('오늘이 있는 달로 돌아오면 오늘이 다시 선택된다', (tester) async {
      await open(
        tester,
        data: ordinary,
        monthBuilder: (m) => month(4, 0, const [], year: m.year, mon: m.month),
      );
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(text('12월 9일 수요일'), findsOneWidget);
    });

    testWidgets('스크린리더: 이전, 다음 달 버튼이 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, data: ordinary);
      expect(find.bySemanticsLabel('이전 달'), findsOneWidget);
      expect(find.bySemanticsLabel('다음 달'), findsOneWidget);
      expect(find.bySemanticsLabel('오늘로 돌아가기'), findsOneWidget);
      handle.dispose();
    });
  });

  group('상태', () {
    testWidgets('처음 불러오는 중: 요약 자리 표시가 보이고 기록 문구는 없다', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            authProvider.overrideWith(
              (r) => FakeAuthNotifier(
                initial: AuthState(user: galleryMemberWithGroup),
              ),
            ),
            scheduleClockProvider.overrideWithValue(() => today),
            participationProvider.overrideWith(
              (r) => FakeParticipationNotifier(
                initial: ParticipationState(loading: {'2026-12'}),
                onLoad: (self, m, r) async {},
              ),
            ),
            calendarEventsProvider.overrideWith(
              (r) => FakeCalendarEventsNotifier(monthBuilder: (_) => const []),
            ),
            pollProvider.overrideWith((r) => FakePollNotifier()),
          ],
          child: MaterialApp(
            theme: SmashTheme.light(),
            locale: const Locale('ko', 'KR'),
            home: const Scaffold(body: ScheduleCalendarView()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(SmashSkeleton), findsWidgets);
      expect(find.textContaining('회 참여'), findsNothing);
      expect(find.textContaining('참여 기록이 없어요'), findsNothing);
      expect(find.byType(SmashCalendar), findsOneWidget);
    });

    testWidgets('불러오기 실패: 안내와 다시 시도, 누르면 새로 받는다', (tester) async {
      await open(
        tester,
        participation: ParticipationState(
          errors: {
            '2026-12': DioException(
              requestOptions: RequestOptions(path: '/me/participations'),
              type: DioExceptionType.connectionError,
            ),
          },
        ),
        onLoad: (self, m, r) async {},
      );
      expect(text('참여 기록을 불러오지 못했어요'), findsOneWidget);
      expect(text('인터넷에 연결되지 않았어요. 연결을 확인해 주세요.'), findsOneWidget);
      expect(find.textContaining('회 참여'), findsNothing);
      part.loadCalls.clear();
      await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
      await tester.pumpAndSettle();
      expect(part.loadCalls, [('2026-12', true)]);
      expect(find.byType(SmashCalendar), findsOneWidget, reason: '달력은 그대로 보인다');
    });

    testWidgets('실패 문구는 서버 응답의 종류에 따라 앱의 문구이다 (서버 문구를 그대로 보이지 않는다)', (
      tester,
    ) async {
      await open(
        tester,
        participation: ParticipationState(
          errors: {
            '2026-12': DioException(
              requestOptions: RequestOptions(path: '/me/participations'),
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: RequestOptions(path: '/me/participations'),
                statusCode: 500,
                data: {
                  'success': false,
                  'error': {
                    'code': 'SERVER_ERROR',
                    'message': 'Exception at line 3',
                  },
                },
              ),
            ),
          },
        ),
        onLoad: (self, m, r) async {},
      );
      expect(find.textContaining('Exception'), findsNothing);
      expect(text('서버에 문제가 생겼어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('행사나 투표 불러오기가 실패하면 달력 위에 안내가 보인다', (tester) async {
      await open(tester, data: ordinary);
      pollNotifier.setState(
        const PollState(errorMessage: '투표 목록을 불러오지 못했습니다.'),
      );
      await tester.pumpAndSettle();
      expect(text('행사나 투표 일정을 불러오지 못했어요. 아래로 당겨서 다시 불러와 주세요.'), findsOneWidget);
    });

    testWidgets('당겨서 새로고침: 보는 달을 다시 받고 다른 달 캐시는 버린다', (tester) async {
      await open(tester, data: ordinary);
      part.loadCalls.clear();
      events.loadCalls.clear();
      final listBefore = pollNotifier.listLoadCalls.length;
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(part.keepOnlyCalls, ['2026-12']);
      expect(part.loadCalls, [('2026-12', true)]);
      expect(events.loadCalls, [('2026-12', true)]);
      expect(pollNotifier.listLoadCalls.length, listBefore + 1);
    });

    testWidgets('앱이 다시 앞으로 돌아오면 서버 값으로 다시 받는다', (tester) async {
      await open(tester, data: ordinary);
      part.loadCalls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(part.loadCalls, [('2026-12', true)]);
    });

    testWidgets('탭이 가려져 있는 동안 앱이 돌아와도 받지 않고, 탭이 다시 보이면 받는다', (tester) async {
      late void Function(bool) setActive;
      await open(
        tester,
        data: ordinary,
        wrap: (child) => StatefulBuilder(
          builder: (context, setState) {
            setActive = (v) => setState(() => _active = v);
            return HomeTabScope(active: _active, child: child);
          },
        ),
      );
      part.loadCalls.clear();
      setActive(false);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(part.loadCalls, isEmpty, reason: '보이지 않는 탭은 받지 않는다');
      setActive(true);
      await tester.pumpAndSettle();
      expect(part.loadCalls, [('2026-12', true)]);
      expect(tester.takeException(), isNull);
    });
  });

  group('행사 관리 (임원)', () {
    testWidgets('부원에게는 행사 추가와 삭제가 보이지 않는다', (tester) async {
      await open(
        tester,
        data: ordinary,
        eventList: [CalendarEvent(id: 1, title: '송년회', date: d(2026, 12, 9))],
      );
      expect(find.textContaining('행사 추가'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(text('송년회'), findsOneWidget);
    });

    testWidgets('임원: 고른 날에 행사를 추가한다 (제목은 꼭, 메모는 선택)', (tester) async {
      await open(tester, data: ordinary, user: galleryAdminWithGroup);
      await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
      await tester.pumpAndSettle();
      expect(text('12월 9일 수요일 행사 추가'), findsOneWidget);

      await tester.tap(find.widgetWithText(SmashButton, '추가'));
      await tester.pumpAndSettle();
      expect(text('제목을 입력해 주세요.'), findsOneWidget);
      expect(events.createCalls, isEmpty);

      await tester.enterText(find.byType(TextField).at(0), '  자체대회  ');
      await tester.pump();
      expect(text('제목을 입력해 주세요.'), findsNothing);
      await tester.tap(find.widgetWithText(SmashButton, '추가'));
      await tester.pumpAndSettle();
      expect(events.createCalls, [('자체대회', d(2026, 12, 9), null)]);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(text('자체대회'), findsOneWidget, reason: '목록에 새 행사가 보인다');
    });

    testWidgets('행사 추가에 메모를 쓰면 함께 보낸다', (tester) async {
      await open(tester, data: ordinary, user: galleryAdminWithGroup);
      await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'MT');
      await tester.enterText(find.byType(TextField).at(1), '1박 2일');
      await tester.tap(find.widgetWithText(SmashButton, '추가'));
      await tester.pumpAndSettle();
      expect(events.createCalls, [('MT', d(2026, 12, 9), '1박 2일')]);
    });

    testWidgets('행사 추가가 실패하면 시트가 남고 안에서 알린다', (tester) async {
      await open(
        tester,
        data: ordinary,
        user: galleryAdminWithGroup,
        createResult: false,
      );
      await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'MT');
      await tester.tap(find.widgetWithText(SmashButton, '추가'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('행사를 추가하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('취소하면 닫히고 아무것도 보내지 않는다', (tester) async {
      await open(tester, data: ordinary, user: galleryAdminWithGroup);
      await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(events.createCalls, isEmpty);
    });

    testWidgets('임원: 행사를 삭제하려면 확인을 거친다', (tester) async {
      await open(
        tester,
        data: ordinary,
        user: galleryAdminWithGroup,
        eventList: [CalendarEvent(id: 7, title: '송년회', date: d(2026, 12, 9))],
      );
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(text('행사 삭제'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(events.deleteCalls, isEmpty);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '삭제'));
      await tester.pumpAndSettle();
      expect(events.deleteCalls, [7]);
      expect(text('송년회'), findsNothing);
    });

    testWidgets('행사 삭제가 실패하면 알린다', (tester) async {
      await open(
        tester,
        data: ordinary,
        user: galleryAdminWithGroup,
        eventList: [CalendarEvent(id: 7, title: '송년회', date: d(2026, 12, 9))],
        deleteResult: false,
      );
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '삭제'));
      await tester.pumpAndSettle();
      expect(text('행사를 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(text('송년회'), findsOneWidget);
    });
  });

  group('글자 크기', () {
    testWidgets('달력 격자는 글자를 1.3배까지만 키우고 요약과 목록은 2.0배를 그대로 따른다', (tester) async {
      await open(tester, data: ordinary, scale: 2.0);
      final grid = MediaQuery.textScalerOf(
        tester.element(find.byType(SmashCalendar)),
      );
      expect(grid.scale(10), closeTo(13, 0.01));
      final summary = MediaQuery.textScalerOf(
        tester.element(find.text('2/4회 참여')),
      );
      expect(summary.scale(10), 20);
      final list = MediaQuery.textScalerOf(tester.element(find.text('수 1-3시')));
      expect(list.scale(10), 20);
    });

    testWidgets('글자 1.0배에서는 격자도 그대로이다', (tester) async {
      await open(tester, data: ordinary);
      final grid = MediaQuery.textScalerOf(
        tester.element(find.byType(SmashCalendar)),
      );
      expect(grid.scale(10), 10);
    });

    testWidgets('날짜 칸의 터치 영역은 48 이상이고 칸 너비는 폭 320에서도 44 이상이다', (tester) async {
      await open(
        tester,
        data: ordinary,
        size: const Size(320, 1400),
        scale: 2.0,
      );
      final cell = tester.getRect(find.bySemanticsLabel(RegExp(r'^12월 4일')));
      expect(cell.height, greaterThanOrEqualTo(48));
      expect(cell.width, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });
  });
}

bool _active = true;
