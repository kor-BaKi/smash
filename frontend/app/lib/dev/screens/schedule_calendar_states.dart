import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/calendar_event_model.dart';
import '../../features/home/model/guarantee_period.dart';
import '../../features/home/model/participation_model.dart';
import '../../features/home/model/poll_model.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/page/schedule_calendar_view.dart';
import '../../features/home/page/schedule_event_sheet.dart';
import '../../features/home/page/schedule_tab.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/calendar_events_provider.dart';
import '../../features/home/provider/participation_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import '../../core/theme/app_theme.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'fake_schedule.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

/// 갤러리의 "오늘": 2026년 12월 9일 수요일 (서버의 오늘과 기기 시계를 같은 날로 고정한다)
final _galleryToday = DateTime(2026, 12, 9);

class _Preset {
  const _Preset({this.month, this.selected, this.eventSheet});

  final DateTime? month;
  final DateTime? selected;
  final ScheduleEventSheetPreset? eventSheet;
}

final _presetProvider = Provider<_Preset>((ref) => const _Preset());

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

MyParticipation _item(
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

ParticipationMonth _month(
  int guaranteed,
  int participated,
  List<MyParticipation> items, {
  int year = 2026,
  int month = 12,
}) => ParticipationMonth(
  items: items,
  periods: [
    _period(
      DateTime(year, month, 1),
      DateTime(year, month + 1, 0),
      '$month월',
      guaranteed,
      participated,
    ),
  ],
  today: _galleryToday,
);

PeriodSummary _period(
  DateTime start,
  DateTime end,
  String label,
  int guaranteed,
  int participated, {
  bool round = false,
}) => PeriodSummary(
  period: GuaranteePeriod(
    start: start,
    end: end,
    label: label,
    isRound: round,
    roundId: round ? 1 : null,
  ),
  guaranteedCount: guaranteed,
  participatedCount: participated,
);

/// 12월에 회차가 끼어 기간이 둘로 갈린 달
ParticipationMonth _split({bool firstBlank = false}) => ParticipationMonth(
  items: _ordinary().items,
  periods: [
    _period(
      _d(2026, 12, 1),
      _d(2026, 12, 6),
      '12월',
      firstBlank ? 0 : 1,
      firstBlank ? 0 : 1,
    ),
    _period(_d(2026, 12, 7), _d(2027, 1, 15), '겨울 1차 회비', 5, 1, round: true),
  ],
  today: _galleryToday,
);

/// 평범한 12월 (금 3-5시 조, 보장 4회): 참여 1, 이월 1(12월 10일에 가서 11일을 대신함), 타조참 1
ParticipationMonth _ordinary() => _month(4, 2, [
  _item(1, _d(2026, 12, 4), ParticipationKind.regular),
  _item(
    2,
    _d(2026, 12, 10),
    ParticipationKind.carryover,
    group: '목 1-3시',
    slot: '1-3시',
    target: _d(2026, 12, 11),
  ),
  _item(
    3,
    _d(2026, 12, 9),
    ParticipationKind.otherGroup,
    group: '수 1-3시',
    slot: '1-3시',
  ),
  // 달력에 보이지 않는 종류 (받아도 표시하지 않는다)
  _item(4, _d(2026, 12, 8), ParticipationKind.absent),
  _item(5, _d(2026, 12, 5), ParticipationKind.freeAttend),
]);

ParticipationMonth _complete() => _month(4, 4, [
  _item(1, _d(2026, 12, 4), ParticipationKind.regular),
  _item(6, _d(2026, 12, 11), ParticipationKind.regular),
  _item(
    2,
    _d(2026, 12, 10),
    ParticipationKind.carryover,
    group: '목 1-3시',
    slot: '1-3시',
    target: _d(2026, 12, 18),
  ),
  _item(7, _d(2026, 12, 25), ParticipationKind.regular),
]);

/// 12월 9일 활동에 18일을 미리 이월했다 (18일의 활동은 아직 만들어지지 않았다)
ParticipationMonth _usedAhead() {
  final item = _item(
    8,
    _d(2026, 12, 9),
    ParticipationKind.carryover,
    group: '수 1-3시',
    slot: '1-3시',
    target: _d(2026, 12, 18),
  );
  final base = _month(4, 2, [item]);
  return ParticipationMonth(
    items: base.items,
    periods: base.periods,
    usedAhead: [item],
    today: base.today,
  );
}

ParticipationMonth _empty(int guaranteed) => _month(guaranteed, 0, const []);

List<CalendarEvent> _events() => [
  CalendarEvent(
    id: 1,
    title: '송년회',
    date: _d(2026, 12, 19),
    memo: '저녁 6시, 학교 앞 식당',
  ),
  CalendarEvent(id: 2, title: '자체대회', date: _d(2026, 12, 12)),
  CalendarEvent(
    id: 3,
    title: '뒤풀이 장소 투표 마감일',
    date: _d(2026, 12, 10),
    memo: '투표가 있는 날과 겹쳐요',
  ),
];

List<PollInfo> _polls() => [
  galleryPoll(
    id: 1,
    title: 'MT 날짜 정하기',
    createdAt: '2026-12-07T10:00:00',
    closedAt: '2026-12-14T14:00:00',
  ),
  galleryPoll(
    id: 2,
    title: '뒤풀이 장소',
    createdAt: '2026-12-09T09:00:00',
    closedAt: '2026-12-10T21:00:00',
    voted: 0,
  ),
  galleryPoll(
    id: 3,
    title: '지난 모임 장소',
    createdAt: '2026-11-25T09:00:00',
    closedAt: '2026-12-03T21:00:00',
    expired: true,
  ),
  galleryPoll(
    id: 4,
    title: '임원이 종료한 투표',
    createdAt: '2026-12-01T09:00:00',
    closedAt: '2026-12-02T21:00:00',
    ended: true,
  ),
];

List<Override> _overrides({
  UserInfo? user,
  ParticipationState participation = const ParticipationState(),
  ParticipationMonth Function(DateTime month)? monthBuilder,
  List<CalendarEvent>? events,
  List<PollInfo>? polls,
  _Preset preset = const _Preset(),
  Future<void> Function(FakeParticipationNotifier, DateTime, bool)? onLoad,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(
      initial: AuthState(user: user ?? galleryMemberWithGroup),
    ),
  ),
  scheduleClockProvider.overrideWithValue(() => _galleryToday),
  _presetProvider.overrideWithValue(preset),
  participationProvider.overrideWith(
    (ref) => FakeParticipationNotifier(
      initial: participation,
      monthBuilder: monthBuilder,
      onLoad: onLoad,
    ),
  ),
  calendarEventsProvider.overrideWith(
    (ref) => FakeCalendarEventsNotifier(
      initial: CalendarEventsState(
        months: {monthKey(_d(2026, 12, 1)): events ?? _events()},
      ),
      monthBuilder: (_) => const [],
    ),
  ),
  pollProvider.overrideWith(
    (ref) => FakePollNotifier(PollState(polls: polls ?? _polls())),
  ),
  // 일정 탭 밖의 탭이 서버 없이 뜨도록
  activityProvider.overrideWith((ref) => FakeActivityNotifier()),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(),
  ),
];

ParticipationState _loaded(ParticipationMonth data, [DateTime? month]) =>
    ParticipationState(
      months: {monthKey(month ?? _d(2026, 12, 1)): data},
      today: _galleryToday,
    );

Widget _scheduleTab(BuildContext context, HomeTab tab, UserInfo user) {
  final preset = ProviderScope.containerOf(context).read(_presetProvider);
  return switch (tab) {
    HomeTab.schedule => ScheduleTab(
      calendarBuilder: (_) => ScheduleCalendarView(
        initialMonth: preset.month,
        initialSelectedDay: preset.selected,
        initialEventSheet: preset.eventSheet,
      ),
    ),
    _ => const SizedBox.shrink(),
  };
}

/// 달 이동을 눌러 볼 때 채우는 달: 보장 4회, 참여 없음
ParticipationMonth _browse(DateTime month) =>
    _month(4, 0, const [], year: month.year, month: month.month);

final scheduleCalendarScreenEntry = ScreenEntry(
  name: '일정 탭 달력 (S5)',
  description:
      '일정 탭의 달력 쪽. 위에 보장 기간별 이름, 날짜 범위, 참여 횟수(오늘이 든 기간은 크게, 진행 막대 포함), 달력(내가 참여한 날은 채운 원, 이월은 마름모, 타조참은 삼각형, 행사는 네모, 투표는 기간 띠), 범례와 "오늘" 버튼, 고른 날의 목록(내 참여 기록, 투표, 행사)이 있다. 달은 이전, 다음 버튼과 가로로 밀어서 옮긴다. 오늘은 2026년 12월 9일이다',
  path: '/home',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: HomePage(initialTab: HomeTab.schedule, tabBuilder: _scheduleTab),
  ),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '평범한 달 (2/4회, 오늘 고름: 타조참 있는 날)',
      overrides: _overrides(participation: _loaded(_ordinary())),
    ),
    ScreenState(
      '날짜 선택: 참여가 있는 날 (12월 4일)',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 4)),
      ),
    ),
    ScreenState(
      '날짜 선택: 이월한 날 (12월 10일, 투표 마감일과 행사도 있음)',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 10)),
      ),
    ),
    ScreenState(
      '날짜 선택: 미리 이월에 쓴 날 (12월 18일)',
      overrides: _overrides(
        participation: _loaded(_usedAhead()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 18)),
      ),
    ),
    ScreenState(
      '날짜 선택: 투표와 행사가 있는 날 (12월 12일)',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 12)),
      ),
    ),
    ScreenState(
      '날짜 선택: 아무것도 없는 날 (12월 22일)',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 22)),
      ),
    ),
    ScreenState(
      '날짜를 고르지 않음 (다른 달로 옮긴 직후)',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: null),
      ),
    ),
    ScreenState(
      '요약 완료 (4/4회: 4회를 모두 채웠어요)',
      overrides: _overrides(participation: _loaded(_complete())),
    ),
    ScreenState(
      '요약 초과 (5/4회: 4회를 모두 채우고 1회 더 참여했어요)',
      overrides: _overrides(
        participation: _loaded(_month(4, 5, _complete().items)),
      ),
    ),
    ScreenState(
      '기간 2개 (12월 앞부분과 오늘이 든 회차)',
      overrides: _overrides(participation: _loaded(_split())),
    ),
    ScreenState(
      '기간 1개만 보임 (횟수가 모두 0인 앞 기간은 숨김)',
      overrides: _overrides(participation: _loaded(_split(firstBlank: true))),
    ),
    ScreenState(
      '방학 (조는 있고 채울 활동이 없음: 안내)',
      overrides: _overrides(
        participation: _loaded(_empty(0)),
        events: const [],
        polls: const [],
      ),
    ),
    ScreenState(
      '참여 기록 없음 (0/4회)',
      overrides: _overrides(
        participation: _loaded(_empty(4)),
        events: const [],
        polls: const [],
      ),
    ),
    ScreenState(
      '처음 불러오는 중',
      overrides: _overrides(
        participation: ParticipationState(loading: {monthKey(_d(2026, 12, 1))}),
        onLoad: (self, month, refresh) async {},
      ),
    ),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _overrides(
        participation: ParticipationState(
          errors: {
            monthKey(_d(2026, 12, 1)): DioException(
              requestOptions: RequestOptions(path: '/me/participations'),
              type: DioExceptionType.connectionError,
            ),
          },
        ),
        onLoad: (self, month, refresh) async {},
      ),
    ),
    ScreenState(
      '5주 달이라 보장 5회 (수 1-3시 조, 3/5회)',
      overrides: _overrides(
        participation: _loaded(
          _month(5, 3, [
            _item(
              11,
              _d(2026, 12, 2),
              ParticipationKind.regular,
              group: '수 1-3시',
              slot: '1-3시',
            ),
            _item(
              12,
              _d(2026, 12, 9),
              ParticipationKind.regular,
              group: '수 1-3시',
              slot: '1-3시',
            ),
            _item(
              13,
              _d(2026, 12, 16),
              ParticipationKind.regular,
              group: '수 1-3시',
              slot: '1-3시',
            ),
          ]),
        ),
      ),
    ),
    ScreenState(
      '활동이 취소돼 보장 3회 (2/3회)',
      overrides: _overrides(
        participation: _loaded(
          _month(3, 2, [
            _item(1, _d(2026, 12, 4), ParticipationKind.regular),
            _item(6, _d(2026, 12, 11), ParticipationKind.regular),
          ]),
        ),
      ),
    ),
    ScreenState(
      '조 미배정 (보장 0회: 요약 대신 안내)',
      overrides: _overrides(
        user: FakeAuthNotifier.fakeUser,
        participation: _loaded(_empty(0)),
        events: const [],
        polls: const [],
      ),
    ),
    ScreenState(
      '6주 달 (2026년 8월: 토요일 시작)',
      overrides: _overrides(
        participation: _loaded(
          _month(4, 2, [
            _item(21, _d(2026, 8, 7), ParticipationKind.regular),
            _item(22, _d(2026, 8, 14), ParticipationKind.regular),
            _item(
              23,
              _d(2026, 8, 31),
              ParticipationKind.otherGroup,
              group: '월 1-3시',
              slot: '1-3시',
            ),
          ], month: 8),
          _d(2026, 8, 1),
        ),
        preset: _Preset(month: _d(2026, 8, 1), selected: _d(2026, 8, 31)),
      ),
    ),
    ScreenState(
      '임원: 행사 추가와 삭제가 보인다',
      overrides: _overrides(
        user: galleryAdminWithGroup,
        participation: _loaded(_ordinary()),
        preset: _Preset(month: _d(2026, 12, 1), selected: _d(2026, 12, 19)),
      ),
    ),
    ScreenState(
      '임원: 행사 추가 시트에서 나가려 하면 확인 (나갈까요? 작성 중인 내용이 사라져요)',
      overrides: _overrides(
        user: galleryAdminWithGroup,
        participation: _loaded(_ordinary()),
        preset: _Preset(
          month: _d(2026, 12, 1),
          selected: _d(2026, 12, 19),
          eventSheet: const ScheduleEventSheetPreset(
            title: '송년회',
            memo: '저녁 6시, 학교 앞 식당',
            askLeaveOnOpen: true,
          ),
        ),
      ),
    ),
    ScreenState(
      '직접 눌러 보기 (달 넘기기, 오늘 버튼)',
      hint:
          '이전, 다음 달 버튼을 누르거나 달력을 가로로 밀어 보세요. 다른 달은 보장 4회, 참여 0회로 채워지고, "오늘"을 누르면 12월 9일로 돌아와요',
      overrides: _overrides(
        participation: _loaded(_ordinary()),
        monthBuilder: _browse,
      ),
    ),
  ],
);
