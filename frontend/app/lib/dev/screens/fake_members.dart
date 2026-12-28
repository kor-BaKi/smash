import '../../features/members/member_detail_provider.dart';
import '../../features/members/members_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 부원 목록. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다
class FakeMembersNotifier extends MembersNotifier {
  FakeMembersNotifier({MembersState initial = const MembersState()}) {
    state = initial;
  }

  final List<String> calls = [];
  bool refreshResult = true;

  @override
  Future<void> load() async {
    calls.add('load');
  }

  @override
  Future<bool> refresh() async {
    calls.add('refresh');
    return refreshResult;
  }
}

/// 갤러리와 테스트가 쓰는 가짜 부원 상세. 처리는 호출만 기록하고 정해 둔 결과를 돌려준다
class FakeMemberDetailNotifier extends MemberDetailNotifier {
  FakeMemberDetailNotifier(
    super.id, {
    MemberDetailState initial = const MemberDetailState(),
    super.selfId,
    this.actionResult = MemberActionResult.done,
    this.deleteResult = MemberDeleteResult.done,
    this.failure,
  }) {
    state = initial;
  }

  MemberActionResult actionResult;
  MemberDeleteResult deleteResult;

  /// 실패 결과일 때 안내 문구를 고르는 오류
  Object? failure;
  final List<String> calls = [];

  @override
  Future<void> load() async {
    calls.add('load');
  }

  @override
  Future<bool> refresh() async {
    calls.add('refresh');
    return true;
  }

  MemberActionResult _act(String call) {
    calls.add(call);
    if (actionResult == MemberActionResult.failed) {
      state = state.copyWith(lastError: failure);
    }
    return actionResult;
  }

  @override
  Future<MemberActionResult> saveInfo({
    String? department,
    String? phone,
  }) async => _act('saveInfo department=$department phone=$phone');

  @override
  Future<MemberActionResult> setDistinctName(String? value) async =>
      _act('setDistinctName $value');

  @override
  Future<MemberActionResult> changeGroup(int groupId) async =>
      _act('changeGroup $groupId');

  @override
  Future<MemberActionResult> setAdmin(bool admin) async {
    if (isSelf) return MemberActionResult.self;
    return _act('setAdmin $admin');
  }

  @override
  Future<MemberActionResult> addNote(String content) async =>
      _act('addNote $content');

  @override
  Future<MemberActionResult> deleteNote(int noteId) async =>
      _act('deleteNote $noteId');

  @override
  Future<MemberDeleteResult> deleteMember() async {
    if (isSelf) return MemberDeleteResult.self;
    calls.add('deleteMember');
    return deleteResult;
  }
}
