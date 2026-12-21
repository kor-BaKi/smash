import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/error/error_messages.dart';
import '../model/calendar_event_model.dart';
import '../model/participation_model.dart';
import '../model/poll_model.dart';
import '../provider/auth_provider.dart';
import '../provider/calendar_events_provider.dart';
import '../provider/participation_provider.dart';
import '../provider/poll_provider.dart';
import '../schedule_calendar_text.dart';
import '../widget/home_tab_scope.dart';
import 'poll_detail_page.dart';
import 'poll_widgets.dart';
import 'schedule_event_sheet.dart';

/// 달력 격자의 글자는 이 배율까지만 키운다. 날짜 칸이 글자 크기에 비례해 커지면 격자가 깨지기 때문이다.
/// 위 요약과 아래 날짜 목록은 시스템 글자 크기를 그대로(2.0배까지) 따른다.
const double scheduleCalendarMaxTextScale = 1.3;

/// 달력 격자의 좌우 여백 (폭 320에서 날짜 칸 너비가 44 이상이 되는 값: (320 - 2 * 4) / 7)
const double _gridSideInset = 4;

/// 달력이 "오늘"로 보는 날짜를 주는 곳 (앱은 기기 시계, 테스트와 갤러리는 고정한다).
/// 마감이나 응답 가능 여부를 정하는 데는 쓰지 않는다 (그건 서버 값만 쓴다)
final scheduleClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// 일정 탭의 달력 쪽: 위에 이번 달 참여 요약, 달력(내 참여, 이월, 타조참, 행사, 투표 띠), 범례, 고른 날의 목록.
///
/// - **요약**: "이번 달 N/M회 참여". N과 M은 서버(`GET /me/participations`)의 그 달 `participatedCount`, `guaranteedCount` 그대로이다.
///   채웠으면 완료 문구, M이 0이면(조가 없거나 그 달에 채울 정규 활동이 없음) 0/0 대신 안내이다
/// - **달력**: 내가 참여, 이월, 타조참을 한 날에 모양이 다른 표시(채운 원, 마름모, 삼각형)를 찍는다. 불참과 자유활동 참석은 표시하지
///   않는다. **이월은 내가 실제로 간 날**(서버가 준 `activityDate`)에 찍고, 대신한 날(`carryoverTargetDate`)은 설명으로만 보인다.
///   행사는 네모, 투표는 기간 띠이다. 달은 이전, 다음 버튼과 가로로 밀어서 옮기고 "오늘" 버튼으로 돌아온다
/// - **날짜 목록**: 고른 날의 내 참여 기록, 투표(누르면 투표 상세), 행사. 아무것도 없으면 "이 날은 일정이 없어요"
/// - **요청**: 보이는 달의 1일~말일로 한 번 요청하고 달마다 캐시한다. 같은 달 중복 요청과 늦게 온 옛 응답은 무시한다.
///   앱 복귀, 탭이 다시 보일 때, 당겨서 새로고침은 서버 값으로 다시 받는다 (보이는 내용은 그대로 두고 조용히)
/// - 마감, 응답 가능 여부는 서버 값만 쓴다. 앱 시계는 "오늘" 표시와 처음 보이는 달에만 쓴다
class ScheduleCalendarView extends ConsumerStatefulWidget {
  const ScheduleCalendarView({
    super.key,
    this.initialMonth,
    this.initialSelectedDay,
    this.initialEventSheet,
  });

  /// 열자마자 행사 추가 시트를 이 값으로 연다 (갤러리와 테스트용. 고른 날에 연다)
  final ScheduleEventSheetPreset? initialEventSheet;

  /// 처음 보이는 달과 고른 날 (갤러리와 테스트가 상태를 서버 없이 보려는 것). 없으면 오늘이 있는 달과 오늘이다
  final DateTime? initialMonth;
  final DateTime? initialSelectedDay;

  @override
  ConsumerState<ScheduleCalendarView> createState() =>
      _ScheduleCalendarViewState();
}

class _ScheduleCalendarViewState extends ConsumerState<ScheduleCalendarView>
    with WidgetsBindingObserver {
  DateTime get _now => ref.read(scheduleClockProvider)();

  late DateTime _month = ScheduleCalendarText.firstOfMonth(
    widget.initialMonth ?? _now,
  );
  late DateTime? _selected = widget.initialMonth != null
      ? widget.initialSelectedDay
      : ScheduleCalendarText.dateOnly(widget.initialSelectedDay ?? _now);

  /// 투표 목록 불러오기를 시작했는가 (처음 그려질 때 실패 안내가 잘못 보이지 않게)
  bool _pollsRequested = false;
  bool _wasActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      setState(() => _pollsRequested = true);
      _loadMonth(_month);
      ref.read(pollProvider.notifier).loadPolls();
      final sheet = widget.initialEventSheet;
      final day = _selected;
      if (sheet != null && day != null) _addEvent(day, sheet);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 탭이 다시 보이면 서버 값으로 맞춘다 (앱 복귀와 같은 규칙)
    final active = HomeTabScope.isActive(context);
    if (active && !_wasActive) {
      // 그리는 도중에는 상태를 바꿀 수 없다: 이 프레임이 끝난 뒤에 받는다
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
    _wasActive = active;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _wasActive) _refresh();
  }

  void _loadMonth(DateTime month) {
    ref.read(participationProvider.notifier).loadMonth(month);
    ref.read(calendarEventsProvider.notifier).loadMonth(month);
  }

  /// 보이는 달을 서버 값으로 다시 받는다 (이미 받은 내용은 그대로 두고 조용히 바꾼다). 다른 달의 캐시는 버린다
  Future<void> _refresh() async {
    if (!mounted) return;
    final participation = ref.read(participationProvider.notifier);
    final events = ref.read(calendarEventsProvider.notifier);
    participation.keepOnly(_month);
    events.keepOnly(_month);
    await Future.wait([
      participation.loadMonth(_month, refresh: true),
      events.loadMonth(_month, refresh: true),
      ref.read(pollProvider.notifier).loadPolls(),
    ]);
  }

  void _goMonth(DateTime month) {
    final first = ScheduleCalendarText.firstOfMonth(month);
    final today = ScheduleCalendarText.dateOnly(_now);
    setState(() {
      _month = first;
      // 다른 달로 가면 고른 날은 풀리고, 오늘이 있는 달이면 오늘을 고른다
      _selected = ScheduleCalendarText.sameMonth(first, today) ? today : null;
    });
    _loadMonth(first);
  }

  void _goToday() => _goMonth(_now);

  Future<void> _openPoll(PollInfo poll) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PollDetailPage(pollId: poll.id)),
    );
    // 투표 상세에서 투표하거나 종료했을 수 있다: 돌아오면 서버 값으로 맞춘다
    if (mounted) ref.read(pollProvider.notifier).loadPolls();
  }

  Future<void> _addEvent(
    DateTime day, [
    ScheduleEventSheetPreset? preset,
  ]) async {
    await showAddEventSheet(
      context,
      day: day,
      initialTitle: preset?.title ?? '',
      initialMemo: preset?.memo ?? '',
      askLeaveOnOpen: preset?.askLeaveOnOpen ?? false,
      onSubmit: (title, memo) =>
          ref.read(calendarEventsProvider.notifier).create(title, day, memo),
    );
  }

  Future<void> _deleteEvent(CalendarEvent event) async {
    final confirmed = await showSmashConfirm(
      context: context,
      title: '행사 삭제',
      message: '"${event.title}" 행사를 삭제할까요?\n삭제한 뒤에는 되돌릴 수 없어요.',
      confirmLabel: '삭제',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final ok = await ref.read(calendarEventsProvider.notifier).delete(event);
    if (!ok && mounted) {
      showSmashSnackBar(
        context,
        '행사를 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
    }
  }

  /// 날짜마다 찍을 표시 (참여, 이월, 타조참, 행사 순서)
  Map<int, List<SmashCalendarMarker>> _markersByDay(
    ParticipationMonth? participation,
    List<CalendarEvent> events,
  ) {
    final byDay = <int, List<SmashCalendarMarker>>{};
    void add(int day, SmashCalendarMarker marker) {
      final list = byDay.putIfAbsent(day, () => []);
      if (!list.contains(marker)) list.add(marker);
    }

    final shown = participation?.shown ?? const <MyParticipation>[];
    for (final kind in [
      ParticipationKind.regular,
      ParticipationKind.carryover,
      ParticipationKind.otherGroup,
    ]) {
      for (final item in shown) {
        if (item.kind == kind) add(item.date.day, ScheduleMarks.of(kind));
      }
    }
    for (final event in events) {
      add(event.date.day, ScheduleMarks.event);
    }
    return byDay;
  }

  @override
  Widget build(BuildContext context) {
    final participationState = ref.watch(participationProvider);
    final eventsState = ref.watch(calendarEventsProvider);
    final pollState = ref.watch(pollProvider);
    final isAdmin =
        ref.watch(authProvider.select((s) => s.user?.isAdmin)) ?? false;
    final barInset = MediaQuery.paddingOf(context).bottom;
    final now = ScheduleCalendarText.dateOnly(_now);

    final participation = participationState.of(_month);
    final events = eventsState.of(_month) ?? const <CalendarEvent>[];
    final periods = <SmashCalendarPeriod>[];
    for (final poll in pollState.polls) {
      try {
        periods.add(ScheduleCalendarText.pollPeriod(poll));
      } catch (_) {
        // 날짜를 읽을 수 없는 투표는 달력에 올리지 않는다
      }
    }
    final polls = [for (final poll in pollState.polls) poll];
    final markers = _markersByDay(participation, events);
    final pollsFailed =
        _pollsRequested &&
        !pollState.isLoading &&
        pollState.polls.isEmpty &&
        pollState.errorMessage != null;
    final eventsFailed =
        eventsState.errorOf(_month) != null && !eventsState.isLoading(_month);

    const side = EdgeInsets.symmetric(horizontal: SmashSpacing.md);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          top: SmashSpacing.sm,
          bottom: SmashSpacing.lg + barInset,
        ),
        children: [
          Padding(
            padding: side,
            child: _summary(participationState, participation, now),
          ),
          if (pollsFailed || eventsFailed)
            Padding(
              padding: side.copyWith(top: SmashSpacing.sm),
              child: const SmashInlineNotice(
                tone: SmashNoticeTone.warning,
                message: '행사나 투표 일정을 불러오지 못했어요. 아래로 당겨서 다시 불러와 주세요.',
              ),
            ),
          const SizedBox(height: SmashSpacing.sm),
          // 달력은 화면 폭 전체를 쓰는 흰 면이다 (카드 여백을 빼서 폭 320에서도 날짜 칸이 44 이상이 되게)
          ColoredBox(
            color: SmashColors.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                _gridSideInset,
                SmashSpacing.xs,
                _gridSideInset,
                SmashSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 격자는 글자를 1.3배까지만 키운다 (날짜 칸이 글자 크기에 비례해 커지면 격자가 깨진다)
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: scheduleCalendarMaxTextScale,
                    child: SmashCalendar(
                      month: _month,
                      selectedDay: _selected,
                      today: now,
                      periods: periods,
                      markersOn: (day) => markers[day.day] ?? const [],
                      onDaySelected: (day) => setState(() => _selected = day),
                      onMonthChanged: _goMonth,
                    ),
                  ),
                  const SizedBox(height: SmashSpacing.xs),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SmashSpacing.md - _gridSideInset,
                    ),
                    child: _LegendRow(onToday: _goToday),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SmashSpacing.sm),
          ..._dayList(
            participationState: participationState,
            participation: participation,
            events: events,
            polls: polls,
            periods: periods,
            isAdmin: isAdmin,
            side: side,
          ),
        ],
      ),
    );
  }

  Widget _summary(
    ParticipationState state,
    ParticipationMonth? data,
    DateTime now,
  ) {
    if (data == null) {
      final error = state.errorOf(_month);
      if (error != null && !state.isLoading(_month)) {
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: '참여 기록을 불러오지 못했어요',
            message: ErrorMessages.of(error),
            actionLabel: '다시 시도',
            onAction: () => ref
                .read(participationProvider.notifier)
                .loadMonth(_month, refresh: true),
            liveRegion: true,
          ),
        );
      }
      return const _SummarySkeleton();
    }
    final summary = data.summary;
    if (summary == null) return const SizedBox.shrink();
    return _SummaryCard(
      name: ScheduleCalendarText.monthName(_month, now),
      summary: summary,
      hasRecords: data.shown.isNotEmpty,
      hasGroup: ref.watch(authProvider.select((s) => s.user?.groupId)) != null,
    );
  }

  List<Widget> _dayList({
    required ParticipationState participationState,
    required ParticipationMonth? participation,
    required List<CalendarEvent> events,
    required List<PollInfo> polls,
    required List<SmashCalendarPeriod> periods,
    required bool isAdmin,
    required EdgeInsets side,
  }) {
    final day = _selected;
    if (day == null) {
      return [
        Padding(
          padding: side,
          child: SmashPanel(
            variant: SmashPanelVariant.tinted,
            child: Center(
              child: SmashLabel(
                '날짜를 누르면 그날의 일정을 볼 수 있어요',
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ];
    }

    final mine = participation?.shownOn(day) ?? const <MyParticipation>[];
    final dayEvents = [
      for (final e in events)
        if (e.isOn(day)) e,
    ];
    final dayPolls = <PollInfo>[];
    for (var i = 0; i < polls.length && i < periods.length; i++) {
      if (ScheduleCalendarText.periodCovers(periods[i], day)) {
        dayPolls.add(polls[i]);
      }
    }
    final waiting =
        participation == null &&
        participationState.isLoading(_month) &&
        participationState.errorOf(_month) == null;
    final nothing = mine.isEmpty && dayEvents.isEmpty && dayPolls.isEmpty;

    return [
      SmashSectionHeader(title: ScheduleCalendarText.dayTitle(day)),
      if (waiting)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: SmashSpacing.md),
          child: _RowSkeleton(),
        ),
      for (final item in mine)
        Padding(
          padding: side.copyWith(bottom: SmashSpacing.sm),
          child: _ParticipationRow(item: item),
        ),
      for (final poll in dayPolls)
        Padding(
          padding: side.copyWith(bottom: SmashSpacing.sm),
          child: _PollRow(poll: poll, onTap: () => _openPoll(poll)),
        ),
      for (final event in dayEvents)
        Padding(
          padding: side.copyWith(bottom: SmashSpacing.sm),
          child: _EventRow(
            event: event,
            onDelete: isAdmin ? () => _deleteEvent(event) : null,
          ),
        ),
      if (nothing && !waiting)
        Padding(
          padding: side.copyWith(bottom: SmashSpacing.sm),
          child: SmashPanel(
            variant: SmashPanelVariant.tinted,
            child: Center(
              child: SmashLabel(
                '이 날은 일정이 없어요',
                style: SmashText.body.copyWith(
                  color: SmashColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      if (isAdmin)
        Padding(
          padding: side.copyWith(top: SmashSpacing.xs),
          child: SmashButton(
            label: '${day.month}월 ${day.day}일에 행사 추가',
            icon: Icons.add,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: () => _addEvent(day),
          ),
        ),
    ];
  }
}

/// 위쪽 요약 카드
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.name,
    required this.summary,
    required this.hasRecords,
    required this.hasGroup,
  });

  final String name;
  final MonthSummary summary;
  final bool hasRecords;

  /// 내 조가 있는가 (없을 때만 "조가 정해지면" 안내가 붙는다)
  final bool hasGroup;

  @override
  Widget build(BuildContext context) {
    // 채울 정규 활동이 없으면 0/0 대신 안내이다 (조가 없는 부원도 여기에 온다)
    if (summary.guaranteedCount <= 0) {
      if (summary.participatedCount > 0) {
        return SmashPanel(
          child: SmashLabel(
            ScheduleCalendarText.countOnly(name, summary),
            style: SmashText.tabular(SmashText.heading),
          ),
        );
      }
      return SmashInlineNotice(
        tone: SmashNoticeTone.info,
        message: ScheduleCalendarText.noGuarantee(name, hasGroup: hasGroup),
      );
    }

    final complete = ScheduleCalendarText.isComplete(summary);
    final headline = complete
        ? ScheduleCalendarText.complete(name)
        : ScheduleCalendarText.progress(name, summary);
    final detail = complete
        ? ScheduleCalendarText.progress(name, summary)
        : (hasRecords ? null : ScheduleCalendarText.noRecords(name));

    return Semantics(
      container: true,
      label: [headline, ?detail].join(', '),
      excludeSemantics: true,
      child: SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (complete) ...[
                  const Icon(
                    Icons.check_circle_outline,
                    size: 22,
                    color: SmashColors.brand,
                  ),
                  const SizedBox(width: SmashSpacing.xs),
                ],
                Expanded(
                  child: SmashLabel(
                    headline,
                    style: SmashText.tabular(SmashText.heading),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SmashSpacing.sm),
            _ProgressBar(fraction: ScheduleCalendarText.fraction(summary)),
            if (detail != null) ...[
              const SizedBox(height: SmashSpacing.xs),
              SmashLabel(
                detail,
                style: SmashText.tabular(
                  SmashText.caption.copyWith(color: SmashColors.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 작은 진행 막대. 뜻은 위의 숫자 문구가 전한다 (막대는 읽히지 않는다)
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 8,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: SmashColors.fillBar),
              ),
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fraction,
                  child: const ColoredBox(color: SmashColors.brand),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummarySkeleton extends StatelessWidget {
  const _SummarySkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '참여 기록을 불러오고 있어요',
      child: const ExcludeSemantics(
        child: SmashPanel(
          child: SmashSkeletonPulse(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashSkeleton(width: 180, height: 22),
                SizedBox(height: SmashSpacing.sm),
                SmashSkeleton(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: SmashPanel(
        child: SmashSkeletonPulse(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmashSkeleton(width: 140, height: 18),
              SizedBox(height: SmashSpacing.xs),
              SmashSkeleton(width: 200, height: 14),
            ],
          ),
        ),
      ),
    );
  }
}

/// 범례(표시 설명)와 "오늘" 버튼
class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.onToday});

  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label: '표시 설명',
            child: Wrap(
              spacing: SmashSpacing.md,
              runSpacing: SmashSpacing.xs,
              children: [
                for (final marker in ScheduleMarks.legend)
                  _LegendItem(
                    glyph: SmashMarkerGlyph(
                      shape: marker.shape,
                      color: marker.color,
                      size: 10,
                    ),
                    label: marker.label,
                  ),
                const _LegendItem(glyph: _BandSwatch(), label: '투표 기간'),
              ],
            ),
          ),
        ),
        const SizedBox(width: SmashSpacing.sm),
        SmashButton(
          label: '오늘',
          icon: Icons.today_outlined,
          variant: SmashButtonVariant.secondary,
          size: SmashButtonSize.medium,
          expanded: false,
          horizontalPadding: SmashSpacing.md,
          semanticLabel: '오늘로 돌아가기',
          onPressed: onToday,
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.glyph, required this.label});

  final Widget glyph;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        const SizedBox(width: 4),
        SmashLabel(
          label,
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ],
    );
  }
}

/// 투표 띠 모양의 작은 견본 (띠 색은 투표마다 달라서 하나만 보인다)
class _BandSwatch extends StatelessWidget {
  const _BandSwatch();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SmashColors.pollBand(0),
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(5),
          ),
        ),
        child: const SizedBox(width: 16, height: 8),
      ),
    );
  }
}

/// 날짜 목록의 한 줄 틀: 앞에 표시 모양, 제목과 설명
class _RowFrame extends StatelessWidget {
  const _RowFrame({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.semanticLabel,
  });

  final Widget leading;
  final Widget title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final body = SmashPanel(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 20, child: Center(child: leading)),
          const SizedBox(width: SmashSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  SmashLabel(
                    subtitle!,
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
    if (semanticLabel == null) return body;
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: trailing == null,
      onTap: onTap,
      child: body,
    );
  }
}

class _ParticipationRow extends StatelessWidget {
  const _ParticipationRow({required this.item});

  final MyParticipation item;

  @override
  Widget build(BuildContext context) {
    final marker = ScheduleMarks.of(item.kind);
    final note = ScheduleCalendarText.participationNote(item);
    return _RowFrame(
      key: ValueKey('participation-row|${item.activityId}'),
      leading: SmashMarkerGlyph(
        shape: marker.shape,
        color: marker.color,
        size: 14,
      ),
      title: SmashLabel(item.groupLabel, style: SmashText.bodyStrong),
      subtitle: note,
      semanticLabel: '내 참여 기록, ${item.groupLabel}, $note',
    );
  }
}

class _PollRow extends StatelessWidget {
  const _PollRow({required this.poll, required this.onTap});

  final PollInfo poll;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phase = pollPhaseOf(poll);
    return _RowFrame(
      key: ValueKey('poll-row|${poll.id}'),
      leading: const _BandSwatch(),
      title: SmashLabel(
        poll.title,
        style: SmashText.bodyStrong,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Padding(
        padding: const EdgeInsets.only(left: SmashSpacing.sm),
        child: PollPhaseBadge(phase: phase),
      ),
      onTap: onTap,
      semanticLabel: '투표, ${pollSummaryRead(poll)}',
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, this.onDelete});

  final CalendarEvent event;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final memo = event.memo;
    return _RowFrame(
      key: ValueKey('event-row|${event.id}'),
      leading: SmashMarkerGlyph(
        shape: ScheduleMarks.event.shape,
        color: ScheduleMarks.event.color,
        size: 14,
      ),
      title: SmashLabel(event.title, style: SmashText.bodyStrong),
      subtitle: memo,
      trailing: onDelete == null
          ? null
          : SmashIconButton(
              icon: Icons.delete_outline,
              semanticLabel: '${event.title} 행사 삭제',
              onPressed: onDelete,
            ),
      semanticLabel: memo == null || memo.isEmpty
          ? '행사, ${event.title}'
          : '행사, ${event.title}, $memo',
    );
  }
}
