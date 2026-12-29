/// 마감 시각 프리셋 칩의 종류
enum DeadlinePresetKind {
  tonight,
  tomorrowAfternoon,
  threeDaysLater,
  weekLater,
}

/// 마감 시각 프리셋 칩 하나: 칩에 쓰는 글자와 눌렀을 때의 시각
class DeadlinePreset {
  const DeadlinePreset(this.kind, this.label, this.value);

  final DeadlinePresetKind kind;
  final String label;
  final DateTime value;
}
