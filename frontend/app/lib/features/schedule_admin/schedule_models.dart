import '../groups/group_models.dart';

/// 서버가 준 정규활동 일정 한 칸 (`GET /admin/activity-schedules`의 항목)
class ScheduleSlot {
  const ScheduleSlot({
    required this.id,
    required this.dayOfWeek,
    required this.timeSlot,
    required this.isActive,
    required this.groupExists,
  });

  final int id;
  final String dayOfWeek;
  final String timeSlot;

  /// 자동 생성이 켜져 있는가
  final bool isActive;

  /// 그 요일과 시간대의 조가 만들어져 있는가 (없으면 켜도 활동이 만들어지지 않는다)
  final bool groupExists;

  String get key => scheduleKey(dayOfWeek, timeSlot);

  /// 서버 응답 한 항목. 모양이 어긋나면 null (그 칸은 없는 것으로 본다).
  /// `groupExists`가 없으면(서버가 옛 버전) 조가 있다고 가정하지 않고 false로 본다
  static ScheduleSlot? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final day = json['dayOfWeek'];
    final slot = json['timeSlot'];
    final active = json['isActive'];
    if (id is! int || day is! String || slot is! String || active is! bool) {
      return null;
    }
    return ScheduleSlot(
      id: id,
      dayOfWeek: day,
      timeSlot: slot,
      isActive: active,
      groupExists: json['groupExists'] == true,
    );
  }
}

String scheduleKey(String dayOfWeek, String timeSlot) => '$dayOfWeek/$timeSlot';

/// 앱 전체의 "월 1-3시" 표기
String scheduleLabel(String dayOfWeek, String timeSlot) =>
    GroupChoices.labelOf(GroupSlot(dayOfWeek, timeSlot));

/// 스크린리더가 읽는 "월요일 1-3시"
String scheduleSpokenLabel(String dayOfWeek, String timeSlot) {
  final day = GroupChoices.days.firstWhere(
    (d) => d.$1 == dayOfWeek,
    orElse: () => (dayOfWeek, dayOfWeek),
  );
  final slot = GroupChoices.slots.firstWhere(
    (s) => s.$1 == timeSlot,
    orElse: () => (timeSlot, timeSlot),
  );
  return '${day.$2}요일 ${slot.$2}';
}

/// 화면의 한 칸이 어떻게 보이는가
enum ScheduleCellKind {
  /// 서버가 이 칸을 주지 않았다 (설정되지 않았다)
  missing,

  /// 켤 수 없다: 꺼져 있고 조도 없다
  blocked,

  /// 보통 칸
  normal,
}
