import '../../features/transport/assign_model.dart';
import '../../features/transport/assign_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 호차 배정. 서버를 건드리지 않는다.
///
/// - 시작 상태는 [initial]이다. 사람 넣고 빼기, 호차 고르기와 추가는 진짜와 같게 화면 안에서 동작한다
/// - 불러오기와 다시 받기는 호출만 기록하고 상태를 바꾸지 않는다 (갤러리 상태를 지키려고)
/// - 저장과 초기화는 [onSave], [onReset]이 있으면 그 결과를, 없으면 성공하고 서버처럼 상태가 바뀐다
class FakeTransportAssignNotifier extends TransportAssignNotifier {
  FakeTransportAssignNotifier({
    AssignState initial = const AssignState(),
    this.onSave,
    this.onReset,
  }) {
    state = initial;
  }

  Future<AssignSaveResult> Function(FakeTransportAssignNotifier self)? onSave;
  Future<AssignResetResult> Function(FakeTransportAssignNotifier self)? onReset;

  final List<int?> loadCalls = [];
  int refreshCalls = 0;
  int retryCalls = 0;
  final List<int> selectActivityCalls = [];
  final List<List<List<int>>> saveCalls = [];
  int resetCalls = 0;

  /// 화면 밖에서 상태가 바뀐 것처럼 바꾼다
  void setState(AssignState next) => state = next;

  @override
  Future<void> load({int? initialActivityId, String? initialLabel}) async {
    loadCalls.add(initialActivityId);
  }

  @override
  Future<void> retry({int? initialActivityId}) async {
    retryCalls++;
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  Future<void> selectActivity(int activityId) async {
    selectActivityCalls.add(activityId);
    state = state.copyWith(activityId: activityId);
  }

  @override
  Future<AssignSaveResult> save() async {
    if (state.blocker != null || state.busy) return AssignSaveResult.ignored;
    saveCalls.add(state.draft.toRequest());
    if (onSave != null) return onSave!(this);
    final saved = state.draft.withoutEmpty();
    state = state.copyWith(server: saved, draft: saved);
    return AssignSaveResult.saved;
  }

  @override
  Future<AssignResetResult> resetAll() async {
    if (state.busy) return AssignResetResult.ignored;
    resetCalls++;
    if (onReset != null) return onReset!(this);
    state = state.copyWith(
      server: AssignDraft.empty,
      draft: const AssignDraft([[]]),
      activeGroup: 0,
    );
    return AssignResetResult.done;
  }
}
