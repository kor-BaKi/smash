import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'application_detail_page.dart';
import 'application_models.dart';
import '../waiting_members/waiting_members_page.dart';
import 'application_widgets.dart';
import 'applications_provider.dart';
import '../application_form/form_availability_flow.dart';
import 'form_accept_status.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class ApplicationsPreset {
  const ApplicationsPreset({
    this.filter,
    this.query,
    this.openAcceptAll = false,
    this.result,
    this.snack,
    this.openForm,
  });

  final ApplicationStatus? filter;
  final String? query;

  /// 열자마자 전체 합격 확인 시트를 연다
  final bool openAcceptAll;

  /// 열자마자 전체 합격 결과 시트를 보인다
  final AcceptAllResult? result;
  final String? snack;

  /// 열자마자 지원 접수 흐름의 한 장면을 연다: 'close'(끄기 확인 시트), 'reopen'("언제까지 더 받을까요?" 시트)
  final String? openForm;
}

/// 운영 탭의 "지원서 관리": 지원서를 상태별로 보고, 열어서 처리하고, 전체 합격과 엑셀 내보내기를 한다.
///
/// - 위쪽에 지원 접수 열기/마감, 처리 대기 수와 전체 합격 입구를 두고, 그 아래에 검색(이름이나 학번)과 상태 전환(처리 대기, 합격, 불합격)과 목록이 있다.
///   전환의 숫자는 검색과 상관없이 전체 수이다 (처리 대기 수가 항상 한눈에 보인다)
/// - 카드: 이름, 상태(아이콘과 글자), 처리 대기인데 이미 부원이면 "이미 부원이에요", 학번과 학과, 지원한 날. 연락처는 목록에 보이지 않는다
/// - 전체 합격은 확인 시트에서 "N명이 합격하고, M명은 이미 부원이라 건너뛰어요"를 알리고 확인을 받은 뒤에만 보낸다. 되돌릴 수 없어서 실행 중에는 다시 누를 수 없고,
///   실패하면 서버의 현재 목록을 받아 실제 상태를 보여 준다. 합격시킬 지원서가 없으면 누를 수 없고 이유가 보인다
/// - 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받는다 (검색어와 고른 상태는 그대로)
/// - 입력창은 검색 하나뿐이고 잃을 작업이 아니라서 나가기 보호는 쓰지 않는다
class ApplicationsPage extends ConsumerStatefulWidget {
  const ApplicationsPage({super.key, this.preset});

  final ApplicationsPreset? preset;

  @override
  ConsumerState<ApplicationsPage> createState() => _ApplicationsPageState();
}

class _ApplicationsPageState extends ConsumerState<ApplicationsPage>
    with WidgetsBindingObserver {
  late final TextEditingController _search = TextEditingController(
    text: widget.preset?.query,
  );
  late ApplicationStatus _filter =
      widget.preset?.filter ?? ApplicationStatus.pending;
  bool _presetShown = false;

  ApplicationsNotifier get _n => ref.read(applicationsProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
      final openForm = widget.preset?.openForm;
      if (openForm == 'close') _flow.onSwitch(false);
      if (openForm == 'reopen') _flow.reopen();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _n.refresh();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  // ------------------------------------------------------------ 동작

  Future<void> _acceptAll() async {
    final preview = ref.read(applicationsProvider).preview;
    if (!preview.canRun) return;
    final ok = await showActivityConfirmSheet(
      context,
      acceptAllConfirm(
        willAccept: preview.willAccept,
        willSkip: preview.willSkip,
      ),
    );
    if (!ok || !mounted) return;
    final outcome = await _n.acceptAll();
    if (!mounted) return;
    switch (outcome.kind) {
      case AcceptAllKind.done:
        await showAcceptAllResultSheet(
          context,
          outcome.result!,
          previewAccept: outcome.previewAccept,
        );
      case AcceptAllKind.failedRechecked:
        final pending = ref.read(applicationsProvider).preview.pending;
        _toast(
          ErrorMessages.concurrentOr(
            outcome.error,
            '전체 합격이 끝났는지 알 수 없었어요. 서버의 현재 목록을 다시 받았어요. 처리 대기는 $pending명이에요. 확인한 뒤에 다시 시도해 주세요.',
          ),
          tone: SmashSnackTone.error,
        );
      case AcceptAllKind.failedUnverified:
        _toast(
          '전체 합격이 처리됐는지 확인하지 못했어요. 아래로 당겨서 새로고침해 현재 상태를 확인한 뒤에 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
      case AcceptAllKind.ignored:
        break;
    }
  }

  late final FormAvailabilityFlow _flow = FormAvailabilityFlow(
    ops: _ApplicationsOps(ref),
    context: () => context,
    mounted: () => mounted,
    toast: (text, {bool error = false}) =>
        _toast(text, tone: error ? SmashSnackTone.error : SmashSnackTone.info),
  );

  /// 지원 접수 스위치. 지원서 양식 관리 화면과 같은 흐름(확인 시트, 결과 문구, 기간이 끝난 뒤 다시 여는 시트)을 쓴다
  Future<void> _toggleForm(bool wantOn) => _flow.onSwitch(wantOn);

  Future<void> _export() async {
    if (ref.read(applicationsProvider).exporting) return;
    final progress = showSmashSnackBar(
      context,
      '엑셀 파일을 준비하고 있어요.',
      tone: SmashSnackTone.progress,
    );
    final (result, error) = await _n.exportExcel(
      ref.read(applicationExcelFetcherProvider),
      ref.read(applicationExcelSaverProvider),
    );
    if (!mounted) return;
    switch (result) {
      case ExportResult.done:
        _toast('엑셀 파일을 저장했어요.');
      case ExportResult.fetchFailed:
        _toast(
          '엑셀 파일을 받지 못했어요. ${ErrorMessages.of(error)}',
          tone: SmashSnackTone.error,
        );
      case ExportResult.saveFailed:
        _toast(
          '엑셀 파일을 저장하지 못했어요. 저장 위치와 저장 권한을 확인한 뒤 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
      case ExportResult.cancelled:
        progress.dismiss(); // 스스로 그만둔 것이라 안내하지 않는다
      case ExportResult.ignored:
        break;
    }
  }

  void _open(ApplicationRecord a) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ApplicationReviewPage(applicationId: a.id),
      ),
    );
  }

  void _openWaitingMembers() {
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute(builder: (_) => const WaitingMembersPage()),
        )
        .then((_) {
          if (mounted) _n.refresh();
        });
  }

  void _presetOnce(ApplicationsState state) {
    if (_presetShown || state.phase != ListPhase.ready) return;
    final p = widget.preset;
    if (p == null || (!p.openAcceptAll && p.result == null)) return;
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (p.result != null) {
        await showAcceptAllResultSheet(
          context,
          p.result!,
          previewAccept: state.preview.willAccept,
        );
      } else {
        final pv = state.preview;
        await showActivityConfirmSheet(
          context,
          acceptAllConfirm(willAccept: pv.willAccept, willSkip: pv.willSkip),
        );
      }
    });
  }

  // ------------------------------------------------------------ 화면

  bool _matches(ApplicationRecord a) {
    final q = _search.text.trim();
    if (q.isEmpty) return true;
    return a.name.contains(q) || a.studentNo.contains(q);
  }

  Widget _formRow(ApplicationsState state) {
    if (state.formStatus == FormStatus.failed) {
      return SmashInlineNotice(
        message: '지원 접수 상태를 확인하지 못했어요.',
        tone: SmashNoticeTone.warning,
        actionLabel: '다시 시도',
        onAction: _n.refresh,
      );
    }
    final open = state.formOpen;
    if (open == null) return const SizedBox.shrink();
    final availability =
        state.formAvailability ??
        FormAvailability.fallback(isActive: open, accepting: open);
    final period = state.formPeriod;
    final summary = availability == FormAvailability.inactive
        ? periodSummary(period?.start, period?.end)
        : null;
    return SmashPanel(
      // 안쪽 위아래 여백은 각 줄이 가지고 있어서 좌우만 둔다 (글자와 스위치가 카드 가장자리에 붙지 않게)
      padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: SmashSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FormAcceptPill(
                availability: availability,
                start: period?.start,
              ),
            ),
          ),
          SmashSwitchRow(
            label: '지원 접수',
            description: availability.switchDescription,
            value: availability.switchOn,
            onChanged: state.toggling ? null : _toggleForm,
          ),
          if (summary != null)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: SmashLabel(
                summary,
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summary(ApplicationsState state) {
    final pv = state.preview;
    final String? reason;
    if (state.needsRecheck) {
      reason = '전체 합격이 처리됐는지 확인하지 못했어요. 아래로 당겨서 새로고침한 뒤에 다시 시도해 주세요.';
    } else if (pv.pending == 0) {
      reason = '처리 대기 지원서가 없어요.';
    } else if (!pv.canRun) {
      reason = '처리 대기 지원서가 모두 이미 부원이라 합격시킬 수 없어요.';
    } else {
      reason = null;
    }
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: SmashLabel(
              '처리 대기 ${pv.pending}명',
              style: SmashText.tabular(SmashText.heading),
            ),
          ),
          if (pv.willSkip > 0)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.xs),
              child: SmashLabel(
                '이미 부원인 지원서 ${pv.willSkip}명이 들어 있어요.',
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '전체 합격',
            icon: Icons.groups_outlined,
            isLoading: state.acceptingAll,
            onPressed: (pv.canRun && !state.acceptingAll && !state.needsRecheck)
                ? _acceptAll
                : null,
          ),
          Padding(
            padding: const EdgeInsets.only(top: SmashSpacing.xs),
            child: Semantics(
              liveRegion: reason != null,
              child: SmashLabel(
                reason ?? '전체 합격은 되돌릴 수 없어요.',
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 상태 전환 세 칸. 좁은 폭에서도 한 줄이도록 "처리 대기"만 "대기"로 줄여 보이고, 읽을 때는 "처리 대기 3건"이다
  Widget _filters(ApplicationsState state) {
    return SmashSegmentedControl<ApplicationStatus>(
      compact: true,
      semanticLabel: '지원서 상태',
      selected: _filter,
      onChanged: (s) => setState(() => _filter = s),
      segments: [
        for (final s in ApplicationStatus.values)
          SmashSegment(
            value: s,
            label:
                '${s == ApplicationStatus.pending ? '대기' : s.label} ${state.countOf(s)}',
            semanticLabel: '${s.label} ${state.countOf(s)}건',
          ),
      ],
    );
  }

  Widget _card(ApplicationRecord a) {
    final memo = a.memo;
    final date = a.appliedDateText;
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        onTap: () => _open(a),
        child: Semantics(
          container: true,
          button: true,
          label: [
            a.name,
            a.status.label,
            if (a.blockedByMember) AlreadyMemberPill.label,
            '학번 ${a.studentNo}',
            a.department,
            if (date.isNotEmpty) '$date 지원',
          ].join(', '),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          SmashLabel(a.name, style: SmashText.bodyStrong),
                          ApplicationStatusPill(status: a.status),
                          if (a.blockedByMember) const AlreadyMemberPill(),
                        ],
                      ),
                      const SizedBox(height: SmashSpacing.xs),
                      SmashLabel(
                        '${a.studentNo} · ${a.department}${date.isEmpty ? '' : ' · $date 지원'}',
                        style: SmashText.tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                      if (memo != null && memo.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: SmashSpacing.xs),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.sticky_note_2_outlined,
                                size: 14,
                                color: SmashColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: SmashLabel(
                                  memo,
                                  style: SmashText.caption.copyWith(
                                    color: SmashColors.textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: SmashColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _listBody(ApplicationsState state) {
    switch (state.phase) {
      case ListPhase.loading:
        return [
          Semantics(
            container: true,
            label: '지원서를 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 96),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 96),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 96),
                  ],
                ),
              ),
            ),
          ),
        ];
      case ListPhase.failed:
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: '지원서를 불러오지 못했어요',
              message: ErrorMessages.of(state.loadError),
              actionLabel: '다시 시도',
              onAction: _n.load,
              liveRegion: true,
            ),
          ),
        ];
      case ListPhase.ready:
        final inStatus = state.items.where((a) => a.status == _filter).toList();
        final shown = inStatus.where(_matches).toList();
        if (state.items.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.description_outlined,
                title: '아직 지원서가 없어요',
                message: '지원자가 지원서를 내면 여기에 나타나요.',
                liveRegion: true,
              ),
            ),
          ];
        }
        if (inStatus.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: ApplicationStatusPill.iconOf(_filter),
                title: '${_filter.label} 지원서가 없어요',
                liveRegion: true,
              ),
            ),
          ];
        }
        if (shown.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.search_off,
                title: '검색 결과가 없어요',
                message: '이름이나 학번을 다시 확인해 주세요.',
                actionLabel: '검색어 지우기',
                onAction: () => setState(_search.clear),
                liveRegion: true,
              ),
            ),
          ];
        }
        final searching = _search.text.trim().isNotEmpty;
        return [
          SmashSectionHeader(
            title: searching
                ? '검색 결과 ${shown.length}명'
                : '${_filter.label} ${shown.length}명',
            padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
          ),
          for (final a in shown) _card(a),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(applicationsProvider);
    _presetOnce(state);
    return SmashScaffold(
      appBar: SmashAppBar(
        title: '지원서 관리',
        onBack: () => Navigator.of(context).maybePop(),
        actions: [
          SmashIconButton(
            icon: Icons.download_outlined,
            semanticLabel: state.exporting ? '엑셀로 내보내기, 처리 중' : '엑셀로 내보내기',
            onPressed: state.exporting ? null : _export,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _n.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: [
            if (state.phase == ListPhase.ready) ...[
              _formRow(state),
              const SizedBox(height: SmashSpacing.md),
              _summary(state),
              const SizedBox(height: SmashSpacing.md),
              SmashTextField(
                label: '이름이나 학번으로 검색',
                controller: _search,
                prefix: const Icon(Icons.search),
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: SmashSpacing.sm),
              _filters(state),
              const SizedBox(height: SmashSpacing.sm),
            ],
            ..._listBody(state),
            if (state.phase == ListPhase.ready) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashButton(
                label: '가입 대기 관리',
                icon: Icons.person_add_alt_outlined,
                variant: SmashButtonVariant.secondary,
                onPressed: _openWaitingMembers,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 건너뛴 이유별 문구: "이미 부원인 M명과 탈퇴한 지원자 K명은 건너뛰었어요." 건수가 0인 이유는 문구에서 뺀다. 둘 다 0이면 null
String? acceptAllSkipText(AcceptAllResult result) {
  final parts = [
    if (result.skippedAlreadyMember > 0)
      '이미 부원인 ${result.skippedAlreadyMember}명',
    if (result.skippedAnonymized > 0) '탈퇴한 지원자 ${result.skippedAnonymized}명',
  ];
  if (parts.isEmpty) return null;
  return '${parts.join('과 ')}은 건너뛰었어요. 건너뛴 지원서는 처리 대기에 남아 있어요.';
}

/// 위 두 이유가 아닌 다른 이유로 건너뛴 수 (서버가 새 이유를 더하면 여기에 잡힌다)
int acceptAllOtherSkipped(AcceptAllResult result) {
  final other =
      result.skipped - result.skippedAlreadyMember - result.skippedAnonymized;
  return other > 0 ? other : 0;
}

/// 전체 합격 결과 시트. 숫자는 서버 응답을 그대로 쓴다 (확인할 때 센 숫자와 다르면 그 사실을 알린다)
Future<void> showAcceptAllResultSheet(
  BuildContext context,
  AcceptAllResult result, {
  int? previewAccept,
}) {
  final differs = previewAccept != null && previewAccept != result.accepted;
  return showSmashSheet<void>(
    context: context,
    title: '전체 합격 결과',
    builder: (sheetContext) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultLine(icon: Icons.check, text: '${result.accepted}명을 합격 처리했어요.'),
        if (acceptAllSkipText(result) != null)
          _ResultLine(
            icon: Icons.how_to_reg_outlined,
            text: acceptAllSkipText(result)!,
          ),
        if (acceptAllOtherSkipped(result) > 0)
          _ResultLine(
            icon: Icons.info_outline,
            text: '${acceptAllOtherSkipped(result)}명은 다른 이유로 건너뛰었어요.',
          ),
        if (differs)
          const _ResultLine(
            icon: Icons.info_outline,
            text: '확인할 때와 숫자가 달라요. 그동안 지원서가 바뀌었을 수 있어요.',
          ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '확인',
          onPressed: () => Navigator.of(sheetContext).pop(),
        ),
      ],
    ),
  );
}

class _ResultLine extends StatelessWidget {
  const _ResultLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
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
}

/// 지원 접수 흐름이 지원서 관리 화면의 서버 쓰기를 부르는 입구
class _ApplicationsOps implements FormFlowOps {
  _ApplicationsOps(this.ref);

  final WidgetRef ref;

  ApplicationsState get _s => ref.read(applicationsProvider);
  ApplicationsNotifier get _n => ref.read(applicationsProvider.notifier);

  @override
  FormAvailability? get availability {
    final open = _s.formOpen;
    if (open == null) return null;
    return _s.formAvailability ??
        FormAvailability.fallback(isActive: open, accepting: open);
  }

  @override
  DateTime? get start => _s.formPeriod?.start;

  @override
  DateTime? get end => _s.formPeriod?.end;

  @override
  DateTime? get serverToday => _s.formServerToday;

  @override
  Object? get lastError => _n.lastFormError;

  @override
  Future<FormToggleResult> setOpen(bool open) => _n.setFormOpen(open);

  @override
  Future<({FormToggleResult result, bool periodSaved})> savePeriod(
    DateTime? start,
    DateTime? end, {
    required bool alsoOpen,
  }) => _n.savePeriod(start, end, alsoOpen: alsoOpen);
}
