import 'model/activity_model.dart';

/// 서버가 준 조 이름(`groupLabel`, 예: "수 1-3시")에서 시간대의 시작 시각을 읽는다 ("1-3시" → 1, "3-5시" → 3).
///
/// 시간대는 서버가 주는 값만 쓴다. 이 함수는 새 시간대를 만들지 않고 서버가 준 글자에서 숫자만 읽는다.
/// 읽을 수 없는 이름이면 null이다 (정렬에서 맨 뒤로 간다).
int? timeSlotStart(String groupLabel) {
  final match = RegExp(
    r'(\d{1,2})\s*[-~]\s*(\d{1,2})\s*시',
  ).firstMatch(groupLabel);
  if (match == null) return null;
  return int.parse(match.group(1)!);
}

/// 오늘 활동을 시간대 순으로 정렬한 새 목록 (원본은 바꾸지 않는다).
///
/// 서버는 오늘 활동을 정렬 없이 준다. 조는 (요일, 시간대)마다 하나뿐이라 하루 활동은 많아야 둘이다 ("1-3시", "3-5시").
/// 규칙은 다음 순서다. 서버가 나중에 정렬해 주더라도 이 규칙은 그대로다.
/// 1. 날짜
/// 2. 시간대 시작 시각 (읽을 수 없는 이름은 맨 뒤)
/// 3. 활동 번호가 작은 것 (같은 시간대가 둘 이상일 때의 안정적인 순서. 내 조 여부와 상관없다)
/// 4. 원래 순서
/// 내 조 활동을 위로 올리지 않는다.
List<TodayActivity> sortTodayActivities(List<TodayActivity> activities) {
  final indexed = [
    for (var i = 0; i < activities.length; i++) (i, activities[i]),
  ];
  indexed.sort((a, b) {
    final x = a.$2;
    final y = b.$2;
    final date = x.activityDate.compareTo(y.activityDate);
    if (date != 0) return date;
    final sx = timeSlotStart(x.groupLabel) ?? 1 << 30;
    final sy = timeSlotStart(y.groupLabel) ?? 1 << 30;
    if (sx != sy) return sx.compareTo(sy);
    final id = x.activityId.compareTo(y.activityId);
    if (id != 0) return id;
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
