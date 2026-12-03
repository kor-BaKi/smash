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
    );
  }

  /// 불러오기 호출 기록: true이면 조용한 불러오기
  final List<bool> loadCalls = [];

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
  Future<void> loadCarryoverCandidates(int activityId) async {}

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
    String travelType,
  ) async {
    travelCalls.add((activityId, travelType));
    return onTravel?.call(this, activityId, travelType);
  }

  /// 실패를 화면에 알린다 (스낵바가 뜬다)
  void emitFailure(ActivityFailure failure) => state = state.copyWith(
    failure: failure,
    failureSeq: state.failureSeq + 1,
  );
}

/// 가짜 투표 상태: 불러오기는 아무것도 하지 않고 시작 상태를 그대로 둔다 (홈 갤러리와 테스트가 서버 없이 뜨게 한다)
class FakePollNotifier extends PollNotifier {
  FakePollNotifier([PollState initial = const PollState()]) {
    state = initial;
  }

  @override
  Future<void> loadPolls() async {}
}

/// 가짜 호차 상태: 불러오기는 아무것도 하지 않는다. [groups]를 주면 그 호차가 배정된 것으로 보이고, 없으면 호차 배정 대기로 보인다
class FakeTransportNotifier extends TransportNotifier {
  FakeTransportNotifier([List<TransportGroupInfo> groups = const []]) {
    state = TransportState(groups: groups);
  }

  @override
  Future<void> loadGroups(int activityId) async {}
}
