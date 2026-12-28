import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import 'schedule_calendar_view.dart';

/// 일정 탭의 안쪽: 큰 제목 "일정"과 달력. 큰 제목은 스크롤하면 작은 상단 바로 접힌다.
///
/// 투표 목록은 홈 머리말의 투표 아이콘(임원은 운영 탭의 "투표 관리"도)으로 연다. 달력의 투표 기간 표시와 투표 상세로 가는 길은 달력에 있다
class ScheduleTab extends StatelessWidget {
  const ScheduleTab({super.key, this.calendarBuilder = _calendar});

  /// 달력 만들기 (갤러리와 테스트에서 가짜 화면으로 바꿀 때만 넘긴다)
  final WidgetBuilder calendarBuilder;

  static Widget _calendar(BuildContext context) => const ScheduleCalendarView();

  @override
  Widget build(BuildContext context) {
    return SmashLargeTitlePage.collapsing(
      title: '일정',
      child: Theme(
        data: SmashTheme.light(),
        // 이 탭은 가려진 동안에도 살아 있다: 지금 보이는 탭의 목록과 기본 스크롤 컨트롤러를 같이 쓰지 않는다
        child: PrimaryScrollController.none(
          child: Builder(builder: calendarBuilder),
        ),
      ),
    );
  }
}
