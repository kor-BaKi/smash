import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import '../applications/application_widgets.dart'
    show closeFormConfirm, openFormConfirm;
import '../applications/applications_provider.dart' show FormToggleResult;
import '../applications/form_accept_status.dart';
import 'form_availability_flow.dart';
import 'form_models.dart';
import 'form_provider.dart';
import 'form_sheets.dart';
import 'form_widgets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class ApplicationFormPreset {
  const ApplicationFormPreset({
    this.openAdd = false,
    this.addPrefill,
    this.addSubmitOnOpen = false,
    this.openConfirm,
    this.openMenuIndex,
    this.openLink = false,
    this.openPeriod = false,
    this.openReopen = false,
    this.periodAlsoOpen = true,
    this.snack,
  });

  final bool openAdd;
  final NewQuestionInput? addPrefill;
  final bool addSubmitOnOpen;

  /// 'delete' (첫 질문), 'create' (새 양식), 'close' (접수 끄기), 'open' (접수 켜기)
  final String? openConfirm;

  /// 열자마자 n번째 질문의 메뉴를 연다
  final int? openMenuIndex;
  final bool openLink;
  final bool openPeriod;

  /// 열자마자 "언제까지 더 받을까요?" 시트를 연다
  final bool openReopen;

  /// 기간 시트의 "접수도 함께 켜기" 처음 값
  final bool periodAlsoOpen;
  final String? snack;
}

/// 운영 탭 "지원서 양식 관리": 지원자가 쓰는 지원서의 질문과 기간을 정하고 새 학기 양식을 만든다.
///
/// 구조 (위에서 아래로)
/// 1. 지금 양식 요약: 접수 중인지 마감인지, 질문 수, 받은 지원서 수, 지원 기간. 접수 열기와 마감 스위치(지원서 관리 화면과 같은 확인 시트와 문구)
/// 2. 지원 화면 주소: 복사와 QR
/// 3. 질문 목록: 기본 항목(이름, 학번, 학과, 전화번호, 희망 활동 시간)은 모든 지원서에 있다는 안내, 그 아래 임원이 만든 질문.
///    질문마다 메뉴에서 위로, 아래로, 삭제. (서버에 질문을 고치는 기능이 없다: 바꾸려면 지우고 다시 추가)
/// 4. 새 양식 만들기: 새 학기용. 이전 지원서가 지원서 관리에서 보이지 않게 되는 큰 동작이라 목록 맨 아래에 따로 둔다
///
/// 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받는다. 시트 안에서 입력하는 중에도 새로고침은 입력을 건드리지 않는다
class ApplicationFormManagePage extends ConsumerStatefulWidget {
  const ApplicationFormManagePage({super.key, this.preset});

  final ApplicationFormPreset? preset;

  @override
  ConsumerState<ApplicationFormManagePage> createState() =>
      _ApplicationFormManagePageState();
}

class _ApplicationFormManagePageState
    extends ConsumerState<ApplicationFormManagePage>
    with WidgetsBindingObserver {
  bool _presetShown = false;

  FormManagementNotifier get _n => ref.read(formManagementProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _n.refresh();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  /// 지금 양식이 접수 중인가 (질문을 바꾸는 동작에 접수 중 안내를 붙일지 정한다)
  /// 지금 실제로 접수를 받고 있는가 (서버가 계산한 accepting). 질문을 바꾸는 동작에 접수 중 안내를 붙일지 정한다.
  /// 스위치만 켜져 있고 기간 때문에 받지 않을 때는 이미 열려 있는 지원 화면이 없으므로 붙이지 않는다
  bool get _formOpen =>
      ref.read(formManagementProvider).form?.accepting ?? false;

  Object? get _lastError => ref.read(formManagementProvider).lastError;

  /// 실패한 쓰기를 알리는 글 (질문 내용은 담지 않는다)
  String _failureText(FormWriteResult r, String failure) {
    switch (r) {
      case FormWriteResult.invalid:
        return '$failure 입력한 내용을 서버가 받아들이지 않았어요. 다시 확인해 주세요.';
      case FormWriteResult.gone:
        return '$failure 대상이 이미 없어요. 목록을 다시 받았어요.';
      case FormWriteResult.hasAnswers:
        return questionHasAnswersMessage;
      case FormWriteResult.failedUnverified:
        return '$failure 처리됐는지 확인하지 못했어요. 당겨서 새로고침해 확인해 주세요.';
      case FormWriteResult.failedRechecked:
        return '$failure ${ErrorMessages.of(_lastError)}';
      default:
        return failure;
    }
  }

  /// 쓰기 결과를 스낵바로 안내한다 (시트가 없는 동작)
  void _report(FormWriteResult r, String done, String failure) {
    if (!mounted) return;
    switch (r) {
      case FormWriteResult.done:
        _toast(done);
      case FormWriteResult.doneAfterError:
        _toast('응답이 늦었지만 서버에서 바뀐 것을 확인했어요. $done');
      case FormWriteResult.ignored:
        break;
      default:
        _toast(_failureText(r, failure), tone: SmashSnackTone.error);
    }
  }

  /// 입력 시트에서 한 저장의 결과. 성공이나 처리 여부를 알 수 없는 경우(다시 보내면 중복될 수 있다)는 스낵바로 알리고 시트를 닫고,
  /// 그 밖의 실패는 시트 안에 보여서 입력을 그대로 둔다
  SaveOutcome _outcome(FormWriteResult r, String done, String failure) {
    switch (r) {
      case FormWriteResult.done:
      case FormWriteResult.doneAfterError:
        _report(r, done, failure);
        return (close: true, error: null);
      case FormWriteResult.failedUnverified:
        _report(r, done, failure);
        return (close: true, error: null);
      case FormWriteResult.ignored:
        return (close: false, error: null);
      default:
        return (close: false, error: _failureText(r, failure));
    }
  }

  // ------------------------------------------------------------ 동작

  /// 지원 접수 열기와 마감. 확인 시트와 결과 문구는 지원서 관리 화면과 같은 것을 쓴다
  late final FormAvailabilityFlow _flow = FormAvailabilityFlow(
    ops: _FormOps(ref),
    context: () => context,
    mounted: () => mounted,
    toast: (text, {bool error = false}) =>
        _toast(text, tone: error ? SmashSnackTone.error : SmashSnackTone.info),
  );

  /// 지원 접수 스위치. 확인 시트와 결과 문구, 기간이 끝난 뒤 다시 여는 흐름은 지원서 관리 화면과 같은 코드를 쓴다
  Future<void> _toggleOpen(bool wantOn) => _flow.onSwitch(wantOn);

  Future<void> _copyUrl() async {
    await Clipboard.setData(const ClipboardData(text: applyPageUrl));
    _toast('지원 화면 주소를 복사했어요.');
  }

  Future<void> _openLink() => showApplyLinkSheet(context, onCopy: _copyUrl);

  Future<void> _add({
    NewQuestionInput? prefill,
    bool submitOnOpen = false,
  }) async {
    await showAddQuestionSheet(
      context,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
      formOpen: _formOpen,
      onSubmit: (input) async =>
          _outcome(await _n.addQuestion(input), '질문을 추가했어요.', '질문을 추가하지 못했어요.'),
    );
  }

  Future<void> _openMenu(FormQuestionItem q, int index, int total) async {
    final choice = await showSmashActionSheet<String>(
      context: context,
      title: '${index + 1}번째 질문',
      actions: [
        if (index > 0)
          const SmashAction(
            value: 'up',
            label: '위로 옮기기',
            icon: Icons.arrow_upward,
          ),
        if (index < total - 1)
          const SmashAction(
            value: 'down',
            label: '아래로 옮기기',
            icon: Icons.arrow_downward,
          ),
        const SmashAction(
          value: 'delete',
          label: '질문 지우기',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'up':
        await _move(q, -1);
      case 'down':
        await _move(q, 1);
      case 'delete':
        await _delete(q);
    }
  }

  Future<void> _move(FormQuestionItem q, int delta) async {
    final r = await _n.moveQuestion(q.id, delta);
    _report(r, delta < 0 ? '질문을 위로 옮겼어요.' : '질문을 아래로 옮겼어요.', '순서를 바꾸지 못했어요.');
  }

  Future<void> _delete(FormQuestionItem q) async {
    final ok = await showActivityConfirmSheet(
      context,
      deleteQuestionConfirm(formOpen: _formOpen),
    );
    if (!ok || !mounted) return;
    final r = await _n.deleteQuestion(q.id);
    _report(r, '질문을 지웠어요.', '질문을 지우지 못했어요.');
  }

  Future<void> _create() async {
    final state = ref.read(formManagementProvider);
    final form = state.form;
    final choice = await showNewFormSheet(
      context,
      isFirst: form == null,
      questionCount: form?.questions.length ?? 0,
      applications: state.counts,
    );
    if (choice == null || !mounted) return;
    final r = await _n.createForm(copyQuestions: choice.copyQuestions);
    _report(
      r,
      '새 양식을 만들었어요. 질문을 확인한 뒤 위 지원 접수 스위치로 열어 주세요.',
      '새 양식을 만들지 못했어요.',
    );
  }

  Future<void> _period() async {
    if (ref.read(formManagementProvider).form == null) return;
    await _flow.editPeriod();
  }

  void _presetOnce(FormManagementState state) {
    final p = widget.preset;
    if (_presetShown || p == null || state.phase != FormPhase.ready) return;
    if (!p.openAdd &&
        p.openConfirm == null &&
        p.openMenuIndex == null &&
        !p.openLink &&
        !p.openPeriod &&
        !p.openReopen) {
      return;
    }
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final form = state.form!;
      if (p.openAdd) {
        await _add(prefill: p.addPrefill, submitOnOpen: p.addSubmitOnOpen);
      } else if (p.openLink) {
        await _openLink();
      } else if (p.openReopen) {
        await _flow.reopen();
      } else if (p.openPeriod) {
        await _flow.editPeriod(initialAlsoOpen: p.periodAlsoOpen);
      } else if (p.openMenuIndex != null &&
          p.openMenuIndex! < form.questions.length) {
        await _openMenu(
          form.questions[p.openMenuIndex!],
          p.openMenuIndex!,
          form.questions.length,
        );
      } else if (p.openConfirm == 'delete') {
        await showActivityConfirmSheet(
          context,
          deleteQuestionConfirm(formOpen: _formOpen),
        );
      } else if (p.openConfirm == 'close' || p.openConfirm == 'open') {
        await showActivityConfirmSheet(
          context,
          p.openConfirm == 'open'
              ? openFormConfirm()
              : closeFormConfirm(
                  availability: form.availability,
                  hasPeriod: form.start != null || form.end != null,
                ),
        );
      } else if (p.openConfirm == 'create') {
        await showNewFormSheet(
          context,
          questionCount: form.questions.length,
          applications: state.counts,
        );
      }
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _summary(FormManagementState state, ApplicationFormData form) {
    final counts = state.counts;
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: SmashLabel('지금 양식', style: SmashText.heading),
              ),
              FormAcceptPill(
                availability: form.availability,
                start: form.start,
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashLabel(
            '질문 ${form.questions.length}개',
            style: SmashText.tabular(SmashText.body),
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            counts == null
                ? '받은 지원서 수는 불러오지 못했어요.'
                : '받은 지원서 ${counts.total}건, 처리 대기 ${counts.pending}건',
            style: SmashText.tabular(SmashText.body),
          ),
          const SizedBox(height: SmashSpacing.sm),
          const Divider(height: 1),
          SmashSwitchRow(
            label: '지원 접수',
            description: form.availability.switchDescription,
            value: form.availability.switchOn,
            onChanged: state.busy ? null : _toggleOpen,
          ),
          if (form.availability == FormAvailability.inactive &&
              periodSummary(form.start, form.end) != null)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: SmashLabel(
                periodSummary(form.start, form.end)!,
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
          const Divider(height: 1),
          const SizedBox(height: SmashSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  label:
                      '지원 기간, 시작 ${_startText(form.start)}, 마감 ${_endText(form.end)}',
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SmashLabel('지원 기간 안내', style: SmashText.bodyStrong),
                        const SizedBox(height: 2),
                        SmashLabel(
                          '시작 ${_startText(form.start)}',
                          style: SmashText.tabular(SmashText.caption),
                        ),
                        SmashLabel(
                          '마감 ${_endText(form.end)}',
                          style: SmashText.tabular(SmashText.caption),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SmashIconButton(
                icon: Icons.edit_outlined,
                semanticLabel: '지원 기간 바꾸기',
                onPressed: state.busy ? null : _period,
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          const SmashInlineNotice(message: periodHelp),
        ],
      ),
    );
  }

  static String _startText(DateTime? s) =>
      s == null ? '정하지 않음' : shortDateTimeWd(s);

  static String _endText(DateTime? e) =>
      e == null ? '정하지 않음' : deadlineLabel(e);

  Widget _link() => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('지원 화면 주소', style: SmashText.bodyStrong),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          '지원하려는 사람에게 이 주소를 알려 주세요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '주소 복사',
          icon: Icons.copy_outlined,
          variant: SmashButtonVariant.secondary,
          onPressed: _copyUrl,
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '주소와 QR 보기',
          icon: Icons.qr_code_2,
          variant: SmashButtonVariant.secondary,
          onPressed: _openLink,
        ),
      ],
    ),
  );

  Widget _questionCard(FormQuestionItem q, int index, int total, bool busy) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: questionSemantics(q, index, total),
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SmashLabel(
                        '${index + 1}번째 질문',
                        style: SmashText.tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      SmashLabel(q.content, style: SmashText.bodyStrong),
                      const SizedBox(height: SmashSpacing.xs),
                      Wrap(
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                kindIcon(q.kind),
                                size: 16,
                                color: SmashColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: SmashLabel(
                                  q.kind.label,
                                  style: SmashText.caption.copyWith(
                                    color: SmashColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SmashLabel(
                            q.isRequired ? '꼭 답해요' : '비워 둘 수 있어요',
                            style: SmashText.caption.copyWith(
                              color: q.isRequired
                                  ? SmashColors.brandDeep
                                  : SmashColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      if (q.kind == QuestionKind.select &&
                          q.optionList.isNotEmpty) ...[
                        const SizedBox(height: SmashSpacing.xs),
                        SmashLabel(
                          '선택지 ${q.optionList.join(', ')}',
                          style: SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            SmashIconButton(
              icon: Icons.more_vert,
              semanticLabel: '${index + 1}번째 질문 메뉴',
              onPressed: busy ? null : () => _openMenu(q, index, total),
            ),
          ],
        ),
      ),
    );
  }

  Widget _questions(FormManagementState state, ApplicationFormData form) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashSectionHeader(
          title: '질문 ${form.questions.length}개',
          padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
        ),
        SmashPanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.lock_outline,
                  size: 18,
                  color: SmashColors.textSecondary,
                ),
              ),
              const SizedBox(width: SmashSpacing.sm),
              Expanded(
                child: SmashLabel(
                  '이름, 학번, 학과, 전화번호, 희망 활동 시간은 모든 지원서에 기본으로 들어가요. 아래는 임원이 더한 질문이에요.',
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SmashSpacing.sm),
        if (form.questions.isEmpty)
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.help_outline,
              title: '더한 질문이 없어요',
              message: '질문 없이도 지원서를 받을 수 있어요. 지원 동기 같은 질문을 더하려면 아래 단추를 눌러 주세요.',
              liveRegion: true,
            ),
          )
        else
          for (var i = 0; i < form.questions.length; i++)
            _questionCard(
              form.questions[i],
              i,
              form.questions.length,
              state.busy,
            ),
        const SizedBox(height: SmashSpacing.xs),
        SmashButton(
          label: '질문 추가',
          icon: Icons.add,
          variant: SmashButtonVariant.secondary,
          isLoading: state.busy,
          onPressed: state.busy ? null : () => _add(),
        ),
      ],
    );
  }

  Widget _newForm(FormManagementState state) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('새 학기 양식', style: SmashText.bodyStrong),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          '새 학기 지원을 받을 때 새 양식을 만들어요. 지금 양식은 마감되고 지원서 관리에는 새 양식의 지원서만 보여요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '새 양식 만들기',
          icon: Icons.post_add,
          variant: SmashButtonVariant.secondary,
          isLoading: state.busy,
          onPressed: state.busy ? null : _create,
        ),
      ],
    ),
  );

  List<Widget> _body(FormManagementState state) {
    switch (state.phase) {
      case FormPhase.loading:
        return [
          Semantics(
            container: true,
            label: '지원서 양식을 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 160),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 72),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 72),
                  ],
                ),
              ),
            ),
          ),
        ];
      case FormPhase.failed:
        if (isFormNotFound(state.loadError)) {
          return [
            SmashPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SmashStateMessage(
                    icon: Icons.post_add,
                    title: '아직 만든 양식이 없어요',
                    message:
                        '처음 지원을 받으려면 지원서 양식부터 만들어요. 만든 뒤에 질문을 더하고 지원 접수 스위치로 열어 주세요.',
                    liveRegion: true,
                  ),
                  const SizedBox(height: SmashSpacing.sm),
                  SmashButton(
                    label: '첫 양식 만들기',
                    icon: Icons.post_add,
                    isLoading: state.busy,
                    onPressed: state.busy ? null : _create,
                  ),
                ],
              ),
            ),
          ];
        }
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: '지원서 양식을 불러오지 못했어요',
              message: ErrorMessages.of(state.loadError),
              actionLabel: '다시 시도',
              onAction: _n.load,
              liveRegion: true,
            ),
          ),
        ];
      case FormPhase.ready:
        final form = state.form!;
        return [
          _summary(state, form),
          const SizedBox(height: SmashSpacing.md),
          _link(),
          const SizedBox(height: SmashSpacing.sm),
          _questions(state, form),
          const SizedBox(height: SmashSpacing.lg),
          _newForm(state),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(formManagementProvider);
    _presetOnce(state);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '지원서 양식 관리',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: _body(state),
          ),
        ),
      ),
    );
  }
}

/// 지원 접수 흐름이 양식 관리 화면의 서버 쓰기를 부르는 입구
class _FormOps implements FormFlowOps {
  _FormOps(this.ref);

  final WidgetRef ref;

  FormManagementState get _s => ref.read(formManagementProvider);
  FormManagementNotifier get _n => ref.read(formManagementProvider.notifier);

  @override
  FormAvailability? get availability => _s.form?.availability;

  @override
  DateTime? get start => _s.form?.start;

  @override
  DateTime? get end => _s.form?.end;

  @override
  DateTime? get serverToday => _s.serverToday;

  @override
  Object? get lastError => _s.lastError;

  @override
  Future<FormToggleResult> setOpen(bool open) async =>
      toggleResultOf(await _n.setActive(open));

  @override
  Future<({FormToggleResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) async {
    final r = await _n.savePeriod(start, end, alsoOpen: alsoOpen);
    return (result: toggleResultOf(r.result), periodSaved: r.periodSaved);
  }
}
