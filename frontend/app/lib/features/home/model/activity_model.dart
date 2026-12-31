// 서버 응답 데이터 모델
class ParticipationInfo {
  final int participationId;
  final String type;
  final int? targetActivityId;

  /// 이월이면 대신하는 날짜 (yyyy-MM-dd). 아직 활동이 만들어지지 않은 날이면 [targetActivityId]는 null이고 이것만 있다
  final String? targetDate;
  final String? travelType;

  ParticipationInfo({
    required this.participationId,
    required this.type,
    this.targetActivityId,
    this.targetDate,
    this.travelType,
  });

  factory ParticipationInfo.fromJson(Map<String, dynamic> json) {
    return ParticipationInfo(
      participationId: json['participationId'],
      type: json['type'],
      targetActivityId: json['targetActivityId'],
      targetDate: json['targetDate'],
      travelType: json['travelType'],
    );
  }

  ParticipationInfo copyWith({
    int? participationId,
    String? type,
    int? targetActivityId,
    String? targetDate,
    String? travelType,
  }) {
    return ParticipationInfo(
      participationId: participationId ?? this.participationId,
      type: type ?? this.type,
      targetActivityId: targetActivityId ?? this.targetActivityId,
      targetDate: targetDate ?? this.targetDate,
      travelType: travelType ?? this.travelType,
    );
  }
}

class TodayActivity {
  final int activityId;
  final String activityDate;
  final int groupId;
  final String groupLabel;
  final String activityType;
  final bool isMyGroup;
  final List<String> availableButtons;
  final ParticipationInfo? myParticipation;
  final bool voteClosed;

  TodayActivity({
    required this.activityId,
    required this.activityDate,
    required this.groupId,
    required this.groupLabel,
    required this.activityType,
    required this.isMyGroup,
    required this.availableButtons,
    this.myParticipation,
    required this.voteClosed,
  });

  TodayActivity copyWith({
    ParticipationInfo? myParticipation,
    bool clearParticipation = false,
  }) {
    return TodayActivity(
      activityId: activityId,
      activityDate: activityDate,
      groupId: groupId,
      groupLabel: groupLabel,
      activityType: activityType,
      isMyGroup: isMyGroup,
      availableButtons: availableButtons,
      myParticipation: clearParticipation
          ? null
          : (myParticipation ?? this.myParticipation),
      voteClosed: voteClosed,
    );
  }

  factory TodayActivity.fromJson(Map<String, dynamic> json) {
    return TodayActivity(
      activityId: json['activityId'],
      activityDate: json['activityDate'],
      groupId: json['groupId'],
      groupLabel: json['groupLabel'],
      activityType: json['activityType'],
      isMyGroup: json['isMyGroup'],
      availableButtons: List<String>.from(json['availableButtons']),
      myParticipation: json['myParticipation'] == null
          ? null
          : ParticipationInfo.fromJson(json['myParticipation']),
      voteClosed: json['voteClosed'],
    );
  }
}
