import '../../features/application_form/form_models.dart';
import '../../features/application_form/form_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 지원서 양식 관리. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다. 쓰기는 [result]를 돌려주고 호출을 [calls]에 남긴다
class FakeFormManagementNotifier extends FormManagementNotifier {
  FakeFormManagementNotifier({
    FormManagementState initial = const FormManagementState(),
    this.result = FormWriteResult.done,
    this.afterToggle,
    this.periodSaved,
  }) {
    state = initial;
  }

  FormWriteResult result;

  /// 기간 저장이 끝났는지 (접수 켜기만 실패한 경우를 만들 때). 없으면 결과가 done일 때만 true
  bool? periodSaved;

  /// 있으면 접수 스위치를 바꾼 뒤 서버에서 다시 받은 양식처럼 상태를 바꾼다 (누른 값을 받아 새 양식을 돌려준다). 없으면 상태는 그대로이다
  ApplicationFormData Function(ApplicationFormData form, bool open)?
  afterToggle;
  final List<String> calls = [];

  @override
  Future<void> load({bool silent = false}) async {
    calls.add('load${silent ? ' silent' : ''}');
  }

  @override
  Future<FormWriteResult> setActive(bool open) async {
    calls.add('toggle $open');
    final change = afterToggle;
    final form = state.form;
    if (change != null && form != null) {
      state = state.copyWith(form: change(form, open));
    }
    return result;
  }

  @override
  Future<FormWriteResult> addQuestion(NewQuestionInput input) async {
    calls.add('add ${input.kind.serverName} ${input.isRequired}');
    return result;
  }

  @override
  Future<FormWriteResult> deleteQuestion(int id) async {
    calls.add('delete $id');
    return result;
  }

  @override
  Future<FormWriteResult> moveQuestion(int id, int delta) async {
    calls.add('move $id $delta');
    return result;
  }

  @override
  Future<({FormWriteResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) async {
    calls.add(
      'savePeriod ${start == null ? 'null' : start.toIso8601String()} ${end == null ? 'null' : end.toIso8601String()} $alsoOpen',
    );
    final change = afterToggle;
    final form = state.form;
    if (change != null && form != null && alsoOpen) {
      state = state.copyWith(form: change(form, true));
    }
    return (
      result: result,
      periodSaved: periodSaved ?? result == FormWriteResult.done,
    );
  }

  @override
  Future<FormWriteResult> setPeriod(DateTime? start, DateTime? end) async {
    calls.add('period');
    return result;
  }

  @override
  Future<FormWriteResult> createForm({required bool copyQuestions}) async {
    calls.add('create $copyQuestions');
    return result;
  }
}
