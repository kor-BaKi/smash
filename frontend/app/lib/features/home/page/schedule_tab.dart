import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/spacing.dart';
import 'poll_list_page.dart';
import 'schedule_calendar_view.dart';

/// 일정 탭이 보여 주는 것: 달력 또는 투표
enum ScheduleView {
  calendar('달력'),
  polls('투표');

  const ScheduleView(this.label);

  final String label;
}

/// 일정 탭의 안쪽: 위의 "달력 | 투표" 전환과 고른 화면. 둘 다 새 디자인(라이트)이다.
///
/// - 큰 제목 "일정"과 전환은 스크롤하면 작은 상단 바로 접히고 전환은 남는다
/// - **달력과 투표는 한 번 열린 뒤 계속 살아 있다** (전환해도 달력의 보고 있는 달, 고른 날, 스크롤 위치가 그대로이고,
///   투표 목록의 스크롤도 그대로이다). 보이지 않는 쪽은 그리지도, 읽히지도 않는다
class ScheduleTab extends StatefulWidget {
  const ScheduleTab({
    super.key,
    this.initialView = ScheduleView.calendar,
    this.calendarBuilder = _calendar,
    this.pollsBuilder = _pollList,
  });

  final ScheduleView initialView;

  /// 달력 보기 만들기 (갤러리와 테스트에서 가짜 화면으로 바꿀 때만 넘긴다)
  final WidgetBuilder calendarBuilder;

  /// 투표 보기 만들기 (갤러리와 테스트에서 가짜 화면으로 바꿀 때만 넘긴다)
  final WidgetBuilder pollsBuilder;

  static Widget _calendar(BuildContext context) => const ScheduleCalendarView();
  static Widget _pollList(BuildContext context) => const PollListView();

  @override
  State<ScheduleTab> createState() => _ScheduleTabState();
}

class _ScheduleTabState extends State<ScheduleTab> {
  late ScheduleView _view = widget.initialView;

  /// 한 번이라도 열린 화면 (열린 뒤에는 계속 살려 둔다)
  late final Set<ScheduleView> _opened = {widget.initialView};

  void _select(ScheduleView view) => setState(() {
    _view = view;
    _opened.add(view);
  });

  Widget _page(BuildContext context, ScheduleView view) {
    if (!_opened.contains(view)) return const SizedBox.shrink();
    final active = _view == view;
    final child = Theme(
      data: SmashTheme.light(),
      child: switch (view) {
        ScheduleView.calendar => widget.calendarBuilder(context),
        ScheduleView.polls => widget.pollsBuilder(context),
      },
    );
    // 보이지 않는 화면은 기본 스크롤 컨트롤러를 쓰지 않는다 (두 목록이 같은 컨트롤러에 붙지 않게)
    // 보이지 않는 화면의 스크롤 알림은 위로 올리지 않는다 (큰 제목이 보이는 화면의 스크롤만 따라 접히고 펼쳐진다)
    return NotificationListener<Notification>(
      onNotification: (n) =>
          !active &&
          (n is ScrollNotification || n is ScrollMetricsNotification),
      child: TickerMode(
        enabled: active,
        child: PrimaryScrollController.none(child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SmashLargeTitlePage.collapsing(
      title: '일정',
      resetToken: _view,
      pinned: Padding(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.md,
          0,
          SmashSpacing.md,
          SmashSpacing.sm,
        ),
        child: SmashSegmentedControl<ScheduleView>(
          semanticLabel: '일정 보기',
          segments: [
            for (final view in ScheduleView.values)
              SmashSegment(value: view, label: view.label),
          ],
          selected: _view,
          onChanged: _select,
        ),
      ),
      child: IndexedStack(
        index: ScheduleView.values.indexOf(_view),
        sizing: StackFit.expand,
        children: [
          for (final view in ScheduleView.values)
            KeyedSubtree(key: ValueKey(view), child: _page(context, view)),
        ],
      ),
    );
  }
}
