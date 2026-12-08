import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/activity_api.dart';
import '../activity_failure.dart';
import '../model/activity_detail_model.dart';
import '../model/activity_model.dart';
import '../model/carryover_candidate_model.dart';

class ActivityState {
  final List<TodayActivity> activities;
  final bool isLoading;
  final String? errorMessage;
  final List<CarryoverCandidate> carryoverCandidates;
  final bool isLoadingCandidates;

  /// 이월 후보를 불러오지 못했다 (이월 시트가 "다시 시도"를 보인다)
  final bool candidatesFailed;
  final ActivityDetail? selectedDetail;
  final bool isLoadingDetail;
  final List<ActivityParticipant>? participants;

  /// 활동 목록을 한 번이라도 서버에서 받았는가 (첫 불러오기와 빈 날을 구분한다)
  final bool hasLoaded;

  /// 마지막 불러오기가 실패했으면 그 오류 (성공하면 null). 문구는 화면이 [ErrorMessages]로 만든다
  final Object? loadError;

  /// 마지막 응답, 취소, 이동 방법 변경의 실패. 화면이 스낵바로 알린다 ([failureSeq]가 바뀌면 새 실패)
  final ActivityFailure? failure;
  final int failureSeq;

  /// 응답, 취소, 이동 방법 변경이 진행 중인 활동 (이 활동의 버튼은 눌러지지 않는다)
  final Set<int> busyActivityIds;

  const ActivityState({
    this.activities = const [],
    this.isLoading = false,
    this.errorMessage,
    this.carryoverCandidates = const [],
    this.isLoadingCandidates = false,
    this.candidatesFailed = false,
    this.selectedDetail,
    this.isLoadingDetail = false,
    this.participants,
    this.hasLoaded = false,
    this.loadError,
    this.failure,
    this.failureSeq = 0,
    this.busyActivityIds = const {},
  });

  ActivityState copyWith({
    List<TodayActivity>? activities,
    bool? isLoading,
    String? errorMessage,
    List<CarryoverCandidate>? carryoverCandidates,
    bool? isLoadingCandidates,
    bool? candidatesFailed,
    ActivityDetail? selectedDetail,
    bool? isLoadingDetail,
    List<ActivityParticipant>? participants,
    bool? hasLoaded,
    Object? loadError,
    bool clearLoadError = false,
    ActivityFailure? failure,
    bool clearFailure = false,
    int? failureSeq,
    Set<int>? busyActivityIds,
  }) {
    return ActivityState(
      activities: activities ?? this.activities,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage ?? this.errorMessage,
      carryoverCandidates: carryoverCandidates ?? this.carryoverCandidates,
      isLoadingCandidates: isLoadingCandidates ?? this.isLoadingCandidates,
      candidatesFailed: candidatesFailed ?? this.candidatesFailed,
      selectedDetail: selectedDetail ?? this.selectedDetail,
      isLoadingDetail: isLoadingDetail ?? this.isLoadingDetail,
      participants: participants ?? this.participants,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      failure: clearFailure ? null : (failure ?? this.failure),
      failureSeq: failureSeq ?? this.failureSeq,
      busyActivityIds: busyActivityIds ?? this.busyActivityIds,
    );
  }
}

class ActivityNotifier extends StateNotifier<ActivityState> {
  ActivityNotifier() : super(const ActivityState());

  /// 가장 최근에 시작한 불러오기만 결과를 반영한다 (앱 복귀와 당겨서 새로고침이 겹쳐도 늦게 온 옛 응답이 덮어쓰지 않는다)
  int _loadSeq = 0;

  // 오늘 활동 불러오기.
  // silent이면 불러오는 중 표시를 켜지 않는다 (앱 복귀, 응답 직후처럼 화면을 그대로 두고 맞출 때). 실패해도 보이던 것은 그대로 둔다
  Future<void> loadTodayActivities({bool silent = false}) async {
    final seq = ++_loadSeq;
    if (!silent) {
      state = state.copyWith(isLoading: true, errorMessage: null);
    }

    try {
      final data = await ActivityApi.getTodayActivities();
      if (seq != _loadSeq) return;
      final activities = data
          .map((json) => TodayActivity.fromJson(json))
          .toList();

      state = state.copyWith(
        activities: activities,
        isLoading: false,
        hasLoaded: true,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: '활동을 불러오지 못했습니다.',
        // 조용한 불러오기의 실패는 화면에 알리지 않는다 (보이던 내용이 그대로 남는다)
        loadError: silent ? state.loadError : e,
      );
    }
  }

  void clearFailure() => state = state.copyWith(clearFailure: true);

  void _setBusy(int activityId, bool busy) {
    final next = {...state.busyActivityIds};
    busy ? next.add(activityId) : next.remove(activityId);
    state = state.copyWith(busyActivityIds: next);
  }

  /// 실패를 화면에 알리고, 서버와 어긋난 경우는 활동을 다시 불러와 맞춘다
  ///
  /// [announce]가 false이면 홈의 스낵바로 알리지 않는다. 이월 시트와 이동 방법 시트가 실패를 시트 안에서 직접 보이므로
  /// 같은 실패가 두 곳에 뜨지 않게 하려는 것이다 (실패를 돌려주는 값과 화면 새로 맞추기는 그대로다)
  Future<ActivityFailure> _fail(
    Object error,
    ActivityAction action, {
    bool announce = true,
  }) async {
    final failure = ActivityFailure.from(error, action);
    if (announce) {
      state = state.copyWith(
        failure: failure,
        failureSeq: state.failureSeq + 1,
      );
    }
    if (failure.reload) await loadTodayActivities(silent: true);
    return failure;
  }

  // 이월 후보 불러오기
  Future<void> loadCarryoverCandidates(int activityId) async {
    // 앞서 열었을 때의 후보가 남아 보이지 않게 비운다
    state = state.copyWith(
      isLoadingCandidates: true,
      candidatesFailed: false,
      carryoverCandidates: const [],
    );

    try {
      final data = await ActivityApi.getCarryoverCandidates(activityId);
      final candidates = data
          .map((json) => CarryoverCandidate.fromJson(json))
          .toList();

      state = state.copyWith(
        carryoverCandidates: candidates,
        isLoadingCandidates: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingCandidates: false,
        candidatesFailed: true,
        errorMessage: '이월 후보를 불러오지 못했습니다.',
      );
    }
  }

  // 참여 응답. 성공하면 null, 실패하면 사용자에게 알린 실패를 돌려준다.
  // 서버 응답을 기다리는 동안 화면은 그대로이고(응답 중 표시), 성공한 뒤 서버의 값으로 맞춘다 (미리 바꿔 보이지 않는다)
  Future<ActivityFailure?> participate({
    required int activityId,
    required String type,
    int? targetActivityId,
    bool announce = true,
  }) async {
    if (state.busyActivityIds.contains(activityId)) return null;
    _setBusy(activityId, true);
    try {
      await ActivityApi.participate(
        activityId: activityId,
        type: type,
        targetActivityId: targetActivityId,
      );
    } catch (e) {
      final failure = await _fail(
        e,
        type == 'CARRYOVER' ? ActivityAction.carryover : ActivityAction.participate,
        announce: announce,
      );
      _setBusy(activityId, false);
      return failure;
    }
    // 서버에는 반영됐다. 정확한 서버 데이터로 맞춘다 (불러오기가 실패해도 응답은 성공이다)
    await loadTodayActivities(silent: true);
    _setBusy(activityId, false);
    return null;
  }

  // 이동 방법 변경 (낙관적 업데이트, 실패 시 롤백). 성공하면 null
  Future<ActivityFailure?> updateTravelType(
    int activityId,
    String travelType, {
    bool announce = true,
  }) async {
    final original = state.activities;
    state = state.copyWith(
      activities: state.activities.map((a) {
        if (a.activityId != activityId || a.myParticipation == null) return a;
        return a.copyWith(
          myParticipation: a.myParticipation!.copyWith(travelType: travelType),
        );
      }).toList(),
    );

    try {
      await ActivityApi.updateTravelType(activityId, travelType);
      return null;
    } catch (e) {
      state = state.copyWith(
        activities: original,
        errorMessage: '이동 방법 변경에 실패했습니다.',
      );
      return _fail(e, ActivityAction.travelType, announce: announce);
    }
  }

  Future<void> loadParticipants(int activityId) async {
    try {
      final data = await ActivityApi.getParticipants(activityId);
      final participants = data
          .map((json) => ActivityParticipant.fromJson(json))
          .toList();
      state = state.copyWith(participants: participants);
    } catch (e) {
      state = state.copyWith(errorMessage: '참여자 목록을 불러오지 못했습니다.');
    }
  }

  // 응답 취소 ("다시 선택"). 성공하면 null. 서버 응답을 기다리는 동안 화면은 그대로다
  Future<ActivityFailure?> cancelParticipation(int activityId) async {
    if (state.busyActivityIds.contains(activityId)) return null;
    _setBusy(activityId, true);
    try {
      await ActivityApi.cancelParticipation(activityId);
    } catch (e) {
      final failure = await _fail(e, ActivityAction.cancel);
      _setBusy(activityId, false);
      return failure;
    }
    await loadTodayActivities(silent: true);
    _setBusy(activityId, false);
    return null;
  }

  // 활동 상세(투표 결과) 조회 - 추가
  Future<void> loadActivityDetail(int activityId) async {
    state = state.copyWith(isLoadingDetail: true, errorMessage: null);

    try {
      final data = await ActivityApi.getActivityDetail(activityId);
      state = state.copyWith(
        selectedDetail: ActivityDetail.fromJson(data),
        isLoadingDetail: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingDetail: false,
        errorMessage: '투표 결과를 불러오지 못했습니다.',
      );
    }
  }
}

final activityProvider =
    StateNotifierProvider<ActivityNotifier, ActivityState>((ref) {
      return ActivityNotifier();
    });
