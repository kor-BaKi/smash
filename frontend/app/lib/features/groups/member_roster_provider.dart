import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/group_api.dart';
import 'roster_models.dart';

/// 부원용 조 편성표의 상태. 셋 다 비어 있으면 처음 받는 중이다
class MemberRosterState {
  const MemberRosterState({this.data, this.error});

  final RosterData? data;

  /// 처음 받지 못한 이유 (받아 둔 표가 있으면 새로고침에 실패해도 표를 그대로 둔다)
  final Object? error;
}

/// 부원용 조 편성표를 서버에서 받는다 (`GET /groups/roster`). 화면을 열 때마다 새로 받는다
class MemberRosterNotifier extends StateNotifier<MemberRosterState> {
  MemberRosterNotifier() : super(const MemberRosterState());

  /// 처음 열거나 "다시 시도"를 누를 때
  Future<void> load() async {
    state = const MemberRosterState();
    await refresh();
  }

  /// 받지 못하면 보이던 표를 그대로 두고 false를 돌려준다
  Future<bool> refresh() async {
    try {
      final data = buildMemberRoster(await GroupApi.getRoster());
      if (mounted) state = MemberRosterState(data: data);
      return true;
    } catch (e) {
      if (mounted && state.data == null) state = MemberRosterState(error: e);
      return false;
    }
  }
}

final memberRosterProvider =
    StateNotifierProvider.autoDispose<MemberRosterNotifier, MemberRosterState>(
      (ref) => MemberRosterNotifier(),
    );
