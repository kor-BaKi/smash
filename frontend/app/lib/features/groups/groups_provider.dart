import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/assignment_api.dart';
import '../../core/api/group_api.dart';
import '../../core/api/member_register_api.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'group_models.dart';

/// 조 관리의 쓰기 한 번의 결과
class GroupActionResult {
  const GroupActionResult.ok() : error = null;
  const GroupActionResult.failed(GroupErrorKind this.error);

  /// 실패한 이유 (성공이면 null)
  final GroupErrorKind? error;
  bool get ok => error == null;
}

/// 조 관리의 서버 쓰기 (조 만들기, 조장/부조장 지정과 해제, 조에서 빼기).
/// 쓰기가 끝나면(실패하거나 결과를 알 수 없어도) 부원과 조를 서버에서 다시 받아 화면을 맞춘다
class GroupActions {
  const GroupActions(this.refresh);

  final Future<bool> Function() refresh;

  Future<GroupActionResult> _run(Future<void> Function() call) async {
    Object? error;
    try {
      await call();
    } catch (e) {
      error = e;
    }
    await refresh();
    return error == null
        ? const GroupActionResult.ok()
        : GroupActionResult.failed(groupErrorKindOf(error));
  }

  Future<GroupActionResult> createGroups(List<GroupSlot> slots) => _run(
    () => GroupApi.createGroups([
      for (final s in slots) {'dayOfWeek': s.dayOfWeek, 'timeSlot': s.timeSlot},
    ]),
  );

  Future<GroupActionResult> setLeader(int groupId, int userId) =>
      _run(() => GroupApi.assignLeader(groupId, userId));

  Future<GroupActionResult> clearLeader(int groupId) =>
      _run(() => GroupApi.removeLeader(groupId));

  Future<GroupActionResult> setViceLeader(int groupId, int userId) =>
      _run(() => MemberRegisterApi.assignViceLeader(groupId, userId));

  Future<GroupActionResult> clearViceLeader(int groupId) =>
      _run(() => MemberRegisterApi.removeViceLeader(groupId));

  /// 조에서 빼기 (조가 없는 상태로). 그 조의 조장/부조장이면 서버가 그 자리도 비운다
  Future<GroupActionResult> releaseMember(int userId) =>
      _run(() => AssignmentApi.releaseMember(userId));
}

final groupActionsProvider = Provider<GroupActions>(
  (ref) => GroupActions(() => ref.read(membersProvider.notifier).refresh()),
);
