import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../free_period_admin/free_period_models.dart'
    show dayOnly, periodDateText;
import 'semester_admin_messages.dart';
import 'semester_admin_models.dart';

/// 학기 시트가 닫히면서 알리는 것
enum SemesterSheetOutcome {
  /// 저장했다 (시트 안에서 서버 호출까지 끝났다)
  done,

  /// 삭제하려고 한다 (확인 시트는 부르는 쪽이 연다)
  delete,
}

DateTime _lastPickable(DateTime today) => DateTime(today.year + 3, 12, 31);

/// 시작일은 과거도 고를 수 있다 (이미 시작한 학기를 늦게 등록하는 경우): 작년 1월 1일부터
DateTime _firstStart(DateTime today, AdminSemester? semester) {
  final base = DateTime(today.year - 1, 1, 1);
  final own = semester?.start;
  return own != null && own.isBefore(base) ? own : base;
}

/// 학기 추가와 수정 시트. 시작일과 종강일을 고르고 저장한다.
///
/// - 날짜는 서버의 오늘([today]) 기준이다. 종강일은 오늘부터 고를 수 있고, 시작일은 과거도 고를 수 있다
/// - 서버가 판정하기 전에 시트 안에서 미리 알린다: 종강일이 시작일보다 앞, 종강일이 오늘보다 이전, 이미 있는 학기([others])와 겹침
///   (겹치면 겹치는 학기의 날짜를 알린다). 문제가 있으면 저장 단추가 꺼진다
/// - 진행 중인 학기를 고칠 때는 "이미 만든 활동은 그대로 남고 앞으로 만들 활동에만 적용돼요" 안내가 있다
/// - [onSubmit]은 서버에 쓰고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로 시트 안에 문구를 보인다
/// - 수정에서는 "이 학기 삭제하기"가 있다 (눌러도 삭제하지 않고 [SemesterSheetOutcome.delete]로 닫는다)
/// - 값을 바꾼 채 나가려면 확인한다. 저장 중에는 닫을 수 없다
Future<SemesterSheetOutcome?> showSemesterEditSheet(
  BuildContext context, {
  AdminSemester? semester,
  required DateTime today,
  required List<AdminSemester> others,
  required Future<String?> Function(DateTime start, DateTime end) onSubmit,
  DateTime? initialStart,
  DateTime? initialEnd,
  String? initialError,
}) {
  return showSmashSheet<SemesterSheetOutcome>(
    context: context,
    title: semester == null
        ? SemesterAdminMessages.addTitle
        : SemesterAdminMessages.editTitle,
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _EditSheet(
      semester: semester,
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
    required this.semester,
    required this.today,
    required this.others,
    required this.onSubmit,
    this.initialStart,
    this.initialEnd,
    this.initialError,
  });

  final AdminSemester? semester;
  final DateTime today;
  final List<AdminSemester> others;
  final Future<String?> Function(DateTime start, DateTime end) onSubmit;

  /// 갤러리가 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final String? initialError;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late DateTime? _start = widget.initialStart ?? widget.semester?.start;
  late DateTime? _end = widget.initialEnd ?? widget.semester?.end;
  bool _saving = false;
  late String? _saveError = widget.initialError;

  bool get _editing => widget.semester != null;

  bool get _dirty =>
      _start != widget.semester?.start || _end != widget.semester?.end;

  SemesterInputProblem get _problem {
    final s = _start;
    final e = _end;
    if (s == null || e == null) return SemesterInputProblem.none;
    return checkSemesterInput(
      start: s,
      end: e,
      today: widget.today,
      others: widget.others,
    );
  }

  bool get _canSave =>
      _start != null &&
      _end != null &&
      _problem == SemesterInputProblem.none &&
      (!_editing || _dirty) &&
      !_saving;

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final error = await widget.onSubmit(_start!, _end!);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(SemesterSheetOutcome.done);
    } else {
      setState(() {
        _saving = false;
        _saveError = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _start;
    final e = _end;
    final overlapping = s != null && e != null
        ? overlappingSemester(s, e, widget.others)
        : null;
    final problem = SemesterAdminMessages.forProblem(
      _problem,
      overlapping: overlapping,
      today: widget.today,
    );
    final last = _lastPickable(widget.today);
    final endFirst = dayOnly(widget.today);
    final ongoing = widget.semester?.status == SemesterStatus.ongoing;
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      busy: _saving,
      busyMessage: SemesterAdminMessages.saving,
      message: SemesterAdminMessages.leaveMessage,
      stayLabel: SemesterAdminMessages.leaveStay,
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
            if (ongoing) ...[
              const SmashInlineNotice(
                message: SemesterAdminMessages.ongoingEditNotice,
              ),
              const SizedBox(height: SmashSpacing.md),
            ],
            SmashDateField(
              label: SemesterAdminMessages.startField,
              value: _start,
              hint: SemesterAdminMessages.pickHint,
              firstDate: _firstStart(widget.today, widget.semester),
              lastDate: last,
              initialDate: widget.today,
              pickerTitle: SemesterAdminMessages.startPicker,
              today: widget.today,
              enabled: !_saving,
              onChanged: (d) => setState(() {
                _start = d;
                _saveError = null;
              }),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashDateField(
              label: SemesterAdminMessages.endField,
              value: _end,
              hint: SemesterAdminMessages.pickHint,
              firstDate: endFirst,
              lastDate: last,
              initialDate:
                  s != null && !s.isBefore(endFirst) && !s.isAfter(last)
                  ? s
                  : endFirst,
              pickerTitle: SemesterAdminMessages.endPicker,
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
                  ? SemesterAdminMessages.saveSubmit
                  : SemesterAdminMessages.addSubmit,
              isLoading: _saving,
              onPressed: _canSave ? _save : null,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: SemesterAdminMessages.cancel,
              variant: SmashButtonVariant.secondary,
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
            if (_editing) ...[
              const SizedBox(height: SmashSpacing.xs),
              SmashButton(
                label: SemesterAdminMessages.deleteInSheet,
                variant: SmashButtonVariant.text,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(
                        context,
                      ).pop(SemesterSheetOutcome.delete),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 날짜 두 개와 날수. 좁은 화면, 큰 글자에서는 줄이 바뀌고 잘리지 않는다
class SemesterDatesText extends StatelessWidget {
  const SemesterDatesText({
    super.key,
    required this.semester,
    required this.today,
  });

  final AdminSemester semester;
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
              periodDateText(semester.start, today),
              style: SmashText.bodyStrong,
            ),
            SmashLabel('~', style: SmashText.bodyStrong),
            SmashLabel(
              periodDateText(semester.end, today),
              style: SmashText.bodyStrong,
            ),
          ],
        ),
        SmashLabel(
          SemesterAdminMessages.days(semester.days),
          style: SmashText.tabular(
            SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// 삭제 확인 시트: 날짜와 영향을 알리고, 확인하면 시트 안에서 지운다. 지울 수 있는 것은 이 시트를 거친 삭제뿐이다.
/// [isLast]이면(등록된 학기가 이것 하나뿐) "등록된 학기가 없으면 방학에도 투표가 올라와요."를 함께 보인다.
/// [onConfirm]은 서버에서 지우고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로 시트 안에 문구를 보인다.
/// 지워서 닫히면 true, 돌아가기와 닫기는 false
Future<bool> showDeleteSemesterSheet(
  BuildContext context, {
  required AdminSemester semester,
  required DateTime today,
  required bool isLast,
  required Future<String?> Function() onConfirm,
  String? initialError,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: SemesterAdminMessages.deleteTitle,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _DeleteSheet(
      semester: semester,
      today: today,
      isLast: isLast,
      onConfirm: onConfirm,
      initialError: initialError,
    ),
  );
  return result ?? false;
}

class _DeleteSheet extends StatefulWidget {
  const _DeleteSheet({
    required this.semester,
    required this.today,
    required this.isLast,
    required this.onConfirm,
    this.initialError,
  });

  final AdminSemester semester;
  final DateTime today;
  final bool isLast;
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
      busyMessage: SemesterAdminMessages.deleting,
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
            SemesterDatesText(semester: widget.semester, today: widget.today),
            const SizedBox(height: SmashSpacing.md),
            if (widget.isLast) ...[
              const SmashInlineNotice(
                message: SemesterAdminMessages.lastSemesterWarning,
                tone: SmashNoticeTone.warning,
              ),
              const SizedBox(height: SmashSpacing.md),
            ],
            for (final line in SemesterAdminMessages.deleteEffects)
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
              label: SemesterAdminMessages.deleteConfirm,
              variant: SmashButtonVariant.danger,
              isLoading: _busy,
              onPressed: _busy ? null : _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: SemesterAdminMessages.deleteCancel,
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
