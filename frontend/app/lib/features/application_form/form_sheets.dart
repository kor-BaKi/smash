import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'form_models.dart';

// ---------------------------------------------------------------- 확인 시트 (서버 코드로 확인한 영향)

/// 질문 삭제. 서버(`ApplicationService.deleteQuestion`): 질문 행을 지우고 남은 질문의 순서를 다시 매긴다. 답변은 질문 id로 연결돼 있고
/// (`ApplicationAnswer.question`, 필수) 삭제 전에 답변을 지우지 않아서, 이 질문에 답한 지원서가 있으면 서버가 오류로 거절할 수 있다.
/// 지원자가 이미 열어 둔 지원 화면에서 이 질문을 두고 제출하면 서버가 "존재하지 않는 질문"으로 거절한다 (`submit`)
/// 접수 중일 때만 질문을 바꾸는 동작(추가, 지우기)에 붙이는 안내. 서버는 질문을 바로 바꾸고, 이미 열려 있는 지원 화면은 그 전의 질문 목록을 들고 있다
/// (`apply.html`은 열 때 한 번 받는다. 지운 질문의 id로 제출하면 `RESOURCE_NOT_FOUND`로 거절된다)
const openFormWarning = '접수 중이라 이미 열려 있는 지원 화면에서는 제출이 실패할 수 있어요.';

ActivityConfirmData deleteQuestionConfirm({
  bool formOpen = false,
}) => ActivityConfirmData(
  title: '이 질문을 지울까요?',
  effects: [
    (Icons.delete_outline, '지원 화면에서 이 질문이 사라져요. 지운 질문은 되돌릴 수 없어요.'),
    (
      Icons.description_outlined,
      '이 질문에 이미 답한 지원서가 있으면 지워지지 않을 수 있어요. 받은 답변은 질문에 연결돼 있고 서버가 답변을 함께 지우지 않아요.',
    ),
    if (formOpen) (Icons.web_asset_outlined, openFormWarning),
    (Icons.format_list_numbered, '남은 질문의 순서는 다시 매겨져요.'),
  ],
  confirmLabel: '질문 지우기',
  destructive: true,
);

/// 새 양식 만들기에서 임원이 고르는 값
class NewFormChoice {
  const NewFormChoice({required this.copyQuestions});

  final bool copyQuestions;
}

/// 새 양식 만들기 시트. 서버(`ApplicationService.createForm`, `getLatestForm`, `getApplications`, `exportToExcel`):
/// 새 양식은 접수 중이 아닌 상태로 만들어지고, 이전 양식은 마감되며, 지원서 목록과 접수와 엑셀 내보내기는 항상 가장 최근 양식만 본다.
/// 그래서 지금 양식으로 받은 지원서는 지워지지 않지만 앱에서 볼 수 없게 되고 처리할 수도 없다. 이전 양식으로 되돌리는 기능은 없다.
/// 확인하면 [NewFormChoice]를, 돌아가기와 닫기는 null을 돌려준다.
///
/// [applications]는 지금 양식으로 받은 지원서 수와 처리 대기 수이다 (모르면 null)
Future<NewFormChoice?> showNewFormSheet(
  BuildContext context, {
  required int questionCount,
  bool isFirst = false,
  ApplicationCounts? applications,
}) {
  return showSmashSheet<NewFormChoice>(
    context: context,
    title: isFirst ? '첫 양식을 만들까요?' : '새 양식을 만들까요?',
    builder: (sheetContext) => _NewFormBody(
      isFirst: isFirst,
      questionCount: questionCount,
      applications: applications,
    ),
  );
}

class _NewFormBody extends StatefulWidget {
  const _NewFormBody({
    required this.isFirst,
    required this.questionCount,
    this.applications,
  });

  final bool isFirst;
  final int questionCount;
  final ApplicationCounts? applications;

  @override
  State<_NewFormBody> createState() => _NewFormBodyState();
}

class _NewFormBodyState extends State<_NewFormBody> {
  bool _copy = true;
  bool _ack = false;

  /// 처리 대기 지원서가 있거나 건수를 모르면 알고 있다는 체크를 해야 만들 수 있다 (확인 못 한 채 지나가지 않게)
  bool get _needsAck {
    final apps = widget.applications;
    return apps == null || apps.pending > 0;
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: SmashColors.textSecondary),
        ),
        const SizedBox(width: SmashSpacing.sm),
        Expanded(child: SmashLabel(text, style: SmashText.body)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final apps = widget.applications;
    if (widget.isFirst) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _line(
            Icons.lock_open_outlined,
            '첫 양식은 접수 중이 아닌 상태로 만들어져요. 질문을 더한 뒤 이 화면에서 접수를 열어 주세요.',
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: '첫 양식 만들기',
            onPressed: () => Navigator.of(
              context,
            ).pop(const NewFormChoice(copyQuestions: false)),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '돌아가기',
            variant: SmashButtonVariant.secondary,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (apps != null && apps.total > 0)
          _line(
            Icons.visibility_off_outlined,
            '지금 양식으로 받은 지원서 ${apps.total}건이 지원서 관리 목록과 엑셀 내보내기에서 보이지 않게 돼요. 지워지지는 않아요.',
          ),
        if (apps == null)
          _line(
            Icons.help_outline,
            '지원서 수를 확인하지 못했어요. 처리 대기 지원서가 있어도 새 양식을 만들면 앱에서 처리할 수 없게 돼요.',
          ),
        if (apps != null && apps.pending > 0)
          _line(
            Icons.hourglass_empty,
            '처리 대기인 지원서가 ${apps.pending}건 있어요. 새 양식을 만들면 앱에서 처리할 수 없게 되니, 먼저 합격이나 불합격으로 처리해 두세요.',
          ),
        _line(Icons.lock_outline, '지금 양식은 마감돼요.'),
        _line(
          Icons.lock_open_outlined,
          '새 양식은 접수 중이 아닌 상태로 만들어져요. 질문을 확인한 뒤 이 화면의 지원 접수 스위치로 열어 주세요.',
        ),
        _line(Icons.block, '이전 양식으로 되돌리는 기능은 없어요.'),
        const SizedBox(height: SmashSpacing.xs),
        SmashPanel(
          padding: EdgeInsets.zero,
          child: SmashSwitchRow(
            label: '지금 질문 ${widget.questionCount}개 복사하기',
            description: _copy ? '새 양식에 같은 질문이 들어가요.' : '질문 없이 빈 양식으로 시작해요.',
            value: _copy,
            onChanged: (v) => setState(() => _copy = v),
          ),
        ),
        if (_needsAck) ...[
          const SizedBox(height: SmashSpacing.sm),
          SmashPanel(
            padding: EdgeInsets.zero,
            child: SmashCheckboxRow(
              label: apps == null
                  ? '처리 대기 지원서가 목록에서 보이지 않게 될 수 있는 것을 알아요'
                  : '처리 대기 ${apps.pending}건이 목록에서 보이지 않게 되는 것을 알아요',
              value: _ack,
              onChanged: (v) => setState(() => _ack = v),
            ),
          ),
        ],
        const SizedBox(height: SmashSpacing.md),
        SmashButton(
          label: '새 양식 만들기',
          variant: SmashButtonVariant.danger,
          onPressed: _needsAck && !_ack
              ? null
              : () => Navigator.of(
                  context,
                ).pop(NewFormChoice(copyQuestions: _copy)),
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '돌아가기',
          variant: SmashButtonVariant.secondary,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 질문 추가 시트

/// 저장을 시도한 결과: [close]가 true이면 시트를 닫고, 아니면 시트가 남고 [error]를 시트 안에 보인다 (입력은 그대로)
typedef SaveOutcome = ({bool close, String? error});

typedef QuestionSubmit = Future<SaveOutcome> Function(NewQuestionInput input);

/// 질문 추가 시트. 입력이 있는 화면이라 시트이고, 바깥을 누르거나 끌어서는 닫히지 않고 "취소"와 뒤로 가기로만 닫는다.
/// **한 글자라도 썼으면 닫기 전에 "나갈까요?" 확인이 뜬다** ([SmashLeaveGuard]). 저장에 성공하면 확인 없이 닫히고, 저장하는 중에는 닫을 수 없다.
/// [onSubmit]이 true를 돌려주면 닫고(성공), false이면 시트가 남고 입력은 그대로이다 (실패 안내는 부르는 쪽이 스낵바로 한다).
///
/// 서버에 질문을 고치는 기능이 없어서 추가한 질문의 글자와 종류는 나중에 바꿀 수 없다 (지우고 다시 만들어야 한다).
/// [prefill]과 [submitOnOpen]은 갤러리와 테스트가 입력된 모습과 검증 오류를 서버 없이 보려는 것이다
Future<bool> showAddQuestionSheet(
  BuildContext context, {
  required QuestionSubmit onSubmit,
  NewQuestionInput? prefill,
  bool submitOnOpen = false,
  bool formOpen = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '질문 추가',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _AddQuestionSheet(
      onSubmit: onSubmit,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
      formOpen: formOpen,
    ),
  );
  return result ?? false;
}

class _AddQuestionSheet extends StatefulWidget {
  const _AddQuestionSheet({
    required this.onSubmit,
    this.prefill,
    this.submitOnOpen = false,
    this.formOpen = false,
  });

  final QuestionSubmit onSubmit;
  final NewQuestionInput? prefill;
  final bool submitOnOpen;

  /// 접수 중이면 이미 열려 있는 지원 화면에서 제출이 실패할 수 있다고 알린다
  final bool formOpen;

  @override
  State<_AddQuestionSheet> createState() => _AddQuestionSheetState();
}

class _AddQuestionSheetState extends State<_AddQuestionSheet> {
  late final _content = TextEditingController(text: widget.prefill?.content);
  late final _options = TextEditingController(text: widget.prefill?.options);
  late QuestionKind _kind = widget.prefill?.kind ?? QuestionKind.text;
  late bool _required = widget.prefill?.isRequired ?? true;
  bool _submitting = false;
  String? _contentError;
  String? _optionsError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    if (widget.submitOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  @override
  void dispose() {
    _content.dispose();
    _options.dispose();
    super.dispose();
  }

  bool get _dirty => _content.text.isNotEmpty || _options.text.isNotEmpty;

  Future<void> _submit() async {
    if (_submitting) return;
    final contentError = QuestionRules.contentError(_content.text);
    final optionsError = QuestionRules.optionsError(_kind, _options.text);
    if (contentError != null || optionsError != null) {
      setState(() {
        _contentError = contentError;
        _optionsError = optionsError;
      });
      return;
    }
    setState(() {
      _submitting = true;
      _contentError = null;
      _optionsError = null;
      _saveError = null;
    });
    final outcome = await widget.onSubmit(
      NewQuestionInput(
        content: _content.text,
        kind: _kind,
        isRequired: _required,
        options: _options.text,
      ),
    );
    if (!mounted) return;
    if (outcome.close) {
      Navigator.of(context).pop(true); // 확인 없이 닫는다
    } else {
      setState(() {
        _submitting = false;
        _saveError = outcome.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      changes: Listenable.merge([_content, _options]),
      busy: _submitting,
      busyMessage: '질문을 저장하는 중이에요. 잠시만 기다려 주세요.',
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
              '질문은 맨 아래에 들어가요. 저장한 질문의 글자와 종류는 나중에 바꿀 수 없어서, 바꾸려면 지우고 다시 만들어야 해요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            if (widget.formOpen) ...[
              const SizedBox(height: SmashSpacing.sm),
              const SmashInlineNotice(
                message: openFormWarning,
                tone: SmashNoticeTone.warning,
              ),
            ],
            const SizedBox(height: SmashSpacing.md),
            SmashTextField(
              label: '질문',
              hint: '지원 동기를 알려 주세요',
              controller: _content,
              errorText: _contentError,
              enabled: !_submitting,
              maxLines: 3,
              minLines: 1,
              onChanged: (_) {
                if (_contentError != null) setState(() => _contentError = null);
              },
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashLabel('종류', style: SmashText.bodyStrong),
            const SizedBox(height: SmashSpacing.xs),
            SmashSegmentedControl<QuestionKind>(
              semanticLabel: '질문 종류',
              selected: _kind,
              onChanged: _submitting
                  ? null
                  : (k) => setState(() {
                      _kind = k;
                      _optionsError = null;
                    }),
              segments: [
                for (final k in QuestionKind.values)
                  SmashSegment(value: k, label: k.label),
              ],
            ),
            if (_kind == QuestionKind.select) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashTextField(
                label: '선택지 (쉼표로 나눠 써요)',
                hint: '있음, 없음, 모름',
                controller: _options,
                errorText: _optionsError,
                enabled: !_submitting,
                onChanged: (_) {
                  if (_optionsError != null) {
                    setState(() => _optionsError = null);
                  }
                },
              ),
            ],
            const SizedBox(height: SmashSpacing.sm),
            SmashPanel(
              padding: EdgeInsets.zero,
              child: SmashSwitchRow(
                label: '꼭 답해야 해요',
                description: _required
                    ? '지원 화면에서 비워 두면 제출할 수 없어요.'
                    : '비워 두어도 제출할 수 있어요.',
                value: _required,
                onChanged: _submitting
                    ? null
                    : (v) => setState(() => _required = v),
              ),
            ),
            if (_saveError != null) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashInlineNotice(
                message: _saveError!,
                tone: SmashNoticeTone.danger,
              ),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '추가',
              isLoading: _submitting,
              onPressed: _submitting ? null : _submit,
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

// ---------------------------------------------------------------- 지원 기간 안내 시트

typedef PeriodSubmit =
    Future<SaveOutcome> Function(DateTime? start, DateTime? end);

/// 지원 기간 안내 시트. 서버는 이 시각으로 접수를 자동으로 열거나 닫지 않고 지원 화면에 마감 시각으로 보여 주기만 한다.
/// 바꾼 것이 있으면 닫기 전에 확인이 뜨고([SmashLeaveGuard]), 저장에 성공하면 확인 없이 닫힌다
Future<bool> showPeriodSheet(
  BuildContext context, {
  required DateTime? start,
  required DateTime? end,
  required PeriodSubmit onSubmit,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '지원 기간 안내',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _PeriodSheet(start: start, end: end, onSubmit: onSubmit),
  );
  return result ?? false;
}

class _PeriodSheet extends StatefulWidget {
  const _PeriodSheet({
    required this.start,
    required this.end,
    required this.onSubmit,
  });

  final DateTime? start;
  final DateTime? end;
  final PeriodSubmit onSubmit;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late DateTime? _start = widget.start;
  late DateTime? _end = widget.end;
  bool _submitting = false;
  String? _error;
  String? _saveError;

  static SmashDateTimeConstraints _constraints(DateTime? current) =>
      SmashDateTimeConstraints(
        firstDate: DateTime(2020),
        lastDate: DateTime(2035, 12, 31),
        isSelectable: (_) => true,
        initialValue: current,
      );

  bool get _dirty => _start != widget.start || _end != widget.end;

  Future<void> _save() async {
    if (_submitting) return;
    final s = _start, e = _end;
    if (s != null && e != null && !e.isAfter(s)) {
      setState(() => _error = '마감 시각은 시작 시각보다 뒤여야 해요.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _saveError = null;
    });
    final outcome = await widget.onSubmit(s, e);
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
              '지원 화면에 마감 시각으로 보여 주기만 해요. 접수는 이 시각에 자동으로 열리거나 닫히지 않으니, 열기와 마감은 지원 접수 스위치로 직접 해 주세요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashDateTimeField(
              label: '시작 시각',
              value: _start,
              isManual: _start == null,
              allowManualClose: true,
              manualText: '정하지 않음',
              manualCloseLabel: '정하지 않을래요',
              enabled: !_submitting,
              pickerTitle: '시작 시각',
              constraints: () => _constraints(_start),
              onChanged: (c) => setState(() {
                _start = c.value;
                _error = null;
              }),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashDateTimeField(
              label: '마감 시각',
              value: _end,
              isManual: _end == null,
              allowManualClose: true,
              manualText: '정하지 않음',
              manualCloseLabel: '정하지 않을래요',
              enabled: !_submitting,
              pickerTitle: '마감 시각',
              errorText: _error,
              constraints: () => _constraints(_end),
              onChanged: (c) => setState(() {
                _end = c.value;
                _error = null;
              }),
            ),
            if (_saveError != null) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashInlineNotice(
                message: _saveError!,
                tone: SmashNoticeTone.danger,
              ),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '저장',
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
