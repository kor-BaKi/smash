import '../../features/application_form/form_models.dart';
import '../../features/application_form/form_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 지원서 양식 관리. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다. 쓰기는 [result]를 돌려주고 호출을 [calls]에 남긴다
class FakeFormManagementNotifier extends FormManagementNotifier {
  FakeFormManagementNotifier({
    FormManagementState initial = const FormManagementState(),
    this.result = FormWriteResult.done,
    this.afterToggle,
  }) {
    state = initial;
  }

  FormWriteResult result;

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
