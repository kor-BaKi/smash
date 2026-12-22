import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'free_period_messages.dart';
import 'free_period_models.dart';

/// 기간 시트가 닫히면서 알리는 것
enum PeriodSheetOutcome {
  /// 저장했다 (시트 안에서 서버 호출까지 끝났다)
  done,

  /// 삭제하려고 한다 (확인 시트는 부르는 쪽이 연다)
  delete,
}

DateTime _lastPickable(DateTime today) => DateTime(today.year + 3, 12, 31);

/// 기간 추가와 수정 시트. 시작일과 종료일을 고르고 저장한다.
///
/// - 날짜는 서버의 오늘([today]) 기준이다. 고를 수 있는 날은 오늘부터 3년 뒤 연말까지다
///   (고치는 기간의 시작일이 오늘보다 앞서면 그 시작일부터)
/// - 서버가 판정하기 전에 시트 안에서 미리 알린다: 종료일이 시작일보다 앞, 종료일이 오늘보다 이전, 이미 있는 기간([others])과 겹침.
///   문제가 있으면 저장 단추가 꺼진다
/// - [onSubmit]은 서버에 쓰고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로 시트 안에 문구를 보인다
/// - 수정에서는 "이 기간 삭제하기"가 있다 (눌러도 삭제하지 않고 [PeriodSheetOutcome.delete]로 닫는다)
/// - 값을 바꾼 채 나가려면 확인한다. 저장 중에는 닫을 수 없다
Future<PeriodSheetOutcome?> showFreePeriodEditSheet(
  BuildContext context, {
  FreePeriod? period,
  required DateTime today,
  required List<FreePeriod> others,
  required Future<String?> Function(DateTime start, DateTime end) onSubmit,
  DateTime? initialStart,
  DateTime? initialEnd,
  String? initialError,
}) {
  return showSmashSheet<PeriodSheetOutcome>(
    context: context,
    title: period == null
        ? FreePeriodMessages.addTitle
        : FreePeriodMessages.editTitle,
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _EditSheet(
      period: period,
      today: today,
      others: others,
      onSubmit: onSubmit,
      initialStart: initialStart,
      initialEnd: initialEnd,
      initialError: initialError,
    ),
  );
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({
    required this.period,
    required this.today,
    required this.others,
    required this.onSubmit,
    this.initialStart,
    this.initialEnd,
    this.initialError,
  });

  final FreePeriod? period;
  final DateTime today;
  final List<FreePeriod> others;
  final Future<String?> Function(DateTime start, DateTime end) onSubmit;

  /// 갤러리가 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final String? initialError;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late DateTime? _start = widget.initialStart ?? widget.period?.start;
  late DateTime? _end = widget.initialEnd ?? widget.period?.end;
  bool _saving = false;
  late String? _saveError = widget.initialError;

  bool get _editing => widget.period != null;

  bool get _dirty =>
      _start != widget.period?.start || _end != widget.period?.end;

  PeriodInputProblem get _problem {
    final s = _start;
    final e = _end;
    if (s == null || e == null) return PeriodInputProblem.none;
    return checkPeriodInput(
      start: s,
      end: e,
      today: widget.today,
      others: widget.others,
    );
  }

  bool get _canSave =>
      _start != null &&
      _end != null &&
      _problem == PeriodInputProblem.none &&
      (!_editing || _dirty) &&
      !_saving;

  DateTime get _first {
    final today = dayOnly(widget.today);
    final start = widget.period?.start;
    return start != null && start.isBefore(today) ? start : today;
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final error = await widget.onSubmit(_start!, _end!);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(PeriodSheetOutcome.done);
    } else {
      setState(() {
        _saving = false;
        _saveError = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = FreePeriodMessages.forProblem(_problem);
    final last = _lastPickable(widget.today);
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      busy: _saving,
      busyMessage: FreePeriodMessages.saving,
      message: FreePeriodMessages.leaveMessage,
      stayLabel: FreePeriodMessages.leaveStay,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.lg,
          SmashSpacing.sm,
          SmashSpacing.lg,
          SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashDateField(
              label: FreePeriodMessages.startField,
              value: _start,
              hint: FreePeriodMessages.pickHint,
              firstDate: _first,
              lastDate: last,
              initialDate: widget.today,
              pickerTitle: FreePeriodMessages.startPicker,
              today: widget.today,
              enabled: !_saving,
              onChanged: (d) => setState(() {
                _start = d;
                _saveError = null;
              }),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashDateField(
              label: FreePeriodMessages.endField,
              value: _end,
              hint: FreePeriodMessages.pickHint,
              firstDate: _first,
              lastDate: last,
              initialDate: _start ?? widget.today,
              pickerTitle: FreePeriodMessages.endPicker,
              today: widget.today,
              errorText: problem,
              enabled: !_saving,
              onChanged: (d) => setState(() {
                _end = d;
                _saveError = null;
              }),
            ),
            if (_saveError != null) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashInlineNotice(
                message: _saveError!,
                tone: SmashNoticeTone.danger,
              ),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: _editing
                  ? FreePeriodMessages.saveSubmit
                  : FreePeriodMessages.addSubmit,
              isLoading: _saving,
              onPressed: _canSave ? _save : null,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: FreePeriodMessages.cancel,
              variant: SmashButtonVariant.secondary,
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
            if (_editing) ...[
              const SizedBox(height: SmashSpacing.xs),
              SmashButton(
                label: FreePeriodMessages.deleteInSheet,
                variant: SmashButtonVariant.text,
                onPressed: _saving
                    ? null
                    : () =>
                          Navigator.of(context).pop(PeriodSheetOutcome.delete),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 지난 기간을 눌렀을 때의 읽기 전용 시트: 날짜와 "지난 기간은 수정할 수 없어요."만 보이고, 지울 수만 있다
Future<PeriodSheetOutcome?> showPastPeriodSheet(
  BuildContext context, {
  required FreePeriod period,
  required DateTime today,
}) {
  return showSmashSheet<PeriodSheetOutcome>(
    context: context,
    title: FreePeriodMessages.pastTitle,
    builder: (sheetContext) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.lg,
        SmashSpacing.sm,
        SmashSpacing.lg,
        SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PeriodDatesText(period: period, today: today),
          const SizedBox(height: SmashSpacing.md),
          const SmashInlineNotice(message: FreePeriodMessages.pastNotEditable),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: FreePeriodMessages.deleteConfirm,
            variant: SmashButtonVariant.danger,
            onPressed: () =>
                Navigator.of(sheetContext).pop(PeriodSheetOutcome.delete),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: FreePeriodMessages.close,
            variant: SmashButtonVariant.secondary,
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    ),
  );
}

/// 날짜 두 개와 날수. 좁은 화면, 큰 글자에서는 줄이 바뀌고 잘리지 않는다
class PeriodDatesText extends StatelessWidget {
  const PeriodDatesText({super.key, required this.period, required this.today});

  final FreePeriod period;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: SmashSpacing.xs,
          children: [
            SmashLabel(
              periodDateText(period.start, today),
              style: SmashText.bodyStrong,
            ),
            SmashLabel('~', style: SmashText.bodyStrong),
            SmashLabel(
              periodDateText(period.end, today),
              style: SmashText.bodyStrong,
            ),
          ],
        ),
        SmashLabel(
          FreePeriodMessages.days(period.days),
          style: SmashText.tabular(
            SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// 삭제 확인 시트: 날짜와 영향을 알리고, 확인하면 시트 안에서 지운다.
/// [onConfirm]은 서버에서 지우고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로 시트 안에 문구를 보인다.
/// 지워서 닫히면 true, 돌아가기와 닫기는 false
Future<bool> showDeletePeriodSheet(
  BuildContext context, {
  required FreePeriod period,
  required DateTime today,
  required Future<String?> Function() onConfirm,
  String? initialError,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: FreePeriodMessages.deleteTitle,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _DeleteSheet(
      period: period,
      today: today,
      onConfirm: onConfirm,
      initialError: initialError,
    ),
  );
  return result ?? false;
}

class _DeleteSheet extends StatefulWidget {
  const _DeleteSheet({
    required this.period,
    required this.today,
    required this.onConfirm,
    this.initialError,
  });

  final FreePeriod period;
  final DateTime today;
  final Future<String?> Function() onConfirm;

  /// 갤러리가 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
  final String? initialError;

  @override
  State<_DeleteSheet> createState() => _DeleteSheetState();
}

class _DeleteSheetState extends State<_DeleteSheet> {
  bool _busy = false;
  late String? _error = widget.initialError;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onConfirm();
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => false,
      busy: _busy,
      busyMessage: FreePeriodMessages.deleting,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.lg,
          SmashSpacing.sm,
          SmashSpacing.lg,
          SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PeriodDatesText(period: widget.period, today: widget.today),
            const SizedBox(height: SmashSpacing.md),
            for (final line in FreePeriodMessages.deleteEffects)
              Padding(
                padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.info_outline,
                        size: 20,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.sm),
                    Expanded(child: SmashLabel(line, style: SmashText.body)),
                  ],
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: SmashSpacing.xs),
              SmashInlineNotice(message: _error!, tone: SmashNoticeTone.danger),
            ],
            const SizedBox(height: SmashSpacing.md),
            SmashButton(
              label: FreePeriodMessages.deleteConfirm,
              variant: SmashButtonVariant.danger,
              isLoading: _busy,
              onPressed: _busy ? null : _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: FreePeriodMessages.deleteCancel,
              variant: SmashButtonVariant.secondary,
              autofocus: true,
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
