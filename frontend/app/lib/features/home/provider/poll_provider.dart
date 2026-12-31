import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dio/dio.dart';

import '../../../core/api/poll_api.dart';
import '../../../core/error/error_messages.dart';
import '../model/poll_model.dart';

class PollState {
  /// 투표 목록 전체 (투표 목록 화면과 달력이 쓴다. 마감된 투표도 들어 있다)
  final List<PollInfo> polls;

  /// 홈의 "진행 중인 투표" 구역이 쓰는 열린 투표 (`GET /polls?status=open`). 전체 목록([polls])과 섞이지 않게 따로 둔다
  final List<PollInfo> openPolls;

  /// 열린 투표를 한 번이라도 받았는가 (첫 불러오기와 "열린 투표가 없음"을 구분한다)
  final bool openLoaded;

  /// 열린 투표를 불러오는 중이다 (자리 표시를 보인다)
  final bool openLoading;

  /// 열린 투표를 처음 받으려다 실패했다 (구역 안에 안내와 "다시 시도"를 보인다). 한 번 받은 뒤의 실패는 이 값을 켜지 않는다
  final bool openFailed;
  final PollInfo? selectedPoll;
  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;

  /// 마지막 투표 만들기가 서버에서 거절된 이유의 코드 (예: `INVALID_CLOSE_TIME`). 성공하거나 다시 만들기를 시작하면 비워진다.
  /// [errorMessage]와 달리 다른 상태 변경으로 지워지지 않는다 (화면이 어떤 문구를 보일지 정하는 데 쓴다)
  final String? createErrorCode;

  /// 마지막 상세 불러오기를 서버가 "없는 투표"(404)로 답했다 (상세 화면이 안내를 남기고 닫는다)
  final bool detailNotFound;

  const PollState({
    this.polls = const [],
    this.openPolls = const [],
    this.openLoaded = false,
    this.openLoading = false,
    this.openFailed = false,
    this.selectedPoll,
    this.isLoading = false,
    this.isSubmitting = false,
    this.errorMessage,
    this.createErrorCode,
    this.detailNotFound = false,
  });

  /// 실패를 알리는 글: 다른 요청과 겹친 것이면 그 안내, 아니면 화면의 문구 [other]
  String failureText(String other) =>
      errorMessage == ErrorMessages.concurrent ? errorMessage! : other;

  PollState copyWith({
    List<PollInfo>? polls,
    List<PollInfo>? openPolls,
    bool? openLoaded,
    bool? openLoading,
    bool? openFailed,
    PollInfo? selectedPoll,
    bool clearSelected = false,
    bool? isLoading,
    bool? isSubmitting,
    String? errorMessage,
    String? createErrorCode,
    bool clearCreateError = false,
    bool? detailNotFound,
  }) {
    return PollState(
      polls: polls ?? this.polls,
      openPolls: openPolls ?? this.openPolls,
      openLoaded: openLoaded ?? this.openLoaded,
      openLoading: openLoading ?? this.openLoading,
      openFailed: openFailed ?? this.openFailed,
      selectedPoll: clearSelected ? null : (selectedPoll ?? this.selectedPoll),
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: errorMessage,
      createErrorCode: clearCreateError
          ? null
          : (createErrorCode ?? this.createErrorCode),
      detailNotFound: detailNotFound ?? this.detailNotFound,
    );
  }
}

/// 서버가 거절한 응답의 오류 코드 (`{success:false, error:{code}}`). 응답이 없거나 모양이 다르면 null
String? serverErrorCodeOf(Object? error) {
  if (error is! DioException) return null;
  final data = error.response?.data;
  if (data is Map && data['error'] is Map) {
    final code = (data['error'] as Map)['code'];
    if (code is String) return code;
  }
  return null;
}

/// 투표 바꾸기([PollNotifier.changeVote]) 결과
enum PollChangeResult {
  /// 새 선택지로 바뀌었다
  success,

  /// 내 투표를 지우지 못했다: 아무것도 바뀌지 않았고 내 기존 투표가 그대로이다
  deleteFailed,

  /// 지우기가 다른 요청과 겹쳐 거절됐다 (409 CONCURRENT_REQUEST): 서버에서 다시 받아 맞췄다
  deleteConcurrent,

  /// 지우기를 서버가 마감, 종료로 거절했다: 내 기존 투표가 그대로이다 (화면은 마감 상태로 바꿔 보인다)
  closed,

  /// 지우기는 됐는데 새 투표가 실패했다: 서버에는 내 투표가 없다 (앱은 그 상태로 바꿔 보인다)
  voteFailed,

  /// 지우기는 됐는데 새 투표가 다른 요청과 겹쳐 거절됐다: 서버에는 내 투표가 없다
  voteConcurrent,

  /// 지우기는 됐는데 새 투표를 서버가 마감, 종료로 거절했다 (그 사이에 마감됐다): 서버에는 내 투표가 없다
  voteFailedClosed,

  /// 다른 투표 요청이 진행 중이라 아무것도 하지 않았다 (연타)
  busy,
}

class PollNotifier extends StateNotifier<PollState> {
  PollNotifier() : super(const PollState());

  // 목록 조회
  Future<void> loadPolls() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final data = await PollApi.getList();
      final polls = data.map((json) => PollInfo.fromJson(json)).toList();
      state = state.copyWith(polls: polls, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '투표 목록을 불러오지 못했습니다.',
      );
    }
  }

  /// 가장 최근에 시작한 열린 투표 불러오기만 결과를 반영한다 (복귀와 당겨서 새로고침이 겹쳐도 늦게 온 옛 응답이 덮어쓰지 않는다)
  int _openSeq = 0;

  /// 열린 투표 조회 (홈): `GET /polls?status=open`. 서버가 열린 것만 최신순으로 준다.
  ///
  /// - [silent]이면 불러오는 중 표시를 켜지 않는다 (복귀, 당겨서 새로고침처럼 보이는 것을 그대로 두고 맞출 때)
  /// - 실패했을 때: 처음 받는 중이면 [PollState.openFailed]를 켠다(구역이 안내와 "다시 시도"를 보인다).
  ///   이미 받은 뒤의 실패는 보이던 투표를 그대로 둔다
  /// - [PollState.errorMessage]는 건드리지 않는다 (투표 응답 실패를 알리는 값이라서, 목록 불러오기가 지우거나 켜지 않는다)
  Future<void> loadOpenPolls({bool silent = false}) async {
    final seq = ++_openSeq;
    if (!silent) {
      state = state.copyWith(
        openLoading: true,
        openFailed: false,
        errorMessage: state.errorMessage,
      );
    }
    try {
      final data = await PollApi.getOpenList();
      if (seq != _openSeq) return;
      state = state.copyWith(
        openPolls: data.map((json) => PollInfo.fromJson(json)).toList(),
        openLoaded: true,
        openLoading: false,
        openFailed: false,
        errorMessage: state.errorMessage,
      );
    } catch (e) {
      if (seq != _openSeq) return;
      state = state.copyWith(
        openLoading: false,
        openFailed: !state.openLoaded,
        errorMessage: state.errorMessage,
      );
    }
  }

  // 상세 조회
  Future<void> loadDetail(int pollId) async {
    state = state.copyWith(
      isLoading: true,
      errorMessage: null,
      detailNotFound: false,
    );
    try {
      final data = await PollApi.getDetail(pollId);
      state = state.copyWith(
        selectedPoll: PollInfo.fromJson(data),
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '투표를 불러오지 못했습니다.',
        detailNotFound: e is DioException && e.response?.statusCode == 404,
      );
    }
  }

  // 투표 참여
  Future<void> vote(int pollId, int optionId) async {
    state = state.copyWith(isSubmitting: true, errorMessage: null);
    try {
      final data = await PollApi.vote(pollId, optionId);
      final updated = PollInfo.fromJson(data);
      // 상세 + 목록 둘 다 갱신
      state = state.copyWith(
        selectedPoll: updated,
        polls: state.polls.map((p) => p.id == pollId ? updated : p).toList(),
        openPolls: state.openPolls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        isSubmitting: false,
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: ErrorMessages.concurrentOr(e, '투표에 실패했습니다.'),
      );
    }
  }

  /// 한 투표의 상세와 모든 목록(전체, 열린 투표, 상세)에 서버가 준 투표 한 건을 반영한다
  void _apply(PollInfo updated) {
    state = state.copyWith(
      selectedPoll: updated,
      polls: state.polls.map((p) => p.id == updated.id ? updated : p).toList(),
      openPolls: state.openPolls
          .map((p) => p.id == updated.id ? updated : p)
          .toList(),
    );
  }

  /// 서버에서 투표 한 건을 조용히 다시 받아 반영한다 (실패해도 아무것도 바꾸지 않고 오류도 켜지 않는다)
  Future<void> _refreshQuietly(int pollId) async {
    try {
      _apply(PollInfo.fromJson(await PollApi.getDetail(pollId)));
    } catch (_) {}
  }

  /// 투표 바꾸기: 서버 규칙대로 **내 투표를 지운 뒤(DELETE) 새 선택지로 투표(POST)** 한다. 보내는 값과 경로는 기존과 같다.
  ///
  /// - 두 호출 사이에는 화면의 투표를 바꾸지 않는다 ("투표 안 한 상태"가 잠깐 보이지 않는다). 둘 다 성공했을 때만 새 투표를 반영한다
  /// - 지우기가 실패하면 아무것도 바뀌지 않았다 ([PollChangeResult.deleteFailed], 마감이면 [PollChangeResult.closed]로 상세를 다시 받는다)
  /// - 지우기는 됐는데 새 투표가 실패하면 서버에는 내 투표가 없다: 지운 결과를 화면에 반영하고 서버에서 다시 받아 실제 상태를 보인다
  ///   ([PollChangeResult.voteFailed], 마감이면 [PollChangeResult.voteFailedClosed])
  /// - 진행 중에 다시 부르면 아무것도 하지 않는다 ([PollChangeResult.busy])
  Future<PollChangeResult> changeVote(int pollId, int optionId) async {
    if (state.isSubmitting) return PollChangeResult.busy;
    state = state.copyWith(isSubmitting: true, errorMessage: null);
    final PollInfo afterDelete;
    try {
      afterDelete = PollInfo.fromJson(await PollApi.cancelVote(pollId));
    } catch (e) {
      final concurrent = ErrorMessages.isConcurrent(e);
      final closed = serverErrorCodeOf(e) == 'POLL_CLOSED';
      if (closed || concurrent) await _refreshQuietly(pollId);
      state = state.copyWith(isSubmitting: false, errorMessage: null);
      if (concurrent) return PollChangeResult.deleteConcurrent;
      return closed ? PollChangeResult.closed : PollChangeResult.deleteFailed;
    }
    try {
      final updated = PollInfo.fromJson(await PollApi.vote(pollId, optionId));
      _apply(updated);
      state = state.copyWith(isSubmitting: false, errorMessage: null);
      return PollChangeResult.success;
    } catch (e) {
      // 서버에는 내 투표가 없다: 지운 결과를 먼저 보이고, 서버에서 다시 받아 맞춘다
      _apply(afterDelete);
      await _refreshQuietly(pollId);
      state = state.copyWith(isSubmitting: false, errorMessage: null);
      if (ErrorMessages.isConcurrent(e)) return PollChangeResult.voteConcurrent;
      return serverErrorCodeOf(e) == 'POLL_CLOSED'
          ? PollChangeResult.voteFailedClosed
          : PollChangeResult.voteFailed;
    }
  }

  // 투표 생성
  Future<bool> create({
    required String title,
    String? description,
    required bool isAnonymous,
    String? closedAt,
    required List<String> options,
    bool sendNotification = false,
  }) async {
    state = state.copyWith(
      isSubmitting: true,
      errorMessage: null,
      clearCreateError: true,
    );
    try {
      await PollApi.create(
        title: title,
        description: description,
        isAnonymous: isAnonymous,
        closedAt: closedAt,
        options: options,
        sendNotification: sendNotification,
      );
      await loadPolls();
      // 홈의 열린 투표도 맞춘다 (새로 만든 투표가 홈에 바로 보인다)
      await loadOpenPolls(silent: true);
      state = state.copyWith(isSubmitting: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: ErrorMessages.concurrentOr(e, '투표 생성에 실패했습니다.'),
        createErrorCode: serverErrorCodeOf(e),
      );
      return false;
    }
  }

  // 투표 취소
  Future<void> cancelVote(int pollId) async {
    state = state.copyWith(isSubmitting: true, errorMessage: null);
    try {
      final data = await PollApi.cancelVote(pollId);
      final updated = PollInfo.fromJson(data);
      state = state.copyWith(
        selectedPoll: updated,
        polls: state.polls.map((p) => p.id == pollId ? updated : p).toList(),
        openPolls: state.openPolls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        isSubmitting: false,
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: ErrorMessages.concurrentOr(e, '투표 취소에 실패했습니다.'),
      );
    }
  }

  // 투표 종료
  Future<void> close(int pollId) async {
    try {
      await PollApi.close(pollId);
      await loadPolls();
      await loadOpenPolls(silent: true);
      // 상세 화면이 열려있으면 갱신
      if (state.selectedPoll?.id == pollId) {
        await loadDetail(pollId);
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: ErrorMessages.concurrentOr(e, '투표 종료에 실패했습니다.'),
      );
    }
  }
}

final pollProvider = StateNotifierProvider<PollNotifier, PollState>((ref) {
  return PollNotifier();
});
