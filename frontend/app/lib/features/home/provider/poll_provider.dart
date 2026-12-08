import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/poll_api.dart';
import '../model/poll_model.dart';

class PollState {
  /// 투표 목록 전체 (옛 투표 목록 화면과 달력이 쓴다. 마감된 투표도 들어 있다)
  final List<PollInfo> polls;

  /// 홈의 "진행 중인 투표" 구역이 쓰는 열린 투표 (`GET /polls?status=open`). 옛 화면의 목록([polls])과 섞이지 않게 따로 둔다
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
  });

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
  }) {
    return PollState(
      polls: polls ?? this.polls,
      openPolls: openPolls ?? this.openPolls,
      openLoaded: openLoaded ?? this.openLoaded,
      openLoading: openLoading ?? this.openLoading,
      openFailed: openFailed ?? this.openFailed,
      selectedPoll: clearSelected
          ? null
          : (selectedPoll ?? this.selectedPoll),
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: errorMessage,
    );
  }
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
    state = state.copyWith(isLoading: true, errorMessage: null);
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
        polls: state.polls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        openPolls: state.openPolls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        isSubmitting: false,
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: '투표에 실패했습니다.',
      );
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
    state = state.copyWith(isSubmitting: true, errorMessage: null);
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
        errorMessage: '투표 생성에 실패했습니다.',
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
        polls: state.polls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        openPolls: state.openPolls
            .map((p) => p.id == pollId ? updated : p)
            .toList(),
        isSubmitting: false,
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: '투표 취소에 실패했습니다.',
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
      state = state.copyWith(errorMessage: '투표 종료에 실패했습니다.');
    }
  }
}

final pollProvider = StateNotifierProvider<PollNotifier, PollState>((ref) {
  return PollNotifier();
});
