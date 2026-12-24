import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../free_period_admin/free_period_models.dart';
import '../free_period_admin/free_period_page.dart';
import '../semester_admin/semester_admin_models.dart';
import '../semester_admin/semester_admin_page.dart';
import '../semester_admin/semester_admin_remote.dart';
import '../settlement/settlement_math.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_remote.dart';
import 'dues_admin_widgets.dart';
import 'dues_round_form.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class DuesFormPreset {
  const DuesFormPreset({
    this.step = 0,
    this.start,
    this.end,
    this.due,
    this.payStart,
    this.overrides = const {},
    this.cleared = false,
    this.showErrors = false,
    this.openConfirm = false,
    this.confirmError,
    this.openAmount,
    this.expand = false,
  });

  final int step;
  final DateTime? start;
  final DateTime? end;
  final DateTime? due;
  final DateTime? payStart;
  final Map<DuesDay, int> overrides;
  final bool cleared;
  final bool showErrors;
  final bool openConfirm;
  final DuesErrorKind? confirmError;
  final DuesDay? openAmount;
  final bool expand;
}

/// 회차 만들기와 수정.
///
/// - 만들기와 시작 전 회차의 수정은 3단계다: 기간 → 자유활동 확인 → 금액
/// - 시작한 회차([DuesRoundForm.locked])는 한 화면에서 이름, 납부 기간, 요일별 금액만 고친다
/// - 저장은 항상 확인 시트를 거친다. **부원에게 알림이 언제 가는지**([DuesRoundForm.push]) 시트에 적는다
class DuesRoundFormPage extends ConsumerStatefulWidget {
  const DuesRoundFormPage({
    super.key,
    required this.today,
    this.original,
    this.preset,
  });

  /// 서버의 오늘
  final DateTime today;

  /// 고치는 회차 (없으면 만들기)
  final DuesRound? original;
  final DuesFormPreset? preset;

  @override
  ConsumerState<DuesRoundFormPage> createState() => _DuesRoundFormPageState();
}

class _DuesRoundFormPageState extends ConsumerState<DuesRoundFormPage> {
  late final DuesRoundForm _form = DuesRoundForm(
    remote: ref.read(duesAdminRemoteProvider),
    today: widget.today,
    original: widget.original,
  );
  late int _step = widget.preset?.step ?? 0;
  final Set<DuesDay> _open = {};
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final p = widget.preset;
    if (p != null) {
      if (p.start != null) _form.setStart(p.start!);
      if (p.end != null) _form.setEnd(p.end!);
      if (p.due != null) _form.setDue(p.due!);
      if (p.payStart != null) _form.setPayStart(p.payStart!);
      if (p.showErrors) _form.revealErrors();
    }
    if (!_form.locked) {
      unawaited(_loadSemesters());
      await _form.recount();
    }
    if (p == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    p.overrides.forEach(_form.setOverride);
    setState(() {
      _form.cleared = p.cleared;
      if (p.expand) _open.addAll(DuesDay.values);
    });
    final day = _form.preview?.days
        .where((d) => d.day == p.openAmount)
        .firstOrNull;
    if (day != null) unawaited(_editAmount(day));
    if (p.openConfirm) unawaited(_confirm());
  }

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  /// 학기는 이유를 미리 알려 주려고 받는다. 받지 못하면 서버의 판정에 맡긴다
  Future<void> _loadSemesters() async {
    List<AdminSemester>? list;
    try {
      list = (await ref.read(semesterAdminRemoteProvider).fetch()).semesters;
    } catch (_) {
      list = null;
    }
    if (mounted) _form.setSemesters(list);
  }

  Future<void> _visit(Widget page) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    unawaited(_loadSemesters());
    await _form.recount();
  }

  void _next() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_step == 0 && !_form.fieldsOk) {
      _form.revealErrors();
      return;
    }
    if (_form.blocked || _form.counting || _form.previewFailed) return;
    setState(() => _step++);
  }

  void _save() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_form.fieldsOk) {
      _form.revealErrors();
      return;
    }
    _confirm();
  }

  Future<void> _confirm() async {
    if (_confirming || !_form.readyToSave) return;
    _confirming = true;
    final original = widget.original;
    final draft = _form.draft();
    final notifier = ref.read(duesAdminProvider.notifier);
    final op = original == null ? DuesOp.create : DuesOp.update;
    final result = await showDuesConfirmSheet(
      context,
      title: original == null
          ? DuesAdminMessages.confirmCreateTitle
          : DuesAdminMessages.confirmEditTitle,
      confirmLabel: original == null
          ? DuesAdminMessages.createSubmit
          : DuesAdminMessages.saveLabel,
      cancelLabel: DuesAdminMessages.keepEditing,
      busyMessage: DuesAdminMessages.saving,
      closeOn: const {
        DuesErrorKind.started,
        DuesErrorKind.payStarted,
        DuesErrorKind.notFound,
      },
      errorText: (k) => DuesAdminMessages.forError(k, op),
      initialError: widget.preset?.confirmError,
      onConfirm: () async {
        final result = original == null
            ? await notifier.create(draft)
            : await notifier.update(original.id, draft);
        // 그 사이 다른 회차나 학기가 바뀐 것이다: 시트를 닫으면 이유가 보이도록 다시 받는다
        if (mounted &&
            (result.error == DuesErrorKind.overlap ||
                result.error == DuesErrorKind.invalid)) {
          unawaited(_loadSemesters());
          unawaited(_form.recount());
        }
        return result;
      },
      children: [
        DuesRoundFacts(
          name: draft.name,
          start: draft.start,
          end: draft.end,
          payStart: draft.payStart,
          due: draft.due,
          today: widget.today,
        ),
        for (final d in _form.preview!.days)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: DuesAmountLine(
              day: d.day,
              count: d.sessionCount,
              amount: _form.amountOf(d.day),
              custom: _form.overrides.containsKey(d.day),
            ),
          ),
        const SizedBox(height: SmashSpacing.sm),
        switch (_form.push) {
          DuesPush.now => SmashInlineNotice(
            message: original == null
                ? DuesAdminMessages.createPush
                : DuesAdminMessages.savePush,
            tone: SmashNoticeTone.warning,
          ),
          DuesPush.later => SmashInlineNotice(
            message: DuesAdminMessages.laterPush(draft.payStart!, widget.today),
          ),
          DuesPush.none => const SmashInlineNotice(
            message: DuesAdminMessages.saveNoPush,
          ),
        },
        if (!_form.locked && _form.startsNow) ...[
          const SizedBox(height: SmashSpacing.sm),
          const SmashInlineNotice(
            message: DuesAdminMessages.startsNow,
            tone: SmashNoticeTone.warning,
          ),
        ],
      ],
    );
    _confirming = false;
    if (!mounted || result == null) return;
    showSmashSnackBar(
      context,
      result.ok
          ? (original == null
                ? DuesAdminMessages.created
                : DuesAdminMessages.saved)
          : DuesAdminMessages.forError(result.error!, op),
      tone: result.ok ? SmashSnackTone.success : SmashSnackTone.error,
    );
    // 저장했거나 회차의 상태가 달라졌으면 아래 화면이 최신 내용을 다시 보인다
    Navigator.of(context).pop();
  }

  Future<void> _editAmount(DuesPreviewDay day) async {
    final amount = await showSmashSheet<int>(
      context: context,
      title: DuesAdminMessages.amountSheetTitle(day.day),
      builder: (_) => _AmountSheet(initial: _form.amountOf(day.day)),
    );
    if (amount != null && mounted) _form.setOverride(day.day, amount);
  }

  // ------------------------------------------------------------ 알림

  /// 날짜를 바꿔야 하는 이유와 알아 둘 것 (모든 단계의 위에 보인다)
  List<Widget> _notices() {
    if (_form.locked) return const [];
    final overlap = _form.overlapping;
    final gaps = _form.gapDays;
    final today = widget.today;
    const shown = 6;
    return [
      if (overlap.isNotEmpty)
        SmashInlineNotice(
          tone: SmashNoticeTone.danger,
          title: DuesAdminMessages.overlapTitle,
          message: [
            for (final r in overlap)
              '${r.name} (${periodDateText(r.start, today)} ~ ${periodDateText(r.end, today)})',
            DuesAdminMessages.overlapMessage,
          ].join('\n'),
        ),
      if (_form.semesterFit == DuesSemesterFit.outside)
        SmashInlineNotice(
          tone: SmashNoticeTone.danger,
          title: DuesAdminMessages.outsideTitle,
          message: DuesAdminMessages.outsideMessage,
          actionLabel: DuesAdminMessages.openSemesters,
          onAction: () => _visit(const SemesterAdminPage()),
        ),
      if (_step == 0 && _form.semesterFit == DuesSemesterFit.noSemester)
        SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          title: DuesAdminMessages.noSemesterTitle,
          message: DuesAdminMessages.noSemesterMessage,
          actionLabel: DuesAdminMessages.openSemesters,
          onAction: () => _visit(const SemesterAdminPage()),
        ),
      if (_form.noActivityDays)
        const SmashInlineNotice(
          tone: SmashNoticeTone.danger,
          title: DuesAdminMessages.noDaysTitle,
          message: DuesAdminMessages.noDaysMessage,
        ),
      if (_step == 0 && gaps.isNotEmpty)
        SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          title: DuesAdminMessages.gapTitle,
          message: [
            [
              for (final d in gaps.take(shown)) periodDateText(d, today),
              if (gaps.length > shown)
                DuesAdminMessages.moreDays(gaps.length - shown),
            ].join(', '),
            DuesAdminMessages.gapMessage,
          ].join('\n'),
        ),
      if (_form.previewFailed)
        SmashInlineNotice(
          tone: SmashNoticeTone.danger,
          title: DuesAdminMessages.previewFailedTitle,
          message: DuesAdminMessages.previewFailedMessage,
          actionLabel: DuesAdminMessages.retry,
          onAction: _form.recount,
        ),
      if (_form.cleared)
        const SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          message: DuesAdminMessages.overridesCleared,
        ),
    ];
  }

  // ------------------------------------------------------------ 입력칸

  Widget _nameField() => SmashTextField(
    label: DuesAdminMessages.nameLabel,
    controller: _form.name,
    helper: DuesAdminMessages.nameHelper,
    maxLength: DuesRules.maxNameLength,
    textInputAction: TextInputAction.done,
    errorText: _form.showErrors ? _form.nameError : null,
  );

  /// 납부 기간: 시작일 ~ 기한. 납부가 시작된 회차는 시작일을 잠그고 이유를 보인다
  List<Widget> _payFields() => [
    const SmashSectionHeader(
      title: DuesAdminMessages.payPeriodLabel,
      padding: EdgeInsets.zero,
    ),
    if (_form.payStart != null)
      SmashDateField(
        label: DuesAdminMessages.payStartLabel,
        value: _form.payStart,
        onChanged: _form.setPayStart,
        firstDate: _form.payStartLocked ? _form.payStart! : widget.today,
        lastDate: _form.payStartLocked
            ? _form.payStart!
            : DateTime(widget.today.year + 2, 12, 31),
        helper: _form.payStartLocked
            ? DuesAdminMessages.payStartLocked
            : DuesAdminMessages.payStartHelper,
        errorText: _form.payStartError,
        enabled: !_form.payStartLocked,
        today: widget.today,
      ),
    _dueField(),
  ];

  Widget _dueField() => SmashDateField(
    label: DuesAdminMessages.dueLabel,
    value: _form.due,
    onChanged: _form.setDue,
    firstDate: widget.today,
    lastDate: DateTime(widget.today.year + 2, 12, 31),
    initialDate: _form.start,
    helper: DuesAdminMessages.dueHelper,
    errorText: _form.showErrors ? _form.dueError : null,
    today: widget.today,
  );

  List<Widget> _periodStep() => [
    const SmashSectionHeader(
      title: DuesAdminMessages.periodLabel,
      padding: EdgeInsets.zero,
    ),
    SmashDateField(
      label: DuesAdminMessages.startLabel,
      value: _form.start,
      onChanged: _form.setStart,
      firstDate: DateTime(widget.today.year - 1),
      lastDate: DateTime(widget.today.year + 1, 12, 31),
      initialDate: widget.today,
      errorText: _form.showErrors ? _form.startError : null,
      today: widget.today,
    ),
    SmashDateField(
      label: DuesAdminMessages.endLabel,
      value: _form.end,
      onChanged: _form.setEnd,
      firstDate: widget.today,
      lastDate: DateTime(widget.today.year + 2, 12, 31),
      initialDate: _form.start,
      helper: DuesAdminMessages.periodMeaning,
      // 고른 날짜가 규칙에 맞지 않으면 바로 알린다. 빈 칸은 다음을 누른 뒤에 알린다
      errorText: _form.showErrors || _form.end != null ? _form.endError : null,
      today: widget.today,
    ),
    ..._payFields(),
    _nameField(),
  ];

  List<Widget> _freeStep() {
    final preview = _form.preview;
    return [
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashLabel(
              DuesAdminMessages.freeQuestion,
              style: SmashText.heading,
            ),
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(DuesAdminMessages.freeReason, style: SmashText.body),
          ],
        ),
      ),
      if (preview == null)
        if (_form.previewFailed)
          const SizedBox.shrink()
        else
          const DuesSkeleton(label: DuesAdminMessages.previewLoading)
      else
        SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmashLabel(
                DuesAdminMessages.freeListTitle,
                style: SmashText.bodyStrong,
              ),
              const SizedBox(height: SmashSpacing.sm),
              if (preview.freePeriods.isEmpty)
                SmashLabel(DuesAdminMessages.freeEmpty, style: SmashText.body)
              else
                for (final p in preview.freePeriods)
                  Padding(
                    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                    child: DuesPeriodText(
                      start: p.start,
                      end: p.end,
                      today: widget.today,
                    ),
                  ),
            ],
          ),
        ),
      SmashButton(
        label: DuesAdminMessages.openFreePeriods,
        variant: SmashButtonVariant.secondary,
        onPressed: () => _visit(const FreePeriodAdminPage()),
      ),
      _prevButton(),
    ];
  }

  Widget _feeField(String label, TextEditingController c, int? value) =>
      SmashTextField(
        label: label,
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: const [ThousandsInputFormatter()],
        errorText: DuesRoundForm.feeError(value),
      );

  List<Widget> _amountStep() {
    final preview = _form.preview;
    return [
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _feeField(
              DuesAdminMessages.baseFeeLabel,
              _form.base,
              _form.baseFee,
            ),
            const SizedBox(height: SmashSpacing.md),
            _feeField(DuesAdminMessages.perFeeLabel, _form.per, _form.perFee),
          ],
        ),
      ),
      if (preview != null)
        _daysPanel(preview)
      else if (_form.counting)
        const DuesSkeleton(label: DuesAdminMessages.previewLoading),
      _prevButton(),
    ];
  }

  List<Widget> _lockedBody() => [
    const SmashInlineNotice(message: DuesAdminMessages.periodLocked),
    _nameField(),
    const SmashSectionHeader(
      title: DuesAdminMessages.periodLabel,
      padding: EdgeInsets.zero,
    ),
    SmashDateField(
      label: DuesAdminMessages.startLabel,
      value: _form.start,
      onChanged: (_) {},
      firstDate: _form.start!,
      lastDate: _form.start!,
      enabled: false,
      today: widget.today,
    ),
    SmashDateField(
      label: DuesAdminMessages.endLabel,
      value: _form.end,
      onChanged: (_) {},
      firstDate: _form.end!,
      lastDate: _form.end!,
      enabled: false,
      today: widget.today,
    ),
    ..._payFields(),
    _daysPanel(_form.preview!),
  ];

  Widget _prevButton() => SmashButton(
    label: DuesAdminMessages.prevLabel,
    variant: SmashButtonVariant.text,
    onPressed: () => setState(() => _step--),
  );

  // ------------------------------------------------------------ 요일별 금액

  Widget _daysPanel(DuesPreview preview) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashLabel(DuesAdminMessages.amountsTitle, style: SmashText.heading),
        SmashLabel(DuesAdminMessages.amountRule, style: SmashText.caption),
        for (final d in preview.days) ...[
          const Divider(height: SmashSpacing.lg, color: SmashColors.line),
          _dayBlock(d),
        ],
      ],
    ),
  );

  Widget _dayBlock(DuesPreviewDay d) {
    final custom = _form.overrides.containsKey(d.day);
    final open = _open.contains(d.day);
    final savedCount = _form.savedCountIfChanged(d);
    Widget action(String label, VoidCallback onPressed) => SmashButton(
      label: label,
      semanticLabel: '${d.day.label} $label',
      variant: SmashButtonVariant.text,
      size: SmashButtonSize.medium,
      expanded: false,
      horizontalPadding: SmashSpacing.sm,
      onPressed: onPressed,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DuesAmountLine(
          day: d.day,
          count: d.sessionCount,
          amount: _form.amountOf(d.day),
          custom: custom,
        ),
        if (custom && !_form.locked)
          SmashLabel(
            DuesAdminMessages.computed(d.amount),
            style: SmashText.caption,
          ),
        if (savedCount != null)
          SmashLabel(
            DuesAdminMessages.countChanged(savedCount, d.sessionCount),
            style: SmashText.caption,
          ),
        Wrap(
          children: [
            action(DuesAdminMessages.editAmount, () => _editAmount(d)),
            if (custom)
              action(
                _form.locked
                    ? DuesAdminMessages.revertSaved
                    : DuesAdminMessages.revertAmount,
                () => _form.revert(d.day),
              ),
            if (!_form.locked)
              action(
                open
                    ? DuesAdminMessages.hideDates
                    : DuesAdminMessages.showDates,
                () => setState(
                  () => open ? _open.remove(d.day) : _open.add(d.day),
                ),
              ),
          ],
        ),
        if (open) ...[
          if (d.dates.isEmpty)
            SmashLabel(DuesAdminMessages.noDates, style: SmashText.caption),
          _dates(DuesAdminMessages.datesLabel, d.dates),
          _dates(DuesAdminMessages.freeDatesLabel, d.freeDates),
          _dates(DuesAdminMessages.outDatesLabel, d.outOfSemesterDates),
        ],
      ],
    );
  }

  Widget _dates(String label, List<DateTime> dates) => dates.isEmpty
      ? const SizedBox.shrink()
      : DuesFact(
          label: label,
          child: Wrap(
            spacing: SmashSpacing.md,
            children: [
              for (final date in dates)
                SmashLabel(
                  periodDateText(date, widget.today),
                  style: SmashText.body,
                ),
            ],
          ),
        );

  // ------------------------------------------------------------ 화면

  Widget _bottom() {
    final last = _form.locked || _step == 2;
    if (last) {
      return SmashButton(
        label: _form.editing
            ? DuesAdminMessages.saveLabel
            : DuesAdminMessages.createLabel,
        isLoading: _form.counting,
        onPressed: _form.preview == null || _form.blocked ? null : _save,
      );
    }
    return SmashButton(
      label: _step == 1
          ? DuesAdminMessages.freeConfirm
          : DuesAdminMessages.nextLabel,
      isLoading: _form.counting,
      onPressed: _form.blocked || _form.previewFailed ? null : _next,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 저장한 결과가 목록에 남도록 목록의 상태를 붙잡아 둔다
    ref.listen(duesAdminProvider, (_, _) {});
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => _form.dirty,
        changes: _form,
        child: ListenableBuilder(
          listenable: _form,
          builder: (context, _) {
            final children = [
              ..._notices(),
              if (_form.locked)
                ..._lockedBody()
              else
                ...switch (_step) {
                  0 => _periodStep(),
                  1 => _freeStep(),
                  _ => _amountStep(),
                },
            ];
            return SmashScaffold(
              appBar: SmashAppBar(
                title: _form.editing
                    ? DuesAdminMessages.editTitle
                    : DuesAdminMessages.createTitle,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              bottom: SmashBottomBar(child: _bottom()),
              // 단계가 바뀌면 맨 위에서 시작한다
              body: SingleChildScrollView(
                key: ValueKey(_step),
                padding: const EdgeInsets.all(SmashSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_form.locked) ...[
                      SmashStepIndicator(
                        steps: DuesAdminMessages.steps,
                        current: _step,
                      ),
                      const SizedBox(height: SmashSpacing.lg),
                    ],
                    for (var i = 0; i < children.length; i++) ...[
                      if (i > 0) const SizedBox(height: SmashSpacing.md),
                      children[i],
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 요일 하나의 금액을 고치는 시트. "이 금액으로 하기"를 눌러야 바뀐다
class _AmountSheet extends StatefulWidget {
  const _AmountSheet({required this.initial});

  final int initial;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final _text = TextEditingController(
    text: SettlementMath.formatNumber(widget.initial),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply() {
    final amount = SettlementMath.parseAmount(_text.text);
    if (DuesRoundForm.feeError(amount) == null) {
      Navigator.of(context).pop(amount);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _text,
    builder: (context, _) {
      final error = DuesRoundForm.feeError(
        SettlementMath.parseAmount(_text.text),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SmashTextField(
            label: DuesAdminMessages.amountFieldLabel,
            controller: _text,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const [ThousandsInputFormatter()],
            helper: DuesAdminMessages.amountRule,
            errorText: error,
            onSubmitted: (_) => _apply(),
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: DuesAdminMessages.amountApply,
            onPressed: error == null ? _apply : null,
          ),
        ],
      );
    },
  );
}
