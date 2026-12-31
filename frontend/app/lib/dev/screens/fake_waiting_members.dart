import '../../features/waiting_members/waiting_member_models.dart';
import '../../features/waiting_members/waiting_members_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 가입 대기 관리. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다. 처리는 [onAction]이 있으면 그 결과를, 없으면 성공한다
class FakeWaitingMembersNotifier extends WaitingMembersNotifier {
  FakeWaitingMembersNotifier({
    WaitingMembersState initial = const WaitingMembersState(),
    this.onRegister,
    this.deleteResult = WaitingDeleteResult.done,
    this.actionResult = WaitingActionResult.done,
  }) {
    state = initial;
  }

  Future<WaitingRegisterOutcome> Function(WaitingRegisterInput input)?
  onRegister;
  WaitingDeleteResult deleteResult;
  WaitingActionResult actionResult;
  final List<String> calls = [];

  @override
  Future<void> load({bool silent = false}) async {
    calls.add('load${silent ? ' silent' : ''}');
  }

  @override
  Future<WaitingActionResult> reject(int id) async {
    calls.add('reject $id');
    return actionResult;
  }

  @override
  Future<WaitingActionResult> restore(int id) async {
    calls.add('restore $id');
    return actionResult;
  }

  @override
  Future<WaitingDeleteResult> delete(int id) async {
    calls.add('delete $id');
    return deleteResult;
  }

  @override
  Future<WaitingRegisterOutcome> register(WaitingRegisterInput input) async {
    calls.add('register ${input.name}');
    if (onRegister != null) return onRegister!(input);
    return const WaitingRegisterOutcome(WaitingRegisterKind.done);
  }
}
