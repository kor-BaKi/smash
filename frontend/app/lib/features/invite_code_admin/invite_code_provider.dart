import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'invite_code_messages.dart';
import 'invite_code_models.dart';
import 'invite_code_remote.dart';

enum InvitePhase { loading, failed, ready }

/// 지금 하고 있는 쓰기
enum InviteBusy { none, creating, toggling }

/// 화면에 남아 있는 쓰기 오류 (새 시도나 성공에서 지워진다)
class InviteError {
  const InviteError(this.kind, this.op);

  final InviteErrorKind kind;
  final InviteOp op;

  String get message => InviteMessages.forError(kind, op);
}

class InviteCodeState {
  const InviteCodeState({
    this.phase = InvitePhase.loading,
    this.code,
    this.busy = InviteBusy.none,
    this.pendingActive,
    this.error,
  });

  final InvitePhase phase;

  /// 서버에 있는 가입코드 (없으면 null)
  final InviteCode? code;
  final InviteBusy busy;

  /// 켜고 끄는 요청이 가는 동안 스위치에 보이는 값 (끝나면 null)
  final bool? pendingActive;
  final InviteError? error;

  /// 스위치와 상태 칩에 보이는 값
  bool get shownActive => pendingActive ?? code?.isActive ?? false;

  InviteCodeState copyWith({
    InvitePhase? phase,
    InviteCode? code,
    bool clearCode = false,
    InviteBusy? busy,
    bool? pendingActive,
    bool clearPending = false,
    InviteError? error,
    bool clearError = false,
  }) => InviteCodeState(
    phase: phase ?? this.phase,
    code: clearCode ? null : (code ?? this.code),
    busy: busy ?? this.busy,
    pendingActive: clearPending ? null : (pendingActive ?? this.pendingActive),
    error: clearError ? null : (error ?? this.error),
  );
}

/// 쓰기 한 번의 결과
class InviteResult {
  const InviteResult.ok() : error = null, ignored = false;
  const InviteResult.failed(InviteError this.error) : ignored = false;
  const InviteResult.ignored() : error = null, ignored = true;

  final InviteError? error;

  /// 지금은 할 수 없어서 아무것도 하지 않았다 (쓰는 중, 코드 없음)
  final bool ignored;
  bool get ok => error == null && !ignored;
}

/// 가입코드 화면: 코드를 받고, 만들고, 켜고 끈다.
/// 서버에 닿았는지 알 수 없는 오류(연결 끊김, 시간 초과)는 목록을 다시 받아 의도한 결과와 같으면 성공으로 본다
class InviteCodeNotifier extends StateNotifier<InviteCodeState> {
  InviteCodeNotifier(this._remote) : super(const InviteCodeState());

  final InviteCodeRemote _remote;

  Future<void> load() async {
    state = const InviteCodeState();
    await _fetch(silent: false);
  }

  /// 당겨서 새로고침: 쓰는 중이면 하지 않고, 실패해도 보이던 내용을 그대로 둔다
  Future<void> refresh() async {
    if (state.phase != InvitePhase.ready || state.busy != InviteBusy.none) {
      return;
    }
    await _fetch(silent: true);
  }

  /// 서버에서 다시 받아 화면에 반영한다. 받았는지(`ok`)와 목록의 첫 코드(없으면 null)를 돌려준다
  Future<({bool ok, InviteCode? code})> _fetch({required bool silent}) async {
    try {
      final list = await _remote.fetch();
      final code = list.isEmpty ? null : list.first;
      if (mounted) {
        state = InviteCodeState(
          phase: InvitePhase.ready,
          code: code,
          busy: state.busy,
          pendingActive: state.pendingActive,
          error: state.error,
        );
      }
      return (ok: true, code: code);
    } catch (_) {
      if (mounted && !(silent && state.phase == InvitePhase.ready)) {
        state = state.copyWith(phase: InvitePhase.failed);
      }
      return (ok: false, code: null);
    }
  }

  /// 발급과 재발급. 처음 만들 때도, 다시 만들 때도 같다 (확인은 화면이 한다)
  Future<InviteResult> create() async {
    if (state.phase != InvitePhase.ready || state.busy != InviteBusy.none) {
      return const InviteResult.ignored();
    }
    final before = state.code?.code;
    state = state.copyWith(busy: InviteBusy.creating, clearError: true);
    try {
      final made = await _remote.create();
      if (mounted) {
        state = state.copyWith(
          code: made,
          busy: InviteBusy.none,
          clearError: true,
        );
      }
      await _fetch(silent: true);
      return const InviteResult.ok();
    } catch (e) {
      var kind = inviteErrorKindOf(e);
      if (kind == InviteErrorKind.unknownOutcome) {
        final fetched = await _fetch(silent: true);
        if (fetched.ok) {
          if (fetched.code != null && fetched.code!.code != before) {
            if (mounted) state = state.copyWith(busy: InviteBusy.none);
            return const InviteResult.ok();
          }
          kind = InviteErrorKind.failed;
        }
      } else if (kind == InviteErrorKind.notFound ||
          kind == InviteErrorKind.concurrent) {
        await _fetch(silent: true);
      }
      final error = InviteError(kind, InviteOp.create);
      if (mounted) state = state.copyWith(busy: InviteBusy.none, error: error);
      return InviteResult.failed(error);
    }
  }

  /// 켜고 끄기: 스위치는 바로 바뀌어 보이고, 실패하면 되돌린다
  Future<InviteResult> setActive(bool want) async {
    final current = state.code;
    if (state.phase != InvitePhase.ready ||
        state.busy != InviteBusy.none ||
        current == null) {
      return const InviteResult.ignored();
    }
    state = state.copyWith(
      busy: InviteBusy.toggling,
      pendingActive: want,
      clearError: true,
    );
    try {
      await _remote.setActive(current.id, want);
      if (mounted) {
        state = state.copyWith(
          code: current.withActive(want),
          busy: InviteBusy.none,
          clearPending: true,
          clearError: true,
        );
      }
      await _fetch(silent: true);
      return const InviteResult.ok();
    } catch (e) {
      var kind = inviteErrorKindOf(e);
      if (kind == InviteErrorKind.unknownOutcome) {
        final fetched = await _fetch(silent: true);
        if (fetched.ok) {
          if (fetched.code != null && fetched.code!.isActive == want) {
            if (mounted) {
              state = state.copyWith(busy: InviteBusy.none, clearPending: true);
            }
            return const InviteResult.ok();
          }
          kind = InviteErrorKind.failed;
        }
      } else if (kind == InviteErrorKind.notFound ||
          kind == InviteErrorKind.concurrent) {
        await _fetch(silent: true);
      }
      final error = InviteError(kind, InviteOp.toggle);
      if (mounted) {
        state = state.copyWith(
          busy: InviteBusy.none,
          clearPending: true,
          error: error,
        );
      }
      return InviteResult.failed(error);
    }
  }
}

final inviteCodeAdminProvider =
    StateNotifierProvider.autoDispose<InviteCodeNotifier, InviteCodeState>(
      (ref) => InviteCodeNotifier(ref.watch(inviteCodeRemoteProvider)),
    );
