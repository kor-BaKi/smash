import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/application_api.dart';
import '../../core/error/error_messages.dart';
import 'application_models.dart';
import 'application_widgets.dart' show anonymizedAcceptMessage;
import 'applications_provider.dart';

enum DetailPhase { loading, ready, failed, gone }

/// 합격, 불합격, 불합격 취소 한 번의 결과
enum ApplicationActionResult {
  /// 처리했다
  done,

  /// 이미 부원이라 서버가 막았다 (409). 서버 값을 다시 받아 화면을 맞췄다
  alreadyMember,

  /// 탈퇴한 지원자의 지원서라 서버가 합격 처리를 막았다 (409 APPLICATION_ANONYMIZED). 서버 값을 다시 받아 화면을 맞췄다
  anonymized,

  /// 지원서를 찾을 수 없다 (404)
  gone,

  /// 실패했다. 서버 값을 다시 받아 화면을 맞췄다 (실제로는 처리됐을 수도 있다)
  failedRechecked,

  /// 실패했고 서버 값도 받지 못했다
  failedUnverified,

  /// 이미 처리 중이거나 지금 상태에서 할 수 없는 동작이라 아무것도 하지 않았다
  ignored,
}

enum MemoResult { done, failed, ignored }

class ApplicationDetailState {
  const ApplicationDetailState({
    this.phase = DetailPhase.loading,
    this.record,
    this.loadError,
    this.acting = false,
    this.addingMemo = false,
    this.deletingMemoIds = const {},
    this.lastError,
  });

  final DetailPhase phase;
  final ApplicationRecord? record;
  final Object? loadError;

  /// 합격, 불합격, 불합격 취소 중이다
  final bool acting;
  final bool addingMemo;
  final Set<int> deletingMemoIds;

  /// 마지막으로 실패한 동작의 오류 (안내 문구를 고르는 데 쓴다)
  final Object? lastError;

  bool get busy => acting || addingMemo || deletingMemoIds.isNotEmpty;

  ApplicationDetailState copyWith({
    DetailPhase? phase,
    ApplicationRecord? record,
    Object? loadError,
    bool clearLoadError = false,
    bool? acting,
    bool? addingMemo,
    Set<int>? deletingMemoIds,
    Object? lastError,
    bool clearLastError = false,
  }) {
    return ApplicationDetailState(
      phase: phase ?? this.phase,
      record: record ?? this.record,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      acting: acting ?? this.acting,
      addingMemo: addingMemo ?? this.addingMemo,
      deletingMemoIds: deletingMemoIds ?? this.deletingMemoIds,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

int? _statusOf(Object e) => e is DioException ? e.response?.statusCode : null;

/// 지원서 하나. 서버 호출은 [ApplicationApi]와 같다 (`GET /admin/applications/{id}`, `PATCH .../accept`, `/reject`, `/cancel-reject`,
/// 메모 `POST .../memos?content=`, `DELETE /admin/applications/memos/{id}`).
/// 합격, 불합격, 불합격 취소는 상태를 바꾸는 동작이라, 끝나면(성공이든 실패든) 서버 값을 다시 받아 화면과 서버가 어긋나지 않게 한다
class ApplicationDetailNotifier extends StateNotifier<ApplicationDetailState> {
  ApplicationDetailNotifier(this.id, {this.onChanged})
    : super(const ApplicationDetailState());

  final int id;

  /// 상태가 바뀌었을 때 목록을 다시 받게 하는 함수
  final void Function()? onChanged;
  int _seq = 0;

  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.record == null) {
      state = state.copyWith(phase: DetailPhase.loading, clearLoadError: true);
    }
    try {
      final data = await ApplicationApi.getApplication(id);
      if (seq != _seq) return;
      final record = ApplicationRecord.tryFromJson(data);
      if (record == null) {
        state = state.copyWith(phase: DetailPhase.failed);
        return;
      }
      state = state.copyWith(
        phase: DetailPhase.ready,
        record: record,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (_statusOf(e) == 404) {
        state = state.copyWith(phase: DetailPhase.gone, loadError: e);
      } else if (!(silent && state.phase == DetailPhase.ready)) {
        state = state.copyWith(phase: DetailPhase.failed, loadError: e);
      }
    }
  }

  Future<void> refresh() => load(silent: true);

  /// 서버 값을 다시 받는다. 받았으면 true
  Future<bool> _reload() async {
    final seq = ++_seq;
    try {
      final data = await ApplicationApi.getApplication(id);
      if (seq != _seq) return true;
      final record = ApplicationRecord.tryFromJson(data);
      if (record == null) return false;
      state = state.copyWith(
        phase: DetailPhase.ready,
        record: record,
        clearLoadError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 합격. 처리 대기이고 이미 부원이 아닐 때만 보낸다 (확인은 부르는 쪽이 먼저 받는다)
  Future<ApplicationActionResult> accept() => _act(
    allowed: (r) => r.isPending && !r.alreadyMember,
    request: () => ApplicationApi.accept(id),
  );

  /// 불합격. 처리 대기일 때만 보낸다
  Future<ApplicationActionResult> reject() => _act(
    allowed: (r) => r.isPending,
    request: () => ApplicationApi.reject(id),
  );

  /// 불합격 취소 (처리 대기로 되돌린다). 불합격일 때만 보낸다
  Future<ApplicationActionResult> cancelReject() => _act(
    allowed: (r) => r.status == ApplicationStatus.rejected,
    request: () => ApplicationApi.cancelReject(id),
  );

  Future<ApplicationActionResult> _act({
    required bool Function(ApplicationRecord) allowed,
    required Future<void> Function() request,
  }) async {
    final record = state.record;
    if (record == null || state.busy || !allowed(record)) {
      return ApplicationActionResult.ignored;
    }
    state = state.copyWith(acting: true, clearLastError: true);
    Object? error;
    try {
      await request();
    } catch (e) {
      error = e;
    }
    final reloaded = await _reload();
    state = state.copyWith(acting: false, lastError: error);
    onChanged?.call();
    if (error == null) return ApplicationActionResult.done;
    final status = _statusOf(error);
    if (status == 409) {
      if (ErrorMessages.codeOf(error) == 'APPLICATION_ANONYMIZED') {
        return ApplicationActionResult.anonymized;
      }
      return ApplicationActionResult.alreadyMember;
    }
    if (status == 404) {
      state = state.copyWith(phase: DetailPhase.gone, loadError: error);
      return ApplicationActionResult.gone;
    }
    return reloaded
        ? ApplicationActionResult.failedRechecked
        : ApplicationActionResult.failedUnverified;
  }

  /// 임원 메모 추가 (`content`는 서버 계약대로 쿼리로 보낸다). 빈 내용은 보내지 않는다
  Future<MemoResult> addMemo(String content) async {
    final text = content.trim();
    if (text.isEmpty || state.addingMemo || state.record == null) {
      return MemoResult.ignored;
    }
    state = state.copyWith(addingMemo: true, clearLastError: true);
    Object? error;
    try {
      await ApplicationApi.addMemo(id, text);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(addingMemo: false, lastError: error);
    return error == null ? MemoResult.done : MemoResult.failed;
  }

  /// 메모 삭제 (확인은 부르는 쪽이 먼저 받는다)
  Future<MemoResult> deleteMemo(int memoId) async {
    if (state.deletingMemoIds.contains(memoId) || state.record == null) {
      return MemoResult.ignored;
    }
    state = state.copyWith(
      deletingMemoIds: {...state.deletingMemoIds, memoId},
      clearLastError: true,
    );
    Object? error;
    try {
      await ApplicationApi.deleteMemo(memoId);
    } catch (e) {
      error = e;
    }
    await _reload();
    state = state.copyWith(
      deletingMemoIds: {...state.deletingMemoIds}..remove(memoId),
      lastError: error,
    );
    return error == null ? MemoResult.done : MemoResult.failed;
  }
}

final applicationDetailProvider = StateNotifierProvider.autoDispose
    .family<ApplicationDetailNotifier, ApplicationDetailState, int>((ref, id) {
      return ApplicationDetailNotifier(
        id,
        onChanged: () {
          // 목록이 열려 있을 때만 다시 받게 한다
          if (ref.exists(applicationsProvider)) {
            ref.read(applicationsProvider.notifier).refresh();
          }
        },
      );
    });

/// 합격, 불합격, 메모 등의 실패 문구 (서버 문구는 ErrorMessages가 거른다. 개인정보를 담지 않는다)
String applicationErrorMessage(Object? error) {
  final status = error is DioException ? error.response?.statusCode : null;
  if (status == 404) return '지원서를 찾을 수 없어요. 목록을 새로고침해 주세요.';
  if (status == 409) {
    if (ErrorMessages.codeOf(error) == 'APPLICATION_ANONYMIZED') {
      return anonymizedAcceptMessage;
    }
    return '이미 부원이라 합격시킬 수 없어요.';
  }
  return ErrorMessages.of(error);
}
