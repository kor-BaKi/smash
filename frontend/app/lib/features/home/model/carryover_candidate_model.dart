/// 이월할 수 있는 날 하나. 후보는 [date]로 가린다 (예정 날짜는 활동 id가 없다)
class CarryoverCandidate {
  /// 그날의 활동. 아직 활동이 만들어지지 않은 예정 날짜이면 null이다
  final int? targetActivityId;
  final String date;
  final String status;

  CarryoverCandidate({
    this.targetActivityId,
    required this.date,
    required this.status,
  });

  factory CarryoverCandidate.fromJson(Map<String, dynamic> json) {
    return CarryoverCandidate(
      targetActivityId: json['targetActivityId'],
      date: json['date'],
      status: json['status'],
    );
  }

  bool get isFuture => status == 'FUTURE';
}
