import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/member_register_api.dart';
import '../../core/error/error_messages.dart';
import 'waiting_member_models.dart';

enum WaitingPhase { loading, ready, failed }

/// 불합격 처리와 불합격 취소 한 번의 결과
enum WaitingActionResult {
  /// 처리했다
  done,

  /// 서버가 상태가 맞지 않다고 했다 (INVALID_STATUS: 그 사이에 가입했거나 이미 처리됐다). 서버 목록을 다시 받아 맞췄다
  statusChanged,

  /// 그 사람을 찾을 수 없다 (404)
  gone,

  /// 실패했다. 서버 목록을 다시 받아 맞췄다
  failedRechecked,

  /// 실패했고 서버 목록도 받지 못했다
  failedUnverified,

  /// 이미 처리 중이거나 지금 상태에서 할 수 없는 동작이라 아무것도 하지 않았다
  ignored,
}

enum WaitingDeleteResult {
  /// 지웠다 (성공 응답을 받았고, 다시 받은 서버 목록에서 사라진 것도 확인했다)
  done,

  /// 요청은 실패했지만 서버 목록에서 그 사람이 사라져 있었다 (응답만 놓쳤다)
  doneAfterError,

  /// 성공 응답을 받았는데 다시 받은 서버 목록에 그 사람이 그대로 있다 (지워지지 않았다. 화면은 서버 목록을 따른다)
  notRemoved,

  /// 서버가 이미 가입한 부원이라고 했다 (409 MEMBER_NOT_PENDING). 서버는 아무것도 바꾸지 않았다
  notPending,

  /// 서버가 이미 삭제된 계정이라고 했다 (409 ALREADY_DELETED)
  alreadyDeleted,

  /// 서버가 그 지원자를 찾을 수 없다고 했다 (404)
  notFound,

  /// 삭제 요청이 실패했다. 서버 목록을 다시 받아 맞췄다
  failedRechecked,

  /// 삭제 요청이 실패했고 서버 목록도 받지 못했다
  failedUnverified,

  /// 이미 처리 중이거나 목록에 없어서 아무것도 하지 않았다
  ignored,
}

enum WaitingRegisterKind {
  /// 등록했다
  done,

  /// 요청은 실패했지만 서버 목록에 그 학번이 생겨 있었다 (응답만 놓쳤다)
  doneAfterError,

  /// 다른 요청과 겹쳐서 등록되지 않았다 (409 CONCURRENT_REQUEST). 다시 보내면 된다
  concurrent,

  /// 같은 학번의 계정이 이미 있다 (409 ALREADY_REGISTERED)
  alreadyRegistered,

  /// 서버가 입력을 받아들이지 않았다 (400)
  invalidInput,

  /// 실패했고 서버 목록에도 없다 (등록되지 않았다)
  failedRechecked,

  /// 실패했는데 등록됐는지 서버 목록으로 확인하지 못했다
  failedUnverified,

  /// 이미 등록 중이라 아무것도 하지 않았다
  ignored,
}

class WaitingRegisterOutcome {
  const WaitingRegisterOutcome(this.kind, {this.error});

  final WaitingRegisterKind kind;
  final Object? error;
}

class WaitingMembersState {
  const WaitingMembersState({
    this.phase = WaitingPhase.loading,
    this.items = const [],
    this.loadError,
    this.busyIds = const {},
    this.registering = false,
    this.lastError,
  });

  final WaitingPhase phase;
  final List<WaitingMember> items;
  final Object? loadError;

  /// 처리 중인 사람 (이 사람의 처리 메뉴는 열리지 않는다)
  final Set<int> busyIds;
  final bool registering;

  /// 마지막으로 실패한 처리의 오류 (안내 문구를 고르는 데 쓴다)
  final Object? lastError;

  int countOf(WaitingStatus s) => items.where((m) => m.status == s).length;

  WaitingMember? byId(int id) {
    for (final m in items) {
      if (m.id == id) return m;
    }
    return null;
  }

  bool get busy => busyIds.isNotEmpty || registering;

  WaitingMembersState copyWith({
    WaitingPhase? phase,
    List<WaitingMember>? items,
    Object? loadError,
    bool clearLoadError = false,
    Set<int>? busyIds,
    bool? registering,
    Object? lastError,
    bool clearLastError = false,
  }) {
    return WaitingMembersState(
      phase: phase ?? this.phase,
      items: items ?? this.items,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      busyIds: busyIds ?? this.busyIds,
      registering: registering ?? this.registering,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

int? _statusOf(Object e) => e is DioException ? e.response?.statusCode : null;

/// 가입 대기 관리. 서버 호출은 [MemberRegisterApi]와 같은 경로와 값이다:
/// 목록 `GET /admin/members/pending`, 직접 등록 `POST /admin/members`, 불합격 `PATCH /admin/members/{id}/reject`,
/// 취소 `PATCH /admin/members/{id}/restore`, 삭제 `DELETE /admin/members/{id}`.
///
/// 삭제와 직접 등록은 되돌릴 수 없거나 중복을 만들 수 있어서, 끝나면(실패해도) 서버 목록을 다시 받아 실제 상태를 확인한다.
/// 삭제 요청은 보내기 직전에 서버 목록에서 그 사람이 아직 가입 전이나 불합격 상태로 있는지 확인한 뒤에만 보낸다
/// (서버의 삭제는 이미 가입한 부원에게도 통하므로, 그 사이에 가입한 사람을 지우지 않으려는 것이다).
class WaitingMembersNotifier extends StateNotifier<WaitingMembersState> {
  WaitingMembersNotifier() : super(const WaitingMembersState());

  int _seq = 0;

  /// 목록을 받는다. [silent]이면 보이던 내용을 그대로 두고 조용히 바꾼다 (당겨서 새로고침, 앱 복귀)
  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.items.isEmpty) {
      state = state.copyWith(phase: WaitingPhase.loading, clearLoadError: true);
    }
    try {
      final items = await _fetch();
      if (seq != _seq) return;
      state = state.copyWith(
        phase: WaitingPhase.ready,
        items: items,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (!(silent && state.phase == WaitingPhase.ready)) {
        state = state.copyWith(phase: WaitingPhase.failed, loadError: e);
      }
    }
  }

  Future<void> refresh() => load(silent: true);

  Future<List<WaitingMember>> _fetch() async {
    final data = await MemberRegisterApi.getPendingApplicants();
    return [
      for (final e in data)
        ?WaitingMember.tryFromJson(e as Map<String, dynamic>),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// 목록만 다시 받아 맞춘다. 받았으면 true
  Future<bool> _reload() async {
    final seq = ++_seq;
    try {
      final items = await _fetch();
      if (seq != _seq) return true;
      state = state.copyWith(
        phase: WaitingPhase.ready,
        items: items,
        clearLoadError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _setBusy(int id, bool busy) {
    final next = {...state.busyIds};
    busy ? next.add(id) : next.remove(id);
    state = state.copyWith(busyIds: next);
  }

  /// 불합격 처리 (가입 전 계정만. 가입이 막힌다). 확인은 부르는 쪽이 먼저 받는다
  Future<WaitingActionResult> reject(int id) =>
      _act(id, WaitingStatus.beforeSignup, () => MemberRegisterApi.reject(id));

  /// 불합격 취소 (불합격 계정만. 가입 전 상태로 돌아온다)
  Future<WaitingActionResult> restore(int id) =>
      _act(id, WaitingStatus.rejected, () => MemberRegisterApi.restore(id));

  Future<WaitingActionResult> _act(
    int id,
    WaitingStatus required,
    Future<void> Function() request,
  ) async {
    final member = state.byId(id);
    if (member == null ||
        member.status != required ||
        state.busyIds.contains(id)) {
      return WaitingActionResult.ignored;
    }
    state = state.copyWith(clearLastError: true);
    _setBusy(id, true);
    Object? error;
    try {
      await request();
    } catch (e) {
      error = e;
    }
    final reloaded = await _reload();
    _setBusy(id, false);
    if (error == null) return WaitingActionResult.done;
    state = state.copyWith(lastError: error);
    if (ErrorMessages.isConcurrent(error)) {
      return WaitingActionResult.failedRechecked;
    }
    final status = _statusOf(error);
    if (status == 404) return WaitingActionResult.gone;
    if (status == 400 && ErrorMessages.codeOf(error) == 'INVALID_STATUS') {
      return WaitingActionResult.statusChanged;
    }
    return reloaded
        ? WaitingActionResult.failedRechecked
        : WaitingActionResult.failedUnverified;
  }

  /// 삭제 (되돌릴 수 없다). 확인은 부르는 쪽이 먼저 받는다.
  /// 가입 대기 전용 삭제 API(`DELETE /admin/members/pending/{id}`)를 쓴다. 서버가 가입 전, 불합격 계정만 지우고 활동 중인 부원,
  /// 이미 삭제된 계정, 없는 계정은 아무것도 바꾸지 않고 오류 코드로 거절하므로 앱이 삭제 전에 목록을 다시 받아 막을 필요가 없다.
  /// 끝나면(성공이든 실패든) 서버 목록을 다시 받아 화면을 서버 값에 맞춘다
  Future<WaitingDeleteResult> delete(int id) async {
    if (state.byId(id) == null || state.busyIds.contains(id)) {
      return WaitingDeleteResult.ignored;
    }
    state = state.copyWith(clearLastError: true);
    _setBusy(id, true);
    try {
      Object? error;
      try {
        await MemberRegisterApi.deletePendingMember(id);
      } catch (e) {
        error = e;
      }
      final reloaded = await _reload();
      if (error == null) {
        // 성공 응답이어도 서버 목록에 그대로 있으면 지워진 것이 아니다 (화면은 다시 받은 목록을 그린다)
        if (reloaded && state.byId(id) != null) {
          return WaitingDeleteResult.notRemoved;
        }
        return WaitingDeleteResult.done;
      }
      final code = ErrorMessages.codeOf(error);
      final status = _statusOf(error);
      if (status == 409 && code == 'MEMBER_NOT_PENDING') {
        return WaitingDeleteResult.notPending;
      }
      if (status == 409 && code == 'ALREADY_DELETED') {
        return WaitingDeleteResult.alreadyDeleted;
      }
      if (status == 404) return WaitingDeleteResult.notFound;
      state = state.copyWith(lastError: error);
      if (reloaded && state.byId(id) == null) {
        return WaitingDeleteResult.doneAfterError;
      }
      return reloaded || ErrorMessages.isConcurrent(error)
          ? WaitingDeleteResult.failedRechecked
          : WaitingDeleteResult.failedUnverified;
    } finally {
      _setBusy(id, false);
    }
  }

  /// 한 명 직접 등록. 이미 등록 중이면 다시 보내지 않는다. 끝나면 서버 목록을 받아 등록됐는지 확인한다
  Future<WaitingRegisterOutcome> register(WaitingRegisterInput input) async {
    if (state.registering) {
      return const WaitingRegisterOutcome(WaitingRegisterKind.ignored);
    }
    state = state.copyWith(registering: true);
    try {
      Object? error;
      try {
        await MemberRegisterApi.registerOne(
          name: input.name,
          studentNo: input.studentNo,
          department: input.department,
          phone: input.phone,
        );
      } catch (e) {
        error = e;
      }
      final reloaded = await _reload();
      if (error == null) {
        return const WaitingRegisterOutcome(WaitingRegisterKind.done);
      }
      if (ErrorMessages.isConcurrent(error)) {
        return WaitingRegisterOutcome(
          WaitingRegisterKind.concurrent,
          error: error,
        );
      }
      final status = _statusOf(error);
      if (status == 409) {
        return WaitingRegisterOutcome(
          WaitingRegisterKind.alreadyRegistered,
          error: error,
        );
      }
      if (status == 400) {
        return WaitingRegisterOutcome(
          WaitingRegisterKind.invalidInput,
          error: error,
        );
      }
      if (reloaded && state.items.any((m) => m.studentNo == input.studentNo)) {
        return const WaitingRegisterOutcome(WaitingRegisterKind.doneAfterError);
      }
      return WaitingRegisterOutcome(
        reloaded
            ? WaitingRegisterKind.failedRechecked
            : WaitingRegisterKind.failedUnverified,
        error: error,
      );
    } finally {
      state = state.copyWith(registering: false);
    }
  }
}

final waitingMembersProvider =
    StateNotifierProvider.autoDispose<
      WaitingMembersNotifier,
      WaitingMembersState
    >((ref) => WaitingMembersNotifier());
