import 'package:flutter/material.dart';

import '../../core/error/error_messages.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import '../applications/application_widgets.dart';
import '../applications/applications_provider.dart' show FormToggleResult;
import '../applications/form_accept_status.dart';
import 'form_period_sheet.dart';
import 'form_provider.dart' show FormWriteResult;
import 'form_sheets.dart' show SaveOutcome;

/// 쓰기 결과를 지원 접수 흐름이 쓰는 모양으로 바꾼다 (두 화면이 같은 안내 문구를 쓰려고 한 가지로 모은다)
FormToggleResult toggleResultOf(FormWriteResult r) => switch (r) {
  FormWriteResult.done ||
  FormWriteResult.doneAfterError => FormToggleResult.done,
  FormWriteResult.failedUnverified => FormToggleResult.failedUnverified,
  FormWriteResult.ignored => FormToggleResult.ignored,
  _ => FormToggleResult.failedRechecked,
};

/// 흐름이 두 화면의 서버 쓰기를 부르는 입구. 쓰기가 끝날 때마다 서버 양식을 다시 받아 [availability]가 실제 값으로 바뀌어 있어야 한다
abstract interface class FormFlowOps {
  /// 서버가 판단한 지금 접수 상태 (모르면 null)
  FormAvailability? get availability;
  DateTime? get start;
  DateTime? get end;

  /// 서버의 오늘 (응답 머리글. 모르면 null)
  DateTime? get serverToday;

  /// 마지막 실패의 오류 (안내문을 고를 때 읽는다)
  Object? get lastError;

  /// `PATCH /admin/application-form/toggle?isActive=`
  Future<FormToggleResult> setOpen(bool open);

  /// `PATCH /admin/application-form/period`, [alsoOpen]이면 이어서 `toggle?isActive=true`
  Future<({FormToggleResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  });
}

/// 지원 접수 스위치와 기간 저장 흐름. 지원서 관리와 지원서 양식 관리가 같은 코드를 쓴다.
///
/// - 켜짐(접수 중, 접수 예정) → 끄기: 확인 시트(상태별 문구)를 거쳐 끈다
/// - 꺼짐 → 켜기: 확인 시트를 거쳐 켠 뒤, 서버 값을 다시 받아 접수 기간이 이미 끝났으면 바로 "언제까지 더 받을까요?" 시트를 연다.
///   시트를 취소하면 그대로 둔다 (종료로 보이고 서버가 막는다)
/// - 접수 종료: 스위치를 누르면 확인 없이 바로 "언제까지 더 받을까요?" 시트를 연다
/// - 시트에서 저장하면 (1) 기간 저장 (2) 접수 켜기 순서이고, 중간에 실패하면 어디까지 됐는지 알리고 서버 값을 다시 받아 보인다
class FormAvailabilityFlow {
  FormAvailabilityFlow({
    required this.ops,
    required this.context,
    required this.mounted,
    required this.toast,
  });

  final FormFlowOps ops;
  final BuildContext Function() context;
  final bool Function() mounted;
  final void Function(String text, {bool error}) toast;

  bool get _hasPeriod => ops.start != null || ops.end != null;

  void _toastToggle(FormToggleResult r, bool open) {
    final message = formToggleMessage(r, open, error: ops.lastError);
    if (message != null) toast(message.text, error: message.error);
  }

  /// 스위치를 눌렀다 ([wantOn]은 누른 뒤에 바라는 값)
  Future<void> onSwitch(bool wantOn) async {
    final a = ops.availability;
    if (a == null) return;
    if (a == FormAvailability.ended) {
      await reopen();
      return;
    }
    if (!wantOn) {
      if (!a.switchOn) return;
      final ok = await showActivityConfirmSheet(
        context(),
        closeFormConfirm(availability: a, hasPeriod: _hasPeriod),
      );
      if (!ok || !mounted()) return;
      final r = await ops.setOpen(false);
      if (!mounted()) return;
      _toastToggle(r, false);
      return;
    }
    final ok = await showActivityConfirmSheet(context(), openFormConfirm());
    if (!ok || !mounted()) return;
    final r = await ops.setOpen(true);
    if (!mounted()) return;
    if (r == FormToggleResult.done) {
      switch (ops.availability) {
        case FormAvailability.ended:
          await reopen();
          return;
        case FormAvailability.notStarted:
          final start = ops.start;
          toast(
            start == null
                ? '접수를 켰어요. 시작 시각이 되면 받아요.'
                : '접수를 켰어요. ${shortDateTime(start)}부터 받아요.',
          );
          return;
        default:
          break;
      }
    }
    _toastToggle(r, true);
  }

  /// "언제까지 더 받을까요?" 시트
  Future<void> reopen() async {
    await showFormPeriodSheet(
      context(),
      mode: FormPeriodSheetMode.reopen,
      initialAlsoOpen: true,
      availability: ops.availability ?? FormAvailability.ended,
      start: ops.start,
      end: ops.end,
      serverToday: ops.serverToday,
      onSubmit: (s, e, _) async =>
          _outcome(await ops.savePeriod(s, e, alsoOpen: true), true),
    );
  }

  /// 기간 바꾸기 시트
  Future<void> editPeriod({bool initialAlsoOpen = true}) async {
    await showFormPeriodSheet(
      context(),
      mode: FormPeriodSheetMode.edit,
      initialAlsoOpen: initialAlsoOpen,
      availability: ops.availability ?? FormAvailability.inactive,
      start: ops.start,
      end: ops.end,
      serverToday: ops.serverToday,
      onSubmit: (s, e, alsoOpen) async =>
          _outcome(await ops.savePeriod(s, e, alsoOpen: alsoOpen), alsoOpen),
    );
  }

  /// 저장 결과를 시트 안 안내(실패)나 스낵바(성공)로 알린다. 성공하면 시트를 닫는다
  SaveOutcome _outcome(
    ({FormToggleResult result, bool periodSaved}) res,
    bool alsoOpen,
  ) {
    switch (res.result) {
      case FormToggleResult.done:
        if (mounted()) {
          if (!alsoOpen) {
            toast('기간을 저장했어요.');
          } else if (ops.availability == FormAvailability.notStarted) {
            toast('기간을 저장했어요. 접수는 켜져 있고 시작 시각부터 받아요.');
          } else {
            toast('기간을 저장하고 접수를 켰어요.');
          }
        }
        return (close: true, error: null);
      case FormToggleResult.ignored:
        return (close: false, error: null);
      case FormToggleResult.failedUnverified:
        return (
          close: false,
          error: res.periodSaved
              ? '기간은 저장했지만 접수가 켜졌는지 확인하지 못했어요. 당겨서 새로고침해 확인해 주세요.'
              : '기간이 저장됐는지 확인하지 못했어요. 당겨서 새로고침해 확인해 주세요.',
        );
      case FormToggleResult.failedRechecked:
        final reason = ErrorMessages.of(ops.lastError);
        return (
          close: false,
          error: res.periodSaved
              ? '기간은 저장했지만 접수를 켜지 못했어요. $reason'
              : '기간을 저장하지 못했어요. $reason',
        );
    }
  }
}
