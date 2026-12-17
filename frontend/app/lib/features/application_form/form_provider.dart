import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/application_api.dart';
import '../../core/error/error_messages.dart';
import '../activity_admin/activity_day_provider.dart' show serverDayFromHeader;
import 'form_models.dart';

enum FormPhase { loading, ready, failed }

/// 쓰기 동작 하나의 결과 (모든 종류가 같은 이름을 쓴다)
enum FormWriteResult {
  /// 처리했다
  done,

  /// 요청은 실패했지만 서버 값을 다시 받아 보니 이미 원하는 대로 바뀌어 있었다 (응답만 놓쳤다)
  doneAfterError,

  /// 서버가 입력을 받아들이지 않았다 (400)
  invalid,

  /// 대상을 찾을 수 없다 (404)
  gone,

  /// 이미 답변이 있는 질문이라 지울 수 없다 (409 QUESTION_HAS_ANSWERS). 서버는 질문과 답변을 바꾸지 않았다
  hasAnswers,

  /// 실패했다. 서버 값을 다시 받아 맞췄다
  failedRechecked,

  /// 실패했고 서버 값도 받지 못했다 (처리됐는지 모른다)
  failedUnverified,

  /// 이미 처리 중이거나 할 수 없는 동작이라 아무것도 하지 않았다
  ignored,
}

class FormManagementState {
  const FormManagementState({
    this.phase = FormPhase.loading,
    this.form,
    this.counts,
    this.loadError,
    this.busy = false,
    this.lastError,
    this.serverToday,
  });

  final FormPhase phase;
  final ApplicationFormData? form;

  /// 이 양식으로 받은 지원서 수 (받지 못하면 null)
  final ApplicationCounts? counts;
  final Object? loadError;

  /// 쓰기 동작이 가는 중이다 (이 동안 다른 쓰기를 하지 않는다)
  final bool busy;
  final Object? lastError;

  /// 서버의 오늘 (응답 머리글의 시각을 한국 날짜로). 앱은 자기 시계를 쓰지 않는다. 모르면 null
  final DateTime? serverToday;

  FormManagementState copyWith({
    FormPhase? phase,
    ApplicationFormData? form,
    ApplicationCounts? counts,
    bool clearCounts = false,
    Object? loadError,
    bool clearLoadError = false,
    bool? busy,
    Object? lastError,
    bool clearLastError = false,
    DateTime? serverToday,
  }) {
    return FormManagementState(
      phase: phase ?? this.phase,
      form: form ?? this.form,
      counts: clearCounts ? null : (counts ?? this.counts),
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      busy: busy ?? this.busy,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      serverToday: serverToday ?? this.serverToday,
    );
  }
}

int? _statusOf(Object e) => e is DioException ? e.response?.statusCode : null;

/// 서버에 양식이 하나도 없다 (`getLatestForm`이 404 RESOURCE_NOT_FOUND). 처음 한 번은 새 양식 만들기로 시작할 수 있다
bool isFormNotFound(Object? error) => error != null && _statusOf(error) == 404;

/// 지원서 양식 관리. 서버 호출은 [ApplicationApi]와 같은 경로와 값이다:
/// 양식 `GET /admin/application-form`, 새 양식 `POST /admin/application-form`, 기간 `PATCH .../period`,
/// 질문 추가 `POST .../questions`, 삭제 `DELETE .../questions/{id}`, 순서 `PATCH .../questions/order`.
/// 접수 열기와 마감 `PATCH .../toggle?isActive=`도 여기서 한다 (지원서 관리 화면은 자기 `ApplicationsNotifier`로 같은 호출을 한다).
///
/// 모든 쓰기는 끝나면(실패해도) 서버 값을 다시 받아 화면을 맞추고, 처리 중에는 다른 쓰기를 하지 않는다.
/// 응답을 못 받은 경우에는 다시 받은 서버 값이 이미 원하는 대로인지 보고 중복 처리를 막는다
class FormManagementNotifier extends StateNotifier<FormManagementState> {
  FormManagementNotifier() : super(const FormManagementState());

  int _seq = 0;

  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.form == null) {
      state = state.copyWith(phase: FormPhase.loading, clearLoadError: true);
    }
    try {
      final response = await ApplicationApi.getFormResponse();
      final data = (response.data as Map)['data'] as Map<String, dynamic>;
      final counts = await _fetchCounts();
      if (seq != _seq) return;
      state = state.copyWith(
        phase: FormPhase.ready,
        serverToday: serverDayFromHeader(response.headers.value('date')),
        form: ApplicationFormData.fromJson(data),
        counts: counts,
        clearCounts: counts == null,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (!(silent && state.phase == FormPhase.ready)) {
        state = state.copyWith(phase: FormPhase.failed, loadError: e);
      }
    }
  }

  Future<void> refresh() => load(silent: true);

  /// 이 양식으로 받은 지원서 수. 받지 못하면 null이다 (양식 화면은 그대로 쓴다)
  Future<ApplicationCounts?> _fetchCounts() async {
    try {
      final list = await ApplicationApi.getApplications();
      return ApplicationCounts(
        total: list.length,
        pending: list.where((e) => (e as Map)['status'] == 'PENDING').length,
      );
    } catch (_) {
      return null;
    }
  }

  /// 양식과 지원서 수를 다시 받는다. 양식을 받았으면 true
  Future<bool> _reload() async {
    final seq = ++_seq;
    try {
      final response = await ApplicationApi.getFormResponse();
      final data = (response.data as Map)['data'] as Map<String, dynamic>;
      final counts = await _fetchCounts();
      if (seq != _seq) return true;
      state = state.copyWith(
        phase: FormPhase.ready,
        serverToday: serverDayFromHeader(response.headers.value('date')),
        form: ApplicationFormData.fromJson(data),
        counts: counts,
        clearCounts: counts == null,
        clearLoadError: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 쓰기 한 번의 공통 흐름. [verify]는 실패했을 때 다시 받은 서버 값이 이미 원하는 상태인지 알려 준다
  Future<FormWriteResult> _write(
    Future<void> Function() request, {
    required bool Function(
      ApplicationFormData before,
      ApplicationFormData after,
    )
    verify,
  }) async {
    final before = state.form;
    if (state.busy || before == null) return FormWriteResult.ignored;
    state = state.copyWith(busy: true, clearLastError: true);
    Object? error;
    try {
      await request();
    } catch (e) {
      error = e;
    }
    final reloaded = await _reload();
    state = state.copyWith(busy: false);
    if (error == null) return FormWriteResult.done;
    state = state.copyWith(lastError: error);
    final status = _statusOf(error);
    if (status == 404) return FormWriteResult.gone;
    if (status == 400) return FormWriteResult.invalid;
    if (status == 409 &&
        ErrorMessages.codeOf(error) == 'QUESTION_HAS_ANSWERS') {
      return FormWriteResult.hasAnswers;
    }
    final after = state.form;
    if (reloaded && after != null && verify(before, after)) {
      return FormWriteResult.doneAfterError;
    }
    return reloaded
        ? FormWriteResult.failedRechecked
        : FormWriteResult.failedUnverified;
  }

  /// 지원 접수 열기와 마감. 값을 직접 정해서 보내므로(토글이 아니다) 다시 보내도 안전하다.
  /// `PATCH /admin/application-form/toggle?isActive=` (지원서 관리 화면과 같은 호출)
  Future<FormWriteResult> setActive(bool open) => _write(
    () => ApplicationApi.toggleForm(open),
    verify: (before, after) => after.isActive == open,
  );

  /// 질문 추가 (맨 아래에 들어간다)
  Future<FormWriteResult> addQuestion(NewQuestionInput input) => _write(
    () => ApplicationApi.addQuestion(
      input.content.trim(),
      input.kind.serverName,
      input.isRequired,
      options: input.kind == QuestionKind.select ? input.options.trim() : null,
    ).then((_) {}),
    verify: (before, after) =>
        after.questions.length > before.questions.length &&
        after.questions.last.content == input.content.trim(),
  );

  /// 질문 삭제 (되돌릴 수 없다). 확인은 부르는 쪽이 먼저 받는다
  Future<FormWriteResult> deleteQuestion(int id) {
    if (state.form?.questions.any((q) => q.id == id) != true) {
      return Future.value(FormWriteResult.ignored);
    }
    return _write(
      () => ApplicationApi.deleteQuestion(id).then((_) {}),
      verify: (before, after) => !after.questions.any((q) => q.id == id),
    );
  }

  /// 질문 하나를 위나 아래로 한 칸 옮긴다 ([delta]는 -1 또는 1). 서버에는 옮긴 뒤의 질문 id 순서를 통째로 보낸다
  Future<FormWriteResult> moveQuestion(int id, int delta) {
    final questions = state.form?.questions ?? const [];
    final index = questions.indexWhere((q) => q.id == id);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= questions.length) {
      return Future.value(FormWriteResult.ignored);
    }
    final ids = [for (final q in questions) q.id];
    ids.insert(target, ids.removeAt(index));
    return _write(
      () => ApplicationApi.reorderQuestions(ids).then((_) {}),
      verify: (before, after) {
        final now = [for (final q in after.questions) q.id];
        return now.length == ids.length &&
            [
              for (var i = 0; i < now.length; i++) now[i] == ids[i],
            ].every((e) => e);
      },
    );
  }

  /// 지원 기간 (시작과 마감 시각, 없으면 null). 서버가 이 값으로 접수 가능 여부(accepting)를 계산한다. 스위치 값(isActive)은 바꾸지 않는다
  Future<FormWriteResult> setPeriod(DateTime? start, DateTime? end) => _write(
    () => ApplicationApi.updatePeriod(
      start?.toIso8601String(),
      end?.toIso8601String(),
    ),
    verify: (before, after) =>
        _same(after.start, start) && _same(after.end, end),
  );

  /// 접수 기간 저장 뒤 [alsoOpen]이면 이어서 접수를 켠다. 각 호출은 [setPeriod]와 [setActive]이고 서버 호출은 그대로이다
  /// (`PATCH .../period`, `PATCH .../toggle?isActive=true`, 이미 켜져 있어도 같은 값이라 안전하다).
  /// 기간 저장이 끝나고 접수 켜기가 실패하면 `periodSaved`가 true이다. 각 단계 뒤에 서버 양식을 다시 받는다
  Future<({FormWriteResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) async {
    final first = await setPeriod(start, end);
    final ok =
        first == FormWriteResult.done ||
        first == FormWriteResult.doneAfterError;
    if (!ok) return (result: first, periodSaved: false);
    if (!alsoOpen) return (result: first, periodSaved: true);
    final second = await setActive(true);
    return (result: second, periodSaved: true);
  }

  static bool _same(DateTime? a, DateTime? b) =>
      (a == null && b == null) ||
      (a != null && b != null && a.isAtSameMomentAs(b));

  /// 새 양식 만들기: 현재 양식은 마감되고 새 양식이 가장 최근 양식이 된다. 확인은 부르는 쪽이 먼저 받는다.
  /// 실패했는데 서버의 양식 id가 바뀌어 있으면(또는 처음 양식이 생겼으면) 이미 만들어진 것이다 (중복으로 만들지 않는다).
  /// 서버에 양식이 하나도 없을 때도 만들 수 있다 (서버는 이전 양식이 없어도 만든다)
  Future<FormWriteResult> createForm({required bool copyQuestions}) async {
    if (state.busy) return FormWriteResult.ignored;
    if (state.form != null) {
      return _write(
        () => ApplicationApi.createForm(
          copyQuestions: copyQuestions,
        ).then((_) {}),
        verify: (before, after) => after.id != before.id,
      );
    }
    state = state.copyWith(busy: true, clearLastError: true);
    Object? error;
    try {
      await ApplicationApi.createForm(copyQuestions: false);
    } catch (e) {
      error = e;
    }
    final reloaded = await _reload();
    state = state.copyWith(busy: false);
    if (error == null) return FormWriteResult.done;
    state = state.copyWith(lastError: error);
    if (_statusOf(error) == 400) return FormWriteResult.invalid;
    if (reloaded && state.form != null) return FormWriteResult.doneAfterError;
    return reloaded
        ? FormWriteResult.failedRechecked
        : FormWriteResult.failedUnverified;
  }
}

final formManagementProvider =
    StateNotifierProvider.autoDispose<
      FormManagementNotifier,
      FormManagementState
    >((ref) => FormManagementNotifier());

/// 쓰기 실패 안내에 쓰는 문구 (서버 문구는 ErrorMessages가 거른다. 질문 내용을 담지 않는다)
String formErrorMessage(Object? error) => ErrorMessages.of(error);
