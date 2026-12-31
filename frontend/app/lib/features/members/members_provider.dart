import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/group_api.dart';
import '../../core/api/member_register_api.dart';
import 'member_models.dart';

enum MembersPhase { loading, ready, failed }

class MembersState {
  const MembersState({
    this.phase = MembersPhase.loading,
    this.members = const [],
    this.groups = const [],
    this.unknownStatusCount = 0,
    this.loadError,
  });

  final MembersPhase phase;

  /// 서버가 준 모든 사람 (활동 중이 아닌 사람 포함. 화면에는 [activeMembers]만 보인다)
  final List<MemberSummary> members;
  final List<MemberGroup> groups;

  /// 서버가 약속한 세 가지 상태(ACTIVE, PENDING, REJECTED)가 아닌 사람 수.
  /// 활동 중인지 알 수 없어서 목록에는 넣지 않고, 몇 명이 빠졌는지 화면이 알린다
  final int unknownStatusCount;
  final Object? loadError;

  List<MemberSummary> get activeMembers => [
    for (final m in members)
      if (m.isActive) m,
  ]..sort(compareMembers);

  /// 이름이 같은 부원이 있는데 구분 이름을 정하지 않은 부원 수
  int get needsDistinctNameCount =>
      members.where((m) => m.isActive && m.needsDistinctName).length;

  /// 조 번호 → 조 이름 (행마다 찾지 않고 한 번에 만든다)
  Map<int, String> get groupLabels => {for (final g in groups) g.id: g.label};

  bool containsActive(int id) => members.any((m) => m.id == id && m.isActive);
}

/// 부원 관리 목록: 부원 전체와 조 목록을 서버에서 받는다 (`GET /admin/members`, `GET /groups`).
/// 둘 중 하나라도 못 받으면 실패로 본다 (조 이름 없이 보이면 미배정과 헷갈린다)
class MembersNotifier extends StateNotifier<MembersState> {
  MembersNotifier() : super(const MembersState());

  /// 처음 열거나 "다시 시도"를 누를 때. 불러오는 동안 로딩 화면이 보인다
  Future<void> load() async {
    state = const MembersState();
    await _fetch(keepOnFailure: false);
  }

  /// 당겨서 새로고침, 앱으로 돌아올 때, 상세에서 바꾼 뒤. 화면은 그대로 두고 값만 바꾼다.
  /// 받지 못하면 보이던 목록을 그대로 두고 false를 돌려준다
  Future<bool> refresh() => _fetch(keepOnFailure: true);

  Future<bool> _fetch({required bool keepOnFailure}) async {
    try {
      final results = await Future.wait([
        MemberRegisterApi.getAllMembers(),
        GroupApi.getGroups(),
      ]);
      final members = <MemberSummary>[
        for (final j in results[0])
          if (j is Map<String, dynamic>) ?MemberSummary.tryFromJson(j),
      ];
      final groups = <MemberGroup>[
        for (final j in results[1])
          if (j is Map<String, dynamic>) ?MemberGroup.tryFromJson(j),
      ];
      state = MembersState(
        phase: MembersPhase.ready,
        members: members,
        groups: sortGroups(groups),
        unknownStatusCount: members.where((m) => !m.hasKnownStatus).length,
      );
      return true;
    } catch (e) {
      if (keepOnFailure && state.phase == MembersPhase.ready) return false;
      state = MembersState(phase: MembersPhase.failed, loadError: e);
      return false;
    }
  }
}

final membersProvider = StateNotifierProvider<MembersNotifier, MembersState>(
  (ref) => MembersNotifier(),
);
