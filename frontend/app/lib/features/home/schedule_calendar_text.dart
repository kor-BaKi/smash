import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import 'model/participation_model.dart';
import 'model/poll_model.dart';

/// 달력의 표시 모양. 종류마다 모양이 다르고(색은 보조), 범례와 날짜 목록, 날짜 칸이 같은 것을 쓴다.
/// 참여 표시에는 투표의 청록과 성공 초록을 쓰지 않는다 (둘은 색만으로 구분하기 어렵다).
abstract final class ScheduleMarks {
  static const regular = SmashCalendarMarker(
    shape: SmashMarkerShape.circle,
    color: SmashColors.brand,
    label: '참여',
  );
  static const carryover = SmashCalendarMarker(
    shape: SmashMarkerShape.diamond,
    color: SmashColors.brandDeep,
    label: '이월',
  );
  static const otherGroup = SmashCalendarMarker(
    shape: SmashMarkerShape.triangle,
    color: SmashColors.textSecondary,
    label: '타조참',
  );
  static const event = SmashCalendarMarker(
    shape: SmashMarkerShape.square,
    color: SmashColors.warning,
    label: '행사',
  );

  static SmashCalendarMarker of(ParticipationKind kind) => switch (kind) {
    ParticipationKind.regular => regular,
    ParticipationKind.carryover => carryover,
    ParticipationKind.otherGroup => otherGroup,
    // 달력에 보이지 않는 종류다 (호출하는 쪽이 shownOnCalendar로 먼저 거른다)
    ParticipationKind.freeAttend || ParticipationKind.absent => regular,
  };

  /// 범례에 보이는 순서
  static const legend = [regular, carryover, otherGroup, event];
}

/// 달력 화면의 문구와 계산 (화면 없이 테스트할 수 있게 분리했다)
abstract final class ScheduleCalendarText {
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateTime firstOfMonth(DateTime d) => DateTime(d.year, d.month, 1);

  static bool sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static bool sameDay(DateTime a, DateTime b) =>
      sameMonth(a, b) && a.day == b.day;

  static const _weekdays = ['일', '월', '화', '수', '목', '금', '토'];

  /// "12월 9일 수요일"
  static String dayTitle(DateTime day) =>
      '${day.month}월 ${day.day}일 ${_weekdays[day.weekday % 7]}요일';

  /// 요약 문구에서 달을 부르는 말: 지금 달이면 "이번 달", 같은 해의 다른 달이면 "11월", 다른 해면 "2025년 11월"
  static String monthName(DateTime viewed, DateTime now) {
    if (sameMonth(viewed, now)) return '이번 달';
    if (viewed.year == now.year) return '${viewed.month}월';
    return '${viewed.year}년 ${viewed.month}월';
  }

  /// "이번 달 2/4회 참여" (분자와 분모는 서버 값 그대로)
  static String progress(String name, MonthSummary s) =>
      '$name ${s.participatedCount}/${s.guaranteedCount}회 참여';

  /// 보장 횟수가 0인데 참여가 있는 달: "이번 달 1회 참여"
  static String countOnly(String name, MonthSummary s) =>
      '$name ${s.participatedCount}회 참여';

  static String complete(String name) => '$name 활동을 모두 채웠어요';

  /// 보장 횟수가 0일 때(조가 없거나 그 달에 채울 정규 활동이 없음)의 안내.
  /// 조가 없으면 조가 정해지면 정규 활동이 보인다고 알리고, 조가 있으면(그 달에 정규 활동이 없는 것이다) 조 이야기를 하지 않는다
  static String noGuarantee(String name, {required bool hasGroup}) => hasGroup
      ? '$name에는 채울 정규 활동이 없어요.'
      : '$name에는 채울 정규 활동이 없어요. 조가 정해지면 정규 활동이 보여요.';

  static String noRecords(String name) => '$name에는 참여 기록이 없어요';

  /// 채웠는가: 보장 횟수가 있고 참여가 그 이상일 때 (0/0은 채운 것이 아니다)
  static bool isComplete(MonthSummary s) =>
      s.guaranteedCount > 0 && s.participatedCount >= s.guaranteedCount;

  /// 진행 막대의 채운 비율 (0~1)
  static double fraction(MonthSummary s) => s.guaranteedCount <= 0
      ? 0
      : (s.participatedCount / s.guaranteedCount).clamp(0.0, 1.0);

  /// 이월 설명: 가는 날의 기록에 "12월 2일 활동을 대신했어요"
  static String carryoverNote(DateTime target) =>
      '${target.month}월 ${target.day}일 활동을 대신했어요';

  /// 날짜 목록의 한 줄 설명: "1-3시 · 참여", "1-3시 · 이월 · 12월 2일 활동을 대신했어요"
  static String participationNote(MyParticipation p) {
    final kind = switch (p.kind) {
      ParticipationKind.regular => '참여',
      ParticipationKind.carryover => '이월',
      ParticipationKind.otherGroup => '타조참',
      ParticipationKind.freeAttend => '자유활동 참석',
      ParticipationKind.absent => '불참',
    };
    final parts = <String>[
      if (p.timeSlotLabel.isNotEmpty) p.timeSlotLabel,
      kind,
      if (p.kind == ParticipationKind.carryover &&
          p.carryoverTargetDate != null)
        carryoverNote(p.carryoverTargetDate!),
    ];
    return parts.join(' · ');
  }

  /// 투표가 달력에 걸치는 기간: 만든 날부터 마감일까지. 마감 시각이 없으면 만든 날 하루이다
  /// (예전 달력과 같은 규칙. 마감일이 없어서 하루로 만든 기간은 마감일이라고 읽지 않는다)
  static SmashCalendarPeriod pollPeriod(PollInfo poll) {
    final start = dateOnly(DateTime.parse(poll.createdAt));
    final closed = poll.closedAt;
    final end = closed == null ? start : dateOnly(DateTime.parse(closed));
    return SmashCalendarPeriod(
      start: start,
      end: end,
      title: poll.title,
      colorIndex: poll.id % SmashColors.pollBandColors.length,
      endIsDeadline: closed != null,
    );
  }

  static bool periodCovers(SmashCalendarPeriod period, DateTime day) =>
      !day.isBefore(period.start) && !day.isAfter(period.end);
}
