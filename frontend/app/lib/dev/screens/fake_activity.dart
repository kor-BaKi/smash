import '../../features/home/activity_failure.dart';
import '../../features/home/model/activity_model.dart';
import '../../features/home/model/carryover_candidate_model.dart';
import '../../features/home/model/transport_model.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 활동 상태. 서버를 건드리지 않는다.
///
/// - 시작 상태는 [initial]이다. 불러오기(`loadTodayActivities`)는 서버에 가지 않고 횟수만 세며, [onLoad]가 있으면 그것을 실행한다
/// - 응답, 취소, 이동 방법 변경은 받은 인자를 [participateCalls], [cancelCalls], [travelCalls]에 쌓고 성공(null)을 돌려준다.
///   [onParticipate] 등이 있으면 그 결과를 돌려준다 (실패나 처리 중 상태를 만들 때)
class FakeActivityNotifier extends ActivityNotifier {
  FakeActivityNotifier({
    List<TodayActivity> activities = const [],
    bool loaded = true,
    Object? loadError,
    Set<int> busy = const {},
    List<CarryoverCandidate> candidates = const [],
    bool candidatesLoading = false,
    bool candidatesFailed = false,
    this.onLoad,
    this.onParticipate,
    this.onCancel,
    this.onTravel,
  }) {
    state = ActivityState(
      activities: activities,
      hasLoaded: loaded,
      loadError: loadError,
      busyActivityIds: busy,
      carryoverCandidates: candidates,
      isLoadingCandidates: candidatesLoading,
      candidatesFailed: candidatesFailed,
    );
  }

  /// 불러오기 호출 기록: true이면 조용한 불러오기
  final List<bool> loadCalls = [];

  /// 이월 후보 불러오기 호출 기록 (활동 id)
  final List<int> candidateLoadCalls = [];

  /// 이월 후보 불러오기를 가짜로 처리한다 (없으면 시작 상태 그대로 둔다)
  Future<void> Function(FakeActivityNotifier self, int activityId)?
  onLoadCandidates;

  final List<(int activityId, String type, int? target)> participateCalls = [];
  final List<int> cancelCalls = [];
  final List<(int activityId, String travelType)> travelCalls = [];

  Future<void> Function(FakeActivityNotifier self, bool silent)? onLoad;
  Future<ActivityFailure?> Function(
    FakeActivityNotifier self,
    int activityId,
    String type,
    int? target,
  )?
  onParticipate;
  Future<ActivityFailure?> Function(FakeActivityNotifier self, int activityId)?
  onCancel;
  Future<ActivityFailure?> Function(
    FakeActivityNotifier self,
    int activityId,
    String travelType,
  )?
  onTravel;

  @override
  Future<void> loadCarryoverCandidates(int activityId) async {
    candidateLoadCalls.add(activityId);
    await onLoadCandidates?.call(this, activityId);
  }

  /// 이월 후보 상태를 바꾼다 (갤러리와 테스트가 불러오는 중, 실패, 후보 있음을 만든다)
  void setCandidates({
    List<CarryoverCandidate> candidates = const [],
    bool loading = false,
    bool failed = false,
  }) => state = state.copyWith(
    carryoverCandidates: candidates,
    isLoadingCandidates: loading,
    candidatesFailed: failed,
  );

  /// 화면 밖에서 서버 값이 바뀐 것처럼 활동 목록을 바꾼다
  void setActivities(List<TodayActivity> activities) =>
      state = state.copyWith(activities: activities, hasLoaded: true);

  @override
  Future<void> loadTodayActivities({bool silent = false}) async {
    loadCalls.add(silent);
    await onLoad?.call(this, silent);
  }

  @override
  Future<ActivityFailure?> participate({
    required int activityId,
    required String type,
    int? targetActivityId,
    bool announce = true,
  }) async {
    participateCalls.add((activityId, type, targetActivityId));
    return onParticipate?.call(this, activityId, type, targetActivityId);
  }

  @override
  Future<ActivityFailure?> cancelParticipation(int activityId) async {
    cancelCalls.add(activityId);
    return onCancel?.call(this, activityId);
  }

  @override
  Future<ActivityFailure?> updateTravelType(
    int activityId,
    String travelType, {
    bool announce = true,
  }) async {
    travelCalls.add((activityId, travelType));
    return onTravel?.call(this, activityId, travelType);
  }

  /// 실패를 화면에 알린다 (스낵바가 뜬다)
  void emitFailure(ActivityFailure failure) => state = state.copyWith(
    failure: failure,
    failureSeq: state.failureSeq + 1,
  );
}

/// 가짜 투표 상태: 불러오기는 아무것도 하지 않고 시작 상태를 그대로 둔다 (홈 갤러리와 테스트가 서버 없이 뜨게 한다).
///
/// 시작 상태에 열린 투표 정보(`openPolls`, 불러오는 중, 실패)가 없으면 넘긴 `polls`를 열린 투표로 보고 "받은 상태"로 시작한다
/// (열린 투표가 없는 날은 `PollState()` 그대로 "받았고 비어 있음"이다).
class FakePollNotifier extends PollNotifier {
  FakePollNotifier([PollState initial = const PollState()]) {
    final hasOpenInfo =
        initial.openLoaded || initial.openLoading || initial.openFailed;
    state = hasOpenInfo
        ? initial
        : initial.copyWith(openPolls: initial.polls, openLoaded: true);
  }

  /// 열린 투표 불러오기 호출 기록: true이면 조용한 불러오기
  final List<bool> openLoadCalls = [];

  /// 열린 투표 불러오기를 가짜로 처리한다 (없으면 시작 상태 그대로 둔다)
  Future<void> Function(FakePollNotifier self, bool silent)? onLoadOpen;

  /// 화면 밖에서 서버 값이 바뀐 것처럼 상태를 바꾼다
  void setState(PollState next) => state = next;

  @override
  Future<void> loadPolls() async {}

  @override
  Future<void> loadOpenPolls({bool silent = false}) async {
    openLoadCalls.add(silent);
    await onLoadOpen?.call(this, silent);
  }
}

/// 가짜 호차 상태: 불러오기는 아무것도 하지 않는다. [groups]를 주면 그 호차가 배정된 것으로 보이고, 없으면 호차 배정 대기로 보인다
class FakeTransportNotifier extends TransportNotifier {
  FakeTransportNotifier([List<TransportGroupInfo> groups = const []]) {
    state = TransportState(groups: groups);
  }

  /// 불러오는 중이거나 불러오기에 실패한 모습으로 시작한다
  FakeTransportNotifier.withState({
    List<TransportGroupInfo> groups = const [],
    bool loading = false,
    String? error,
  }) {
    state = TransportState(
      groups: groups,
      isLoading: loading,
      errorMessage: error,
    );
  }

  /// 호차 불러오기 호출 기록 (활동 id)
  final List<int> loadCalls = [];

  /// 불러오기를 가짜로 처리한다 (없으면 시작 상태 그대로 둔다)
  Future<void> Function(FakeTransportNotifier self, int activityId)? onLoad;

  /// 상태를 바꾼다 (갤러리와 테스트가 불러오는 중, 실패, 배정됨을 만든다)
  void setTransport({
    List<TransportGroupInfo> groups = const [],
    bool loading = false,
    String? error,
  }) => state = TransportState(groups: groups, isLoading: loading, errorMessage: error);

  @override
  Future<void> loadGroups(int activityId) async {
    loadCalls.add(activityId);
    await onLoad?.call(this, activityId);
  }
}
