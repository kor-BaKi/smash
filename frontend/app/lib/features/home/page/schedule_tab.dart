import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/smash_theme.dart';
import 'schedule_calendar_view.dart';

/// 일정 탭의 안쪽: 제목 없이 달력 화면(맨 위는 횟수 카드)이 위쪽 안전 영역 바로 아래에서 시작한다.
///
/// - 상태 표시줄 자리에는 화면 바탕색이 늘 깔려 있어서, 스크롤한 내용이 시계나 배터리 표시와 겹쳐 보이지 않는다
/// - 눈에 보이는 제목은 없지만 스크린리더는 화면 제목 "일정"을 읽는다
///
/// 투표 목록은 홈 머리말의 투표 아이콘(임원은 운영 탭의 "투표 관리"도)으로 연다. 달력의 투표 기간 표시와 투표 상세로 가는 길은 달력에 있다
class ScheduleTab extends StatelessWidget {
  const ScheduleTab({super.key, this.calendarBuilder = _calendar});

  /// 달력 만들기 (갤러리와 테스트에서 가짜 화면으로 바꿀 때만 넘긴다)
  final WidgetBuilder calendarBuilder;

  /// 스크린리더가 읽는 화면 제목
  static const String title = '일정';

  /// 상태 표시줄 자리의 바탕
  static const statusBarKey = ValueKey('schedule-status-bar');

  static Widget _calendar(BuildContext context) => const ScheduleCalendarView();

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Column(
          children: [
            ColoredBox(
              key: statusBarKey,
              color: SmashColors.background,
              child: SizedBox(width: double.infinity, height: top),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: Theme(
                  data: SmashTheme.light(),
                  // 이 탭은 가려진 동안에도 살아 있다: 지금 보이는 탭의 목록과 기본 스크롤 컨트롤러를 같이 쓰지 않는다
                  child: PrimaryScrollController.none(
                    child: Builder(builder: calendarBuilder),
                  ),
                ),
              ),
            ),
          ],
        ),
        // 읽히기만 하는 제목. 크기가 0이면 읽히지 않으므로 안전 영역이 없는 화면에서도 1은 둔다 (내용을 밀지 않는다)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: math.max(top, 1),
          child: Semantics(
            container: true,
            header: true,
            label: title,
            child: const SizedBox.expand(),
          ),
        ),
      ],
    );
  }
}
