/// 카탈로그와 부품 테스트가 쓰는 예시 규칙: [now]의 다음 분부터 고를 수 있고, [notBefore]를 주면 그 시각부터다
class SampleDeadline {
  SampleDeadline(this.now, {DateTime? notBefore})
    : min = _later(
        DateTime(now.year, now.month, now.day, now.hour, now.minute + 1),
        notBefore,
      );

  final DateTime now;

  /// 고를 수 있는 가장 이른 시각
  final DateTime min;

  static DateTime _later(DateTime a, DateTime? b) =>
      b != null && b.isAfter(a) ? b : a;

  DateTime get firstDate => DateTime(min.year, min.month, min.day);

  /// 처음 보여 주는 값: [min]을 5분 단위로 올린 값
  DateTime get initialValue => min.add(Duration(minutes: -min.minute % 5));

  bool isSelectable(DateTime t) => !t.isBefore(min);
}
