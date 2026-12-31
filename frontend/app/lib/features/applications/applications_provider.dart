import 'dart:typed_data';

import 'package:flutter_file_saver/flutter_file_saver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/application_api.dart';
import '../../core/error/error_messages.dart';
import 'application_models.dart';
import '../activity_admin/activity_day_provider.dart' show serverDayFromHeader;
import 'form_accept_status.dart';

enum ListPhase { loading, ready, failed }

/// 지원 접수 상태(폼)를 아는가
enum FormStatus { unknown, ready, failed }

/// 저장된 접수 기간 (시작과 마감, 없으면 null). 서버가 준 "2026-12-20T18:00:00" 값을 그대로 읽은 것이다
class FormPeriod {
  const FormPeriod({this.start, this.end});

  final DateTime? start;
  final DateTime? end;
}

DateTime? _parseTime(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// 엑셀 파일을 서버에서 받는 함수와 기기에 저장하는 함수. 테스트와 갤러리는 이것을 바꿔 끼운다 (파일 저장기는 기기에 의존한다)
typedef ApplicationExcelFetcher = Future<List<int>> Function();
typedef ApplicationExcelSaver = Future<void> Function(Uint8List bytes);

final applicationExcelFetcherProvider = Provider<ApplicationExcelFetcher>(
  (ref) => ApplicationApi.exportToExcel,
);

final applicationExcelSaverProvider = Provider<ApplicationExcelSaver>(
  (ref) =>
      (bytes) => FlutterFileSaver().writeFileAsBytes(
        fileName: 'applications.xlsx',
        bytes: bytes,
      ),
);

enum ExportResult {
  /// 저장할 곳을 고르다가 그만두었다 (실패가 아니다)
  cancelled,

  /// 저장했다
  done,

  /// 서버에서 파일을 받지 못했다
  fetchFailed,

  /// 받았지만 기기에 저장하지 못했다
  saveFailed,

  /// 이미 내보내는 중이다
  ignored,
}

enum AcceptAllKind {
  /// 서버가 처리했고 결과를 받았다
  done,

  /// 요청이 실패해서 서버의 현재 목록을 다시 받았다 (실제 상태를 보여 줄 수 있다)
  failedRechecked,

  /// 요청이 실패했고 서버의 현재 목록도 받지 못했다 (실제로 처리됐는지 모른다. 확인하기 전에는 다시 실행하지 못한다)
  failedUnverified,

  /// 이미 실행 중이거나 합격시킬 지원서가 없거나 서버 상태를 먼저 확인해야 해서 아무것도 하지 않았다
  ignored,
}

class AcceptAllOutcome {
  const AcceptAllOutcome(
    this.kind, {
    this.result,
    this.error,
    this.previewAccept,
  });

  final AcceptAllKind kind;
  final AcceptAllResult? result;
  final Object? error;

  /// 실행하려던 때 미리 센 합격 수 (결과 숫자와 다른지 비교하는 데 쓴다)
  final int? previewAccept;
}

enum FormToggleResult { done, failedRechecked, failedUnverified, ignored }

class ApplicationsState {
  const ApplicationsState({
    this.phase = ListPhase.loading,
    this.items = const [],
    this.loadError,
    this.formOpen,
    this.formAvailability,
    this.formPeriod,
    this.formServerToday,
    this.formStatus = FormStatus.unknown,
    this.toggling = false,
    this.acceptingAll = false,
    this.needsRecheck = false,
    this.exporting = false,
  });

  final ListPhase phase;
  final List<ApplicationRecord> items;
  final Object? loadError;

  /// 지원 접수 중인가 (모르면 null)
  final bool? formOpen;

  /// 서버가 판단한 실제 접수 상태 (받는 중, 꺼 둠, 시작 전, 마감 지남). 이전 서버면 isActive와 accepting으로 대신한 값. 모르면 null
  final FormAvailability? formAvailability;

  /// 저장된 접수 기간 (모르면 null)
  final FormPeriod? formPeriod;

  /// 서버의 오늘 (응답 머리글. 모르면 null)
  final DateTime? formServerToday;
  final FormStatus formStatus;
  final bool toggling;

  /// 전체 합격 요청이 가는 중이다 (이 동안 다시 누를 수 없다)
  final bool acceptingAll;

  /// 전체 합격이 실제로 처리됐는지 모르는 상태다. 서버 목록을 다시 받을 때까지 전체 합격을 막는다
  final bool needsRecheck;
  final bool exporting;

  AcceptAllPreview get preview => AcceptAllPreview.of(items);

  int countOf(ApplicationStatus status) =>
      items.where((a) => a.status == status).length;

  ApplicationsState copyWith({
    ListPhase? phase,
    List<ApplicationRecord>? items,
    Object? loadError,
    bool clearLoadError = false,
    bool? formOpen,
    FormAvailability? formAvailability,
    FormPeriod? formPeriod,
    DateTime? formServerToday,
    FormStatus? formStatus,
    bool? toggling,
    bool? acceptingAll,
    bool? needsRecheck,
    bool? exporting,
  }) {
    return ApplicationsState(
      phase: phase ?? this.phase,
      items: items ?? this.items,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      formOpen: formOpen ?? this.formOpen,
      formAvailability: formAvailability ?? this.formAvailability,
      formPeriod: formPeriod ?? this.formPeriod,
      formServerToday: formServerToday ?? this.formServerToday,
      formStatus: formStatus ?? this.formStatus,
      toggling: toggling ?? this.toggling,
      acceptingAll: acceptingAll ?? this.acceptingAll,
      needsRecheck: needsRecheck ?? this.needsRecheck,
      exporting: exporting ?? this.exporting,
    );
  }
}

/// 지원서 목록. 서버 호출은 [ApplicationApi]와 같은 경로와 값이다
/// (`GET /admin/applications`, `GET /admin/application-form`, `PATCH /admin/applications/accept-all`,
/// `PATCH /admin/application-form/toggle`, `GET /admin/applications/export`).
/// 전체 합격은 되돌릴 수 없어서 실행 중에는 다시 실행하지 못하고, 실패하면 서버 목록을 다시 받아 실제 상태를 보여 준다
class ApplicationsNotifier extends StateNotifier<ApplicationsState> {
  ApplicationsNotifier() : super(const ApplicationsState());

  int _seq = 0;

  /// 목록과 지원 접수 상태를 받는다. [silent]이면 보이던 내용을 그대로 두고 조용히 바꾼다 (당겨서 새로고침, 앱 복귀)
  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.items.isEmpty) {
      state = state.copyWith(phase: ListPhase.loading, clearLoadError: true);
    }
    final results = await Future.wait([_fetchList(), _fetchForm()]);
    if (seq != _seq) return;
    final list = results[0] as _ListFetch;
    final form = results[1] as _FormFetch;
    var next = state;
    if (form.error == null) {
      next = next.copyWith(
        formOpen: form.open,
        formAvailability: form.availability,
        formPeriod: form.period,
        formServerToday: form.serverToday,
        formStatus: FormStatus.ready,
      );
    } else if (next.formStatus != FormStatus.ready) {
      next = next.copyWith(formStatus: FormStatus.failed);
    }
    if (list.error == null) {
      state = next.copyWith(
        phase: ListPhase.ready,
        items: list.items,
        clearLoadError: true,
        needsRecheck: false,
      );
    } else if (!(silent && state.phase == ListPhase.ready)) {
      state = next.copyWith(phase: ListPhase.failed, loadError: list.error);
    } else {
      state = next;
    }
  }

  Future<void> refresh() => load(silent: true);

  Future<_ListFetch> _fetchList() async {
    try {
      final data = await ApplicationApi.getApplications();
      return _ListFetch([
        for (final e in data)
          ?ApplicationRecord.tryFromJson(e as Map<String, dynamic>),
      ], null);
    } catch (e) {
      return _ListFetch(const [], e);
    }
  }

  Future<_FormFetch> _fetchForm() async {
    try {
      final response = await ApplicationApi.getFormResponse();
      final data = (response.data as Map)['data'] as Map<String, dynamic>;
      final v = FormAvailability.parse(data);
      return _FormFetch(
        open: v.isActive,
        availability: v.availability,
        period: FormPeriod(
          start: _parseTime(data['startDate']),
          end: _parseTime(data['endDate']),
        ),
        serverToday: serverDayFromHeader(response.headers.value('date')),
      );
    } catch (e) {
      return _FormFetch(error: e);
    }
  }

  /// 전체 합격. 확인은 부르는 쪽이 먼저 받는다. 실행 중에는 다시 실행하지 않는다
  Future<AcceptAllOutcome> acceptAll() async {
    final preview = state.preview;
    if (state.acceptingAll || state.needsRecheck || !preview.canRun) {
      return const AcceptAllOutcome(AcceptAllKind.ignored);
    }
    state = state.copyWith(acceptingAll: true);
    Object? error;
    AcceptAllResult? result;
    try {
      final data = await ApplicationApi.acceptAll();
      result = AcceptAllResult.fromJson(data);
    } catch (e) {
      error = e;
    }
    // 끝나면(성공이든 실패든) 서버 목록을 다시 받아 실제 상태를 맞춘다
    final reloaded = await _reloadList();
    if (result != null) {
      state = state.copyWith(acceptingAll: false);
      return AcceptAllOutcome(
        AcceptAllKind.done,
        result: result,
        previewAccept: preview.willAccept,
      );
    }
    if (!reloaded && !ErrorMessages.isConcurrent(error)) {
      // 처리됐는지 모른다: 서버 목록을 받을 때까지 다시 실행하지 못한다
      state = state.copyWith(acceptingAll: false, needsRecheck: true);
      return AcceptAllOutcome(AcceptAllKind.failedUnverified, error: error);
    }
    state = state.copyWith(acceptingAll: false);
    return AcceptAllOutcome(AcceptAllKind.failedRechecked, error: error);
  }

  /// 목록만 다시 받는다. 받았으면 true
  Future<bool> _reloadList() async {
    final seq = ++_seq;
    final list = await _fetchList();
    if (seq != _seq) return true;
    if (list.error != null) return false;
    state = state.copyWith(
      phase: ListPhase.ready,
      items: list.items,
      clearLoadError: true,
      needsRecheck: false,
    );
    return true;
  }

  /// 지원 접수 열기와 닫기. 값을 직접 정해서 보내므로(토글이 아니다) 실패 뒤에 다시 보내도 안전하다.
  /// 끝나면 서버의 접수 상태를 다시 받아 맞춘다
  Future<FormToggleResult> setFormOpen(bool open) async {
    if (state.toggling || state.formStatus != FormStatus.ready) {
      return FormToggleResult.ignored;
    }
    state = state.copyWith(toggling: true);
    var failed = false;
    try {
      await ApplicationApi.toggleForm(open);
    } catch (e) {
      failed = true;
      lastFormError = e;
    }
    final form = await _fetchForm();
    if (form.error == null) {
      state = state.copyWith(
        toggling: false,
        formOpen: form.open,
        formAvailability: form.availability,
        formPeriod: form.period,
        formServerToday: form.serverToday,
      );
      return failed ? FormToggleResult.failedRechecked : FormToggleResult.done;
    }
    state = state.copyWith(toggling: false);
    if (failed && ErrorMessages.isConcurrent(lastFormError)) {
      return FormToggleResult.failedRechecked;
    }
    return failed ? FormToggleResult.failedUnverified : FormToggleResult.done;
  }

  /// 마지막으로 실패한 접수 기간 저장이나 스위치 변경의 오류 (실패 안내문을 고를 때 읽는다)
  Object? lastFormError;

  void _applyForm(_FormFetch form) {
    state = state.copyWith(
      toggling: false,
      formOpen: form.open,
      formAvailability: form.availability,
      formPeriod: form.period,
      formServerToday: form.serverToday,
    );
  }

  static bool _sameTime(DateTime? a, DateTime? b) =>
      (a == null && b == null) ||
      (a != null && b != null && a.isAtSameMomentAs(b));

  /// 접수 기간 저장: `PATCH /admin/application-form/period`로 시작과 마감을 보내고, [alsoOpen]이면 이어서
  /// `PATCH /admin/application-form/toggle?isActive=true`를 보낸다 (이미 켜져 있어도 같은 값이라 안전하다).
  /// 각 호출 뒤에 서버 양식을 다시 받아 실제 상태를 보여 주고, 응답을 못 받았어도 다시 받은 값이 이미 원하는 대로면 처리된 것으로 본다.
  /// 기간 저장이 끝나고 접수 켜기가 실패하면 `periodSaved`가 true이다
  Future<({FormToggleResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) async {
    if (state.toggling || state.formStatus != FormStatus.ready) {
      return (result: FormToggleResult.ignored, periodSaved: false);
    }
    state = state.copyWith(toggling: true);
    Object? error;
    try {
      await ApplicationApi.updatePeriod(
        start?.toIso8601String(),
        end?.toIso8601String(),
      );
    } catch (e) {
      error = e;
    }
    var form = await _fetchForm();
    if (form.error == null) _applyForm(form);
    var saved = error == null;
    if (!saved && form.error == null) {
      saved =
          _sameTime(form.period?.start, start) &&
          _sameTime(form.period?.end, end);
    }
    if (!saved) {
      lastFormError = error;
      state = state.copyWith(toggling: false);
      return (
        result: form.error == null
            ? FormToggleResult.failedRechecked
            : FormToggleResult.failedUnverified,
        periodSaved: false,
      );
    }
    if (!alsoOpen) {
      state = state.copyWith(toggling: false);
      return (result: FormToggleResult.done, periodSaved: true);
    }
    error = null;
    try {
      await ApplicationApi.toggleForm(true);
    } catch (e) {
      error = e;
    }
    form = await _fetchForm();
    if (form.error == null) _applyForm(form);
    final opened =
        error == null ||
        (form.error == null && form.availability?.switchOn == true);
    state = state.copyWith(toggling: false);
    if (!opened) {
      lastFormError = error;
      return (
        result: form.error == null
            ? FormToggleResult.failedRechecked
            : FormToggleResult.failedUnverified,
        periodSaved: true,
      );
    }
    return (result: FormToggleResult.done, periodSaved: true);
  }

  /// 엑셀 내보내기. 서버에서 받는 것과 기기에 저장하는 것의 실패를 구분한다
  Future<(ExportResult, Object?)> exportExcel(
    ApplicationExcelFetcher fetch,
    ApplicationExcelSaver save,
  ) async {
    if (state.exporting) return (ExportResult.ignored, null);
    state = state.copyWith(exporting: true);
    try {
      final List<int> bytes;
      try {
        bytes = await fetch();
      } catch (e) {
        return (ExportResult.fetchFailed, e);
      }
      try {
        await save(Uint8List.fromList(bytes));
      } on FileSaverCancelledException {
        return (ExportResult.cancelled, null);
      } catch (e) {
        return (ExportResult.saveFailed, e);
      }
      return (ExportResult.done, null);
    } finally {
      state = state.copyWith(exporting: false);
    }
  }
}

class _ListFetch {
  _ListFetch(this.items, this.error);

  final List<ApplicationRecord> items;
  final Object? error;
}

class _FormFetch {
  _FormFetch({
    this.open,
    this.availability,
    this.period,
    this.serverToday,
    this.error,
  });

  final bool? open;
  final FormAvailability? availability;
  final FormPeriod? period;
  final DateTime? serverToday;
  final Object? error;
}

final applicationsProvider =
    StateNotifierProvider.autoDispose<ApplicationsNotifier, ApplicationsState>(
      (ref) => ApplicationsNotifier(),
    );
