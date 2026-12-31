import '../../features/groups/group_messages.dart';
import '../../features/groups/group_models.dart';
import '../../features/groups/groups_provider.dart';

Future<bool> _noRefresh() async => true;

/// 갤러리와 테스트가 쓰는 가짜 조 관리 쓰기. 서버를 건드리지 않고 호출만 기록한다
class FakeGroupActions extends GroupActions {
  FakeGroupActions({this.result = const GroupActionResult.ok()})
    : super(_noRefresh);

  GroupActionResult result;
  final List<String> calls = [];

  GroupActionResult _record(String call) {
    calls.add(call);
    return result;
  }

  static GroupActionResult error(GroupErrorKind kind) =>
      GroupActionResult.failed(kind);

  @override
  Future<GroupActionResult> createGroups(
    List<GroupSlot> slots,
  ) async => _record(
    'createGroups ${[for (final s in slots) '${s.dayOfWeek}/${s.timeSlot}'].join(',')}',
  );

  @override
  Future<GroupActionResult> setLeader(int groupId, int userId) async =>
      _record('setLeader $groupId $userId');

  @override
  Future<GroupActionResult> clearLeader(int groupId) async =>
      _record('clearLeader $groupId');

  @override
  Future<GroupActionResult> setViceLeader(int groupId, int userId) async =>
      _record('setViceLeader $groupId $userId');

  @override
  Future<GroupActionResult> setLeaderAndMove(
    int groupId,
    int userId, {
    required bool vice,
  }) async => _record(
    '${vice ? 'setViceLeaderAndMove' : 'setLeaderAndMove'} $groupId $userId',
  );

  @override
  Future<GroupActionResult> clearViceLeader(int groupId) async =>
      _record('clearViceLeader $groupId');

  @override
  Future<GroupActionResult> releaseMember(int userId) async =>
      _record('releaseMember $userId');
}
