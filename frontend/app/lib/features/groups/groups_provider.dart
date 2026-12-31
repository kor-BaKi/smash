import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/assignment_api.dart';
import '../../core/api/group_api.dart';
import '../../core/api/member_register_api.dart';
import '../dues_member/dues_member_provider.dart';
import '../home/provider/auth_provider.dart';
import '../home/provider/guarantee_revision.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'group_models.dart';

/// 조장 지정과 조 옮기기 중 하나만 됐을 때, 된 쪽
enum LeaderMoveDone { assigned, moved }

/// 조 관리의 쓰기 한 번의 결과
class GroupActionResult {
  const GroupActionResult.ok() : error = null, partly = null;
  const GroupActionResult.failed(GroupErrorKind this.error) : partly = null;
  const GroupActionResult.partly(
    GroupErrorKind this.error,
    LeaderMoveDone this.partly,
  );

  /// 실패한 이유 (성공이면 null)
  final GroupErrorKind? error;

  /// 지정과 옮기기 중 하나만 됐으면 된 쪽 (둘 다 됐거나 둘 다 안 됐으면 null)
  final LeaderMoveDone? partly;
  bool get ok => error == null;
}

/// 조 관리의 서버 쓰기 (조 만들기, 조장/부조장 지정과 해제, 조에서 빼기).
/// 쓰기가 끝나면(실패하거나 결과를 알 수 없어도) 부원과 조를 서버에서 다시 받아 화면을 맞춘다
class GroupActions {
  const GroupActions(this.refresh, {this.read, this.onMoved});

  final Future<bool> Function() refresh;

  /// 지금 앱이 가진 부원과 조 ([refresh] 뒤에 서버 값으로 결과를 확인할 때 쓴다)
  final MembersState Function()? read;

  /// 부원의 조가 바뀌었다: 회비와 출석처럼 조 기준으로 달라지는 화면이 새로 받게 한다
  final void Function(int userId)? onMoved;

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

  /// 조장(부조장)으로 지정하고 이 조로 옮긴다. 요청이 둘이라 하나만 될 수 있다.
  ///
  /// - 지정을 먼저 한다: 지정이 거절되면 옮기지 않는다 (회비 기준이 까닭 없이 바뀌지 않게)
  /// - 끝나면 서버 값을 다시 받아 실제로 무엇이 됐는지 본다. 다시 받지 못했으면 요청의 결과로 판단한다
  Future<GroupActionResult> setLeaderAndMove(
    int groupId,
    int userId, {
    required bool vice,
  }) async {
    var assigned = false;
    var moved = false;
    Object? error;
    try {
      vice
          ? await MemberRegisterApi.assignViceLeader(groupId, userId)
          : await GroupApi.assignLeader(groupId, userId);
      assigned = true;
      await AssignmentApi.assignMember(userId, groupId);
      moved = true;
    } catch (e) {
      error = e;
    }
    final fresh = await refresh();
    final now = fresh ? read?.call() : null;
    if (now != null) {
      assigned = now.groups.any(
        (g) =>
            g.id == groupId &&
            (vice ? g.viceLeaderUserId : g.leaderUserId) == userId,
      );
      moved = now.members.any((m) => m.id == userId && m.groupId == groupId);
    }
    if (moved) onMoved?.call(userId);
    if (assigned && moved) return const GroupActionResult.ok();
    final kind = error == null
        ? GroupErrorKind.failed
        : groupErrorKindOf(error);
    if (assigned) {
      return GroupActionResult.partly(kind, LeaderMoveDone.assigned);
    }
    if (moved) return GroupActionResult.partly(kind, LeaderMoveDone.moved);
    return GroupActionResult.failed(kind);
  }

  /// 조에서 빼기 (조가 없는 상태로). 그 조의 조장/부조장이면 서버가 그 자리도 비운다
  Future<GroupActionResult> releaseMember(int userId) =>
      _run(() => AssignmentApi.releaseMember(userId));
}

final groupActionsProvider = Provider<GroupActions>(
  (ref) => GroupActions(
    () => ref.read(membersProvider.notifier).refresh(),
    read: () => ref.read(membersProvider),
    onMoved: (userId) {
      // 활동 횟수를 보이는 화면(일정, 출석 현황)이 듣고 다시 받는다. 회비 화면은 열 때마다 새로 받는다
      ref.read(guaranteeRevisionProvider.notifier).bump();
      if (ref.read(authProvider).user?.id != userId) return;
      // 내 조가 바뀌었다: 홈의 회비 카드와 내 정보의 조
      ref.read(authProvider.notifier).refreshUser();
      ref.read(myDuesProvider.notifier).load(force: true);
    },
  ),
);
