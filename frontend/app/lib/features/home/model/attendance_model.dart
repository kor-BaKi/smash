import '../../../core/format/person_name.dart';
import 'guarantee_period.dart';

/// 남은 횟수: 서버가 센 값(`remaining`). 앱이 다시 계산하지 않는다
int _remaining(Map<String, dynamic> json) => json['remaining'] as int;

/// 끝난 기간에서 못 채웠을 때만 true이다 (서버가 판정한다)
bool _final(Map<String, dynamic> json) => json['isFinalShortfall'] == true;

class MemberAttendance {
  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final int fulfilled;
  final int guaranteed;
  final int remaining;
  final bool isFinalShortfall;

  MemberAttendance({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.fulfilled,
    required this.guaranteed,
    required this.remaining,
    this.isFinalShortfall = false,
  });

  factory MemberAttendance.fromJson(Map<String, dynamic> json) {
    return MemberAttendance(
      userId: json['userId'],
      name: json['name'],
      distinctName: json['distinctName'] as String?,
      fulfilled: json['fulfilled'],
      guaranteed: json['guaranteed'],
      remaining: _remaining(json),
      isFinalShortfall: _final(json),
    );
  }
}

class GroupAttendance {
  final int groupId;
  final String groupLabel;
  final int guaranteedCount;
  final List<MemberAttendance> members;
  final GuaranteePeriod? period;

  GroupAttendance({
    required this.groupId,
    required this.groupLabel,
    required this.guaranteedCount,
    required this.members,
    this.period,
  });

  /// 부원은 남은 횟수가 많은 순, 같으면 이름순이다
  factory GroupAttendance.fromJson(Map<String, dynamic> json) {
    return GroupAttendance(
      groupId: json['groupId'],
      groupLabel: json['groupLabel'],
      guaranteedCount: json['guaranteedCount'],
      members: [
        for (final m in json['members'] as List) MemberAttendance.fromJson(m),
      ]..sort((a, b) => _byRemaining(a.remaining, a.name, b.remaining, b.name)),
      period: GuaranteePeriod.tryFromJson(json['period']),
    );
  }
}

int _byRemaining(int aLeft, String aName, int bLeft, String bName) =>
    aLeft != bLeft ? bLeft.compareTo(aLeft) : aName.compareTo(bName);

class ShortfallMember {
  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final String groupLabel;
  final int fulfilled;
  final int guaranteed;
  final int remaining;
  final bool isFinalShortfall;
  final GuaranteePeriod? period;

  ShortfallMember({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.groupLabel,
    required this.fulfilled,
    required this.guaranteed,
    required this.remaining,
    this.isFinalShortfall = false,
    this.period,
  });

  factory ShortfallMember.fromJson(Map<String, dynamic> json) {
    return ShortfallMember(
      userId: json['userId'],
      name: json['name'],
      distinctName: json['distinctName'] as String?,
      groupLabel: json['groupLabel'],
      fulfilled: json['fulfilled'],
      guaranteed: json['guaranteed'],
      remaining: _remaining(json),
      isFinalShortfall: _final(json),
      period: GuaranteePeriod.tryFromJson(json['period']),
    );
  }

  /// 남은 횟수가 많은 순, 같으면 이름순
  static List<ShortfallMember> listFromJson(List<dynamic> json) => [
    for (final e in json) ShortfallMember.fromJson(e as Map<String, dynamic>),
  ]..sort((a, b) => _byRemaining(a.remaining, a.name, b.remaining, b.name));
}

class OtherGroupMember {
  final int userId;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final int count;
  final List<OtherGroupActivity> activities;
  final GuaranteePeriod? period;

  OtherGroupMember({
    required this.userId,
    required this.name,
    this.distinctName,
    required this.count,
    required this.activities,
    this.period,
  });

  factory OtherGroupMember.fromJson(Map<String, dynamic> json) {
    return OtherGroupMember(
      userId: json['userId'],
      name: json['name'],
      distinctName: json['distinctName'] as String?,
      count: json['count'],
      activities: (json['activities'] as List)
          .map((a) => OtherGroupActivity.fromJson(a))
          .toList(),
      period: GuaranteePeriod.tryFromJson(json['period']),
    );
  }

  /// 이름순
  static List<OtherGroupMember> listFromJson(List<dynamic> json) => [
    for (final e in json) OtherGroupMember.fromJson(e as Map<String, dynamic>),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

class OtherGroupActivity {
  final int activityId;
  final String date;
  final String groupLabel;

  OtherGroupActivity({
    required this.activityId,
    required this.date,
    required this.groupLabel,
  });

  factory OtherGroupActivity.fromJson(Map<String, dynamic> json) {
    return OtherGroupActivity(
      activityId: json['activityId'],
      date: json['date'],
      groupLabel: json['groupLabel'],
    );
  }
}
