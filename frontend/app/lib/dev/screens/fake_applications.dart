import '../../features/applications/form_accept_status.dart';
import '../../features/applications/application_detail_provider.dart';
import '../../features/applications/applications_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 지원서 목록. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다. 전체 합격은 [onAcceptAll]이 있으면 그 결과를, 없으면 성공한다
class FakeApplicationsNotifier extends ApplicationsNotifier {
  FakeApplicationsNotifier({
    ApplicationsState initial = const ApplicationsState(),
    this.onAcceptAll,
    this.availabilityAfterToggle,
    this.periodSaved,
    this.saveResult = FormToggleResult.done,
  }) {
    state = initial;
  }

  Future<AcceptAllOutcome> Function()? onAcceptAll;

  /// 있으면 접수 스위치를 바꾼 뒤 서버에서 다시 받은 값처럼 상태를 바꾼다 (formOpen은 누른 값, formAvailability는 이 값). 없으면 상태는 그대로이다
  FormAvailability? availabilityAfterToggle;

  /// 기간 저장의 결과와, 기간 저장이 끝났는지 (접수 켜기만 실패한 경우를 만들 때). 없으면 결과가 done일 때만 true
  FormToggleResult saveResult;
  bool? periodSaved;
  final List<String> calls = [];

  @override
  Future<void> load({bool silent = false}) async {
    calls.add('load${silent ? ' silent' : ''}');
  }

  @override
  Future<AcceptAllOutcome> acceptAll() async {
    calls.add('acceptAll');
    if (onAcceptAll != null) return onAcceptAll!();
    return const AcceptAllOutcome(AcceptAllKind.ignored);
  }

  @override
  Future<({FormToggleResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) async {
    calls.add(
      'savePeriod ${start == null ? 'null' : start.toIso8601String()} ${end == null ? 'null' : end.toIso8601String()} $alsoOpen',
    );
    if (availabilityAfterToggle != null && alsoOpen) {
      state = state.copyWith(
        formOpen: true,
        formAvailability: availabilityAfterToggle,
      );
    }
    return (
      result: saveResult,
      periodSaved: periodSaved ?? saveResult == FormToggleResult.done,
    );
  }

  @override
  Future<FormToggleResult> setFormOpen(bool open) async {
    calls.add('form $open');
    if (availabilityAfterToggle != null) {
      state = state.copyWith(
        formOpen: open,
        formAvailability: availabilityAfterToggle,
      );
    }
    return FormToggleResult.done;
  }
}

class FakeApplicationDetailNotifier extends ApplicationDetailNotifier {
  FakeApplicationDetailNotifier(
    super.id, {
    ApplicationDetailState initial = const ApplicationDetailState(),
    this.onAction,
  }) {
    state = initial;
  }

  /// 동작의 결과를 정한다 (이름은 accept, reject, cancelReject)
  ApplicationActionResult Function(String name)? onAction;
  final List<String> calls = [];

  @override
  Future<void> load({bool silent = false}) async {
    calls.add('load${silent ? ' silent' : ''}');
  }

  ApplicationActionResult _do(String name) {
    calls.add(name);
    return onAction?.call(name) ?? ApplicationActionResult.done;
  }

  @override
  Future<ApplicationActionResult> accept() async => _do('accept');

  @override
  Future<ApplicationActionResult> reject() async => _do('reject');

  @override
  Future<ApplicationActionResult> cancelReject() async => _do('cancelReject');

  @override
  Future<MemoResult> addMemo(String content) async {
    calls.add('addMemo $content');
    return MemoResult.done;
  }

  @override
  Future<MemoResult> deleteMemo(int memoId) async {
    calls.add('deleteMemo $memoId');
    return MemoResult.done;
  }
}
