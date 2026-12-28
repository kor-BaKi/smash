import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/api/group_api.dart';
import '../../../core/api/notification_setting_api.dart';
import '../../members/member_models.dart';

/// 알림 설정 세 가지 (서버가 모르는 값은 켜짐으로 본다. 옛 설정 화면과 같다)
class NotificationSettings {
  const NotificationSettings({
    this.poll = true,
    this.settlement = true,
    this.activity = true,
  });

  final bool poll;
  final bool settlement;
  final bool activity;

  NotificationSettings copyWith({
    bool? poll,
    bool? settlement,
    bool? activity,
  }) => NotificationSettings(
    poll: poll ?? this.poll,
    settlement: settlement ?? this.settlement,
    activity: activity ?? this.activity,
  );

  @override
  bool operator ==(Object other) =>
      other is NotificationSettings &&
      other.poll == poll &&
      other.settlement == settlement &&
      other.activity == activity;

  @override
  int get hashCode => Object.hash(poll, settlement, activity);
}

/// 내 정보 화면이 서버와 기기에서 읽고 쓰는 것. 갤러리와 테스트가 바꿔 끼워서 서버 없이 화면을 본다.
abstract class ProfileDataSource {
  /// 알림 설정을 읽는다. 실패하면 예외를 던진다
  Future<NotificationSettings> loadNotificationSettings();

  /// 알림 설정 세 가지를 모두 보낸다 (옛 설정 화면과 같다). 실패하면 예외를 던진다
  Future<void> saveNotificationSettings(NotificationSettings settings);

  /// 앱 버전 (기기에서 읽는다. 서버 호출 아님)
  Future<String> loadAppVersion();

  /// 만들어진 조 (`GET /groups`): 내 조 번호로 조 이름을 찾는다. 실패하면 예외를 던진다
  Future<List<MemberGroup>> loadGroups();
}

/// 실제 구현: `GET /notification/setting`, `PUT /notification/setting`, `GET /groups`, 기기의 앱 정보
class ApiProfileDataSource implements ProfileDataSource {
  const ApiProfileDataSource();

  @override
  Future<NotificationSettings> loadNotificationSettings() async {
    final setting = await NotificationSettingApi.getSetting();
    return NotificationSettings(
      poll: setting['pollNotification'] ?? true,
      settlement: setting['settlementNotification'] ?? true,
      activity: setting['activityNotification'] ?? true,
    );
  }

  @override
  Future<void> saveNotificationSettings(NotificationSettings settings) async {
    await NotificationSettingApi.updateSetting(
      pollNotification: settings.poll,
      settlementNotification: settings.settlement,
      activityNotification: settings.activity,
    );
  }

  @override
  Future<String> loadAppVersion() async =>
      (await PackageInfo.fromPlatform()).version;

  @override
  Future<List<MemberGroup>> loadGroups() async => [
    for (final j in await GroupApi.getGroups())
      if (j is Map<String, dynamic>) ?MemberGroup.tryFromJson(j),
  ];
}

final profileDataSourceProvider = Provider<ProfileDataSource>(
  (ref) => const ApiProfileDataSource(),
);
