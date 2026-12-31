import 'dart:async';

import '../../features/home/provider/profile_data_source.dart';
import '../../features/members/member_models.dart';

/// 갤러리와 테스트가 쓰는 가짜 내 정보 데이터. 서버와 기기 앱 정보를 건드리지 않는다.
///
/// - 알림 설정 읽기: [settings]를 돌려주고, [loadError]가 있으면 실패하고, [neverLoads]이면 끝나지 않는다 (오래 걸리는 모습)
/// - 조 목록: [groups]를 돌려주고, [groupsError]면 실패하고, [groupsNeverLoad]면 끝나지 않는다
/// - 저장: 받은 값을 [saved]에 쌓고, [saveError]가 있으면 실패한다
class FakeProfileDataSource implements ProfileDataSource {
  FakeProfileDataSource({
    this.settings = const NotificationSettings(),
    this.loadError = false,
    this.saveError = false,
    this.neverLoads = false,
    this.version = '1.2.3',
    this.groups = defaultGroups,
    this.groupsError = false,
    this.groupsNeverLoad = false,
  });

  static const defaultGroups = [
    MemberGroup(id: 2, label: '월 3-5시'),
    MemberGroup(id: 1, label: '금 1-3시'),
  ];

  List<MemberGroup> groups;
  bool groupsError;
  bool groupsNeverLoad;
  int groupCalls = 0;

  NotificationSettings settings;
  bool loadError;
  bool saveError;
  bool neverLoads;
  String version;

  int loadCalls = 0;
  final List<NotificationSettings> saved = [];

  @override
  Future<NotificationSettings> loadNotificationSettings() async {
    loadCalls++;
    if (neverLoads) return Completer<NotificationSettings>().future;
    if (loadError) throw Exception('network');
    return settings;
  }

  @override
  Future<void> saveNotificationSettings(NotificationSettings next) async {
    saved.add(next);
    if (saveError) throw Exception('network');
  }

  @override
  Future<String> loadAppVersion() async => version;

  @override
  Future<List<MemberGroup>> loadGroups() async {
    groupCalls++;
    if (groupsNeverLoad) return Completer<List<MemberGroup>>().future;
    if (groupsError) throw Exception('network');
    return groups;
  }
}
