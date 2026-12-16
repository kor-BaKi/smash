import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../applications/form_accept_status.dart';
import 'form_sheets.dart' show SaveOutcome;

/// 시트 두 모드: 기간 바꾸기([edit])와 접수 기간이 끝난 양식을 다시 여는 "언제까지 더 받을까요?"([reopen])
enum FormPeriodSheetMode { edit, reopen }

/// 저장 한 번의 입력: 시작, 마감(없으면 null), 접수도 함께 켜기
typedef PeriodSaveRequest =
    Future<SaveOutcome> Function(DateTime? start, DateTime? end, bool alsoOpen);

/// 마감을 새로 제안할 때 서버 오늘에서 더하는 날수 (일주일)
const defaultExtendDays = 7;

/// "시각 직접 정하기"를 처음 켤 때 채우는 시각 (그날 18시)
const defaultExactHour = 18;

/// 마감 시각을 직접 고를 때의 제약. **00:00은 고를 수 없다**: 00:00은 저장하면 "전날 끝까지"(날짜 단위 마감)와 같은 값이라
/// 둘을 구분할 수 없고, 헷갈리게 두는 것보다 막는 편이 단순하다. 그날 끝까지를 원하면 "시각 직접 정하기"를 끄면 된다
SmashDateTimeConstraints formEndConstraints({
  required DateTime firstDay,
  DateTime? current,
}) => SmashDateTimeConstraints(
  firstDate: firstDay,
  lastDate: DateTime(2035, 12, 31),
  isSelectable: (v) => !(v.hour == 0 && v.minute == 0),
  initialValue: current,
);

/// 접수 기간 시트. 같은 컴포넌트의 두 모드이다.
///
/// - 마감은 날짜를 고르면 "그날 끝까지"를 뜻하고, 저장할 때는 다음 날 00:00으로 보낸다 (시간대 표시 없이 지금 방식 그대로).
///   이미 저장된 마감을 건드리지 않으면 그 값 그대로(예: 18:00) 보낸다. 손실이 없다
/// - "마감 정하지 않음"을 고르면 endDate는 null이다
/// - 시작 시각은 지금 방식(날짜와 시각, 정하지 않음 가능)이다. 다시 여는 모드에서는 시작을 보이지 않고 기존 값을 그대로 보낸다
/// - [edit]에서 현재 접수가 꺼져 있거나 끝난 상태면 "접수도 함께 켜기" 스위치가 있다 (기본 켜짐). [reopen]은 항상 접수를 켠다
/// - 기본 마감 제안은 서버 오늘(응답 머리글) 기준이다. 서버 오늘을 모르면 제안하지 않고 날짜를 고르게 한다 (앱은 자기 시계를 쓰지 않는다)
/// - 입력 중 나가기는 [SmashLeaveGuard]가 막고, 저장 성공 뒤에는 확인 없이 닫힌다. 저장 중에는 잠긴다
///
/// 저장이 성공해 [SaveOutcome.close]이면 true, 그 밖에는 false를 돌려준다
Future<bool> showFormPeriodSheet(
  BuildContext context, {
  required FormPeriodSheetMode mode,
  required FormAvailability availability,
  required DateTime? start,
  required DateTime? end,
  required DateTime? serverToday,
  required PeriodSaveRequest onSubmit,
  required bool initialAlsoOpen,
}) async {
  final reopen = mode == FormPeriodSheetMode.reopen;
  final result = await showSmashSheet<bool>(
    context: context,
    title: reopen ? '언제까지 더 받을까요?' : '접수 기간',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _FormPeriodSheet(
      mode: mode,
      availability: availability,
      start: start,
      end: end,
      serverToday: serverToday,
      onSubmit: onSubmit,
      initialAlsoOpen: initialAlsoOpen,
    ),
  );
  return result ?? false;
}

class _FormPeriodSheet extends StatefulWidget {
  const _FormPeriodSheet({
    required this.mode,
    required this.availability,
    required this.start,
    required this.end,
    required this.serverToday,
    required this.onSubmit,
    required this.initialAlsoOpen,
  });

  final bool initialAlsoOpen;
  final FormPeriodSheetMode mode;
  final FormAvailability availability;
  final DateTime? start;
  final DateTime? end;
  final DateTime? serverToday;
  final PeriodSaveRequest onSubmit;

  @override
  State<_FormPeriodSheet> createState() => _FormPeriodSheetState();
}

class _FormPeriodSheetState extends State<_FormPeriodSheet> {
  late DateTime? _start = widget.start;
  late DateTime? _end = _initialEnd();
  late bool _noDeadline = widget.mode == FormPeriodSheetMode.edit
      ? widget.end == null
      : false;
  late bool _exact = _initialExact();
  late bool _alsoOpen = widget.initialAlsoOpen;
  bool _submitting = false;
  String? _error;
  String? _saveError;

  bool get _reopen => widget.mode == FormPeriodSheetMode.reopen;

  /// 시작할 때의 마감. 바꾸기는 저장된 값 그대로, 다시 열기는 서버 오늘 기준 제안(오늘을 모르면 없음)
  DateTime? _initialEnd() {
    if (widget.mode == FormPeriodSheetMode.edit) return widget.end;
    final today = widget.serverToday;
    if (today == null) return null;
    return deadlineFromDay(
      DateTime(today.year, today.month, today.day + defaultExtendDays),
    );
  }

  /// 저장된 마감이 00:00이 아니면(예: 17:00) "시각 직접 정하기"가 켜진 채로 열린다. 다시 열기는 항상 끝까지로 시작한다
  bool _initialExact() =>
      widget.mode == FormPeriodSheetMode.edit &&
      widget.end != null &&
      !isDayEndDeadline(widget.end!);

  bool get _showAlsoOpen =>
      !_reopen &&
      (widget.availability == FormAvailability.inactive ||
          widget.availability == FormAvailability.ended);

  bool get _dirty =>
      _start != widget.start ||
      _end != _initialEnd() ||
      _exact != _initialExact() ||
      _noDeadline !=
          (widget.mode == FormPeriodSheetMode.edit
              ? widget.end == null
              : false) ||
      (_showAlsoOpen && _alsoOpen != widget.initialAlsoOpen);

  static SmashDateTimeConstraints _startConstraints(DateTime? current) =>
      SmashDateTimeConstraints(
        firstDate: DateTime(2020),
        lastDate: DateTime(2035, 12, 31),
        isSelectable: (_) => true,
        initialValue: current,
      );

  DateTime get _firstDay {
    final today = widget.serverToday;
    final base = today ?? DateTime(2020);
    final current = _end == null ? null : deadlineDay(_end!);
    if (current != null && current.isBefore(base)) return current;
    return DateTime(base.year, base.month, base.day);
  }

  Future<void> _save() async {
    if (_submitting) return;
    final s = _start;
    final e = _noDeadline ? null : _end;
    if (!_noDeadline && e == null) {
      setState(() => _error = _exact ? '마감 시각을 골라 주세요.' : '마감 날짜를 골라 주세요.');
      return;
    }
    if (s != null && e != null && !e.isAfter(s)) {
      setState(() => _error = '마감은 시작보다 뒤여야 해요.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _saveError = null;
    });
    final outcome = await widget.onSubmit(
      s,
      e,
      _reopen ? true : (_showAlsoOpen && _alsoOpen),
    );
    if (!mounted) return;
    if (outcome.close) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _saveError = outcome.error;
      });
    }
  }

  DateTime _defaultEnd() {
    final today = widget.serverToday!;
    return deadlineFromDay(
      DateTime(today.year, today.month, today.day + defaultExtendDays),
    );
  }

  /// "시각 직접 정하기"를 켜고 끈다. 켜면 같은 날 18시로 채우고, 끄면 그 날짜의 "끝까지"(다음 날 00:00)로 돌아간다
  void _setExact(bool on) {
    setState(() {
      _exact = on;
      _error = null;
      final e = _end;
      if (e == null) return;
      final day = on ? deadlineDay(e) : DateTime(e.year, e.month, e.day);
      _end = on
          ? DateTime(day.year, day.month, day.day, defaultExactHour)
          : deadlineFromDay(day);
    });
  }

  Widget _deadlineBlock() {
    final end = _end;
    final locked = _submitting || _noDeadline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_exact)
          SmashDateTimeField(
            label: '마감 시각',
            value: _noDeadline ? null : end,
            hint: _noDeadline ? '마감을 정하지 않아요' : '날짜와 시각을 선택해 주세요',
            helper: _noDeadline || end == null ? null : deadlineLabel(end),
            errorText: _error,
            enabled: !locked,
            pickerTitle: '마감 시각',
            today: widget.serverToday,
            constraints: () =>
                formEndConstraints(firstDay: _firstDay, current: _end),
            onChanged: (c) => setState(() {
              _end = c.value;
              _error = null;
            }),
          )
        else
          SmashDateField(
            label: '마감 날짜',
            value: _noDeadline || end == null ? null : deadlineDay(end),
            hint: _noDeadline ? '마감을 정하지 않아요' : '날짜를 선택해 주세요',
            helper: _noDeadline || end == null ? null : deadlineLabel(end),
            errorText: _error,
            enabled: !locked,
            firstDate: _firstDay,
            lastDate: DateTime(2035, 12, 31),
            initialDate: end == null ? null : deadlineDay(end),
            pickerTitle: '마감 날짜',
            today: widget.serverToday,
            onChanged: (day) => setState(() {
              _end = deadlineFromDay(day);
              _error = null;
            }),
          ),
        const SizedBox(height: SmashSpacing.xs),
        SmashPanel(
          padding: EdgeInsets.zero,
          child: SmashSwitchRow(
            label: '시각 직접 정하기',
            description: _exact
                ? '고른 시각까지 받아요. 끄면 그날 끝까지 받아요. (00:00은 고를 수 없어요)'
                : '켜면 마감 시각을 직접 골라요. 끄면 고른 날 끝까지 받아요.',
            value: _exact,
            onChanged: locked ? null : _setExact,
          ),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashPanel(
          padding: EdgeInsets.zero,
          child: SmashSwitchRow(
            label: '마감 정하지 않음',
            description: _noDeadline ? '접수 스위치로만 닫아요.' : '마감을 정하면 그때 자동으로 닫혀요.',
            value: _noDeadline,
            onChanged: _submitting
                ? null
                : (v) => setState(() {
                    _noDeadline = v;
                    _error = null;
                    if (!v && _end == null && widget.serverToday != null) {
                      _end = _defaultEnd();
                      if (_exact) {
                        final d = deadlineDay(_end!);
                        _end = DateTime(
                          d.year,
                          d.month,
                          d.day,
                          defaultExactHour,
                        );
                      }
                    }
                  }),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      busy: _submitting,
      busyMessage: '저장하는 중이에요. 잠시만 기다려 주세요.',
      message: '바꾼 기간이 사라져요.',
      stayLabel: '계속 바꾸기',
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
            SmashLabel(
              _reopen ? '접수 기간이 이미 지났어요. 언제까지 더 받을까요?' : periodHelp,
              style: _reopen
                  ? SmashText.body
                  : SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
            ),
            const SizedBox(height: SmashSpacing.md),
            if (!_reopen) ...[
              SmashDateTimeField(
                label: '시작 시각',
                value: _start,
                isManual: _start == null,
                allowManualClose: true,
                manualText: '정하지 않음',
                manualCloseLabel: '정하지 않을래요',
                enabled: !_submitting,
                pickerTitle: '시작 시각',
                constraints: () => _startConstraints(_start),
                onChanged: (c) => setState(() {
                  _start = c.value;
                  _error = null;
                }),
              ),
              const SizedBox(height: SmashSpacing.md),
            ],
            _deadlineBlock(),
            if (_showAlsoOpen) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashPanel(
                padding: EdgeInsets.zero,
                child: SmashSwitchRow(
                  label: '접수도 함께 켜기',
                  description: _alsoOpen
                      ? '저장하면 접수가 켜져요.'
                      : '기간만 저장하고 접수는 꺼 둬요.',
                  value: _alsoOpen,
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() => _alsoOpen = v),
                ),
              ),
            ],
            if (_saveError != null) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashInlineNotice(
                message: _saveError!,
                tone: SmashNoticeTone.danger,
              ),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: _reopen ? '접수 켜기' : '저장',
              isLoading: _submitting,
              onPressed: _submitting ? null : _save,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '취소',
              variant: SmashButtonVariant.secondary,
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }
}
