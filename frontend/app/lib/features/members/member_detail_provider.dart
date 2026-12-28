import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/assignment_api.dart';
import '../../core/api/member_register_api.dart';
import '../home/provider/auth_provider.dart';
import 'member_messages.dart';
import 'member_models.dart';
import 'members_provider.dart';

enum MemberDetailPhase { loading, ready, failed, gone }

/// 정보 수정, 조 바꾸기, 권한 바꾸기, 메모 추가와 삭제 한 번의 결과
enum MemberActionResult {
  /// 처리했다
  done,

  /// 그 부원을 찾을 수 없다 (404). 이미 삭제됐을 수 있다
  gone,

  /// 마지막 임원이라 부원으로 바꿀 수 없다 (400 LAST_ADMIN)
  lastAdmin,

  /// 내 계정이라 앱이 막았다 (서버로 보내지 않았다)
  self,

  /// 실패했다. 서버 값을 다시 받아 화면을 맞췄다
  failed,

  /// 이미 처리 중이거나 지금 할 수 없는 동작이라 아무것도 하지 않았다
  ignored,
}

enum MemberDeleteResult {
  /// 지웠다 (성공 응답을 받았고, 다시 받은 목록에서 사라진 것도 확인했다)
  done,

  /// 성공 응답을 받았는데 다시 받은 목록에 그 사람이 그대로 있다 (지워지지 않았다)
  notRemoved,

  /// 마지막 임원이라 지울 수 없다 (400 LAST_ADMIN)
  lastAdmin,

  /// 내 계정이다 (400 INVALID_REQUEST 또는 앱이 먼저 막았다)
  self,

  /// 이미 삭제됐거나 없는 부원이다 (404)
  notFound,

  /// 실패했다
  failed,

  /// 이미 처리 중이라 아무것도 하지 않았다
  ignored,
}

class MemberDetailState {
  const MemberDetailState({
    this.phase = MemberDetailPhase.loading,
    this.detail,
    this.loadError,
    this.savingInfo = false,
    this.changingGroup = false,
    this.changingRole = false,
    this.savingDistinctName = false,
    this.deleting = false,
    this.addingNote = false,
    this.deletingNoteIds = const {},
    this.lastError,
  });

  final MemberDetailPhase phase;
  final MemberDetail? detail;
  final Object? loadError;
  final bool savingInfo;
  final bool changingGroup;
  final bool changingRole;
  final bool savingDistinctName;
  final bool deleting;
  final bool addingNote;
  final Set<int> deletingNoteIds;

  /// 마지막으로 실패한 처리의 오류 (안내 문구를 고르는 데 쓴다)
  final Object? lastError;

  bool get busy =>
      savingInfo ||
      changingGroup ||
      changingRole ||
      savingDistinctName ||
      deleting;

  MemberDetailState copyWith({
    MemberDetailPhase? phase,
    MemberDetail? detail,
    Object? loadError,
    bool clearLoadError = false,
    bool? savingInfo,
    bool? changingGroup,
    bool? changingRole,
    bool? savingDistinctName,
    bool? deleting,
    bool? addingNote,
    Set<int>? deletingNoteIds,
    Object? lastError,
    bool clearLastError = false,
  }) => MemberDetailState(
    phase: phase ?? this.phase,
    detail: detail ?? this.detail,
    loadError: clearLoadError ? null : (loadError ?? this.loadError),
    savingInfo: savingInfo ?? this.savingInfo,
    changingGroup: changingGroup ?? this.changingGroup,
    changingRole: changingRole ?? this.changingRole,
    savingDistinctName: savingDistinctName ?? this.savingDistinctName,
    deleting: deleting ?? this.deleting,
    addingNote: addingNote ?? this.addingNote,
    deletingNoteIds: deletingNoteIds ?? this.deletingNoteIds,
    lastError: clearLastError ? null : (lastError ?? this.lastError),
  );
}

/// 부원 한 명의 상세와 처리. 서버 호출은 [MemberRegisterApi]와 [AssignmentApi]를 쓴다.
///
/// - 처리가 끝나면(실패해도) 서버 값을 다시 받아 화면을 맞추고, 목록도 다시 받게 한다
/// - 내 계정(selfId)은 권한 바꾸기와 삭제를 서버로 보내지 않는다 (서버는 허용하지만 앱이 막는 정책)
class MemberDetailNotifier extends StateNotifier<MemberDetailState> {
  MemberDetailNotifier(this.id, {this.selfId, this.reloadList, this.listHas})
    : super(const MemberDetailState());

  final int id;
  final int? selfId;

  /// 목록을 서버에서 다시 받는다 (받았으면 true)
  final Future<bool> Function()? reloadList;

  /// 지금 목록에 활동 중인 그 사람이 있는가
  final bool Function(int id)? listHas;

  bool get isSelf => selfId != null && selfId == id;

  Future<void> load() async {
    state = const MemberDetailState();
    await _reload();
  }

  Future<bool> refresh() => _reload();

  Future<bool> _reload() async {
    try {
      final json = await MemberRegisterApi.getMember(id);
      final detail = MemberDetail.tryFromJson(json);
      if (detail == null) throw const FormatException('member detail');
      state = state.copyWith(
        phase: MemberDetailPhase.ready,
        detail: detail,
        clearLoadError: true,
      );
      return true;
    } catch (e) {
      if (MemberMessages.statusOf(e) == 404) {
        state = state.copyWith(phase: MemberDetailPhase.gone, loadError: e);
      } else if (state.detail == null) {
        state = state.copyWith(phase: MemberDetailPhase.failed, loadError: e);
      }
      return false;
    }
  }

  bool get _canAct => state.detail != null && !state.busy;

  /// 학과와 전화번호 수정. 바꾸지 않을 칸은 null로 두면 서버로 보내지 않는다 (서버는 null이면 그대로 두고, 빈 글자면 지운다)
  Future<MemberActionResult> saveInfo({
    String? department,
    String? phone,
  }) async {
    if (!_canAct || (department == null && phone == null)) {
      return MemberActionResult.ignored;
    }
    state = state.copyWith(savingInfo: true, clearLastError: true);
    Object? error;
    try {
      await MemberRegisterApi.updateMemberInfo(
        id,
        department: department,
        phone: phone,
      );
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(savingInfo: false, lastError: error);
    _changed();
    return _resultOf(error);
  }

  /// 구분 이름을 정하거나 고친다. null이면 지운다. 모든 부원에게 보이는 값이라 목록도 다시 받는다
  Future<MemberActionResult> setDistinctName(String? value) async {
    if (!_canAct) return MemberActionResult.ignored;
    state = state.copyWith(savingDistinctName: true, clearLastError: true);
    Object? error;
    try {
      value == null
          ? await MemberRegisterApi.clearDistinctName(id)
          : await MemberRegisterApi.setDistinctName(id, value);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(savingDistinctName: false, lastError: error);
    _changed();
    return _resultOf(error);
  }

  /// 조 바꾸기 (조를 비우는 기능은 서버에 없다)
  Future<MemberActionResult> changeGroup(int groupId) async {
    if (!_canAct) return MemberActionResult.ignored;
    state = state.copyWith(changingGroup: true, clearLastError: true);
    Object? error;
    try {
      await AssignmentApi.assignMember(id, groupId);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(changingGroup: false, lastError: error);
    _changed();
    return _resultOf(error);
  }

  /// 임원으로 지정하거나 부원으로 바꾼다. 이미 그 권한이면 아무것도 하지 않는다 (확인은 부르는 쪽이 먼저 받는다)
  Future<MemberActionResult> setAdmin(bool admin) async {
    final detail = state.detail;
    if (detail == null || state.busy || detail.isAdmin == admin) {
      return MemberActionResult.ignored;
    }
    if (isSelf) return MemberActionResult.self;
    state = state.copyWith(changingRole: true, clearLastError: true);
    Object? error;
    try {
      await MemberRegisterApi.changeRole(id, admin ? 'ADMIN' : 'MEMBER');
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(changingRole: false, lastError: error);
    _changed();
    return _resultOf(error);
  }

  Future<MemberActionResult> addNote(String content) async {
    final text = content.trim();
    if (text.isEmpty || state.addingNote || state.detail == null) {
      return MemberActionResult.ignored;
    }
    state = state.copyWith(addingNote: true, clearLastError: true);
    Object? error;
    try {
      await MemberRegisterApi.addNote(id, text);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(addingNote: false, lastError: error);
    return _resultOf(error);
  }

  /// 메모 삭제 (확인은 부르는 쪽이 먼저 받는다)
  Future<MemberActionResult> deleteNote(int noteId) async {
    if (state.deletingNoteIds.contains(noteId) || state.detail == null) {
      return MemberActionResult.ignored;
    }
    state = state.copyWith(
      deletingNoteIds: {...state.deletingNoteIds, noteId},
      clearLastError: true,
    );
    Object? error;
    try {
      await MemberRegisterApi.deleteNote(noteId);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(
      deletingNoteIds: {...state.deletingNoteIds}..remove(noteId),
      lastError: error,
    );
    return _resultOf(error);
  }

  /// 부원 삭제 (되돌릴 수 없는 익명화. 확인은 부르는 쪽이 먼저 받는다).
  /// 성공 응답을 받아도 다시 받은 목록에 그 사람이 남아 있으면 [MemberDeleteResult.notRemoved]이다
  Future<MemberDeleteResult> deleteMember() async {
    if (state.detail == null || state.busy) return MemberDeleteResult.ignored;
    if (isSelf) return MemberDeleteResult.self;
    state = state.copyWith(deleting: true, clearLastError: true);
    Object? error;
    try {
      await MemberRegisterApi.deleteMember(id);
    } catch (e) {
      error = e;
    }
    if (error == null) {
      final listed = await reloadList?.call() ?? false;
      if (listed && (listHas?.call(id) ?? false)) {
        await _reload();
        state = state.copyWith(deleting: false);
        return MemberDeleteResult.notRemoved;
      }
      state = state.copyWith(deleting: false);
      return MemberDeleteResult.done;
    }
    final code = MemberMessages.codeOf(error);
    final status = MemberMessages.statusOf(error);
    final MemberDeleteResult result;
    if (code == 'LAST_ADMIN') {
      result = MemberDeleteResult.lastAdmin;
    } else if (status == 400 && code == 'INVALID_REQUEST') {
      result = MemberDeleteResult.self;
    } else if (status == 404) {
      result = MemberDeleteResult.notFound;
    } else {
      result = MemberDeleteResult.failed;
    }
    await _reload();
    state = state.copyWith(deleting: false, lastError: error);
    return result;
  }

  MemberActionResult _resultOf(Object? error) {
    if (error == null) return MemberActionResult.done;
    if (MemberMessages.codeOf(error) == 'LAST_ADMIN') {
      return MemberActionResult.lastAdmin;
    }
    if (MemberMessages.statusOf(error) == 404) return MemberActionResult.gone;
    return MemberActionResult.failed;
  }

  void _changed() {
    reloadList?.call();
  }
}

final memberDetailProvider = StateNotifierProvider.autoDispose
    .family<MemberDetailNotifier, MemberDetailState, int>((ref, id) {
      return MemberDetailNotifier(
        id,
        selfId: ref.read(authProvider).user?.id,
        reloadList: () => ref.exists(membersProvider)
            ? ref.read(membersProvider.notifier).refresh()
            : Future.value(false),
        listHas: (id) =>
            ref.exists(membersProvider) &&
            ref.read(membersProvider).containsActive(id),
      );
    });
