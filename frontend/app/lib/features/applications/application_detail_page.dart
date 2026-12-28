import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../../core/format/phone_format.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'application_detail_provider.dart';
import 'application_models.dart';
import 'application_widgets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class ApplicationReviewPreset {
  const ApplicationReviewPreset({this.memoText, this.openConfirm, this.snack});

  /// 메모 입력창에 이미 쓴 글 (입력 중 장면)
  final String? memoText;

  /// 열자마자 확인 시트를 연다: 'accept', 'reject', 'cancelReject'
  final String? openConfirm;
  final String? snack;
}

/// 지원서 상세: 지원자 정보, 질문별 답변, 임원 메모, 현재 상태에 맞는 처리 단추.
///
/// - 처리 대기: 합격과 불합격. 이미 부원이면(같은 학번의 계정이 있음) 합격 단추가 막히고 이유가 보인다 (서버도 409로 막는다)
/// - 합격: 처리 단추가 없다 (합격을 되돌리는 기능이 서버에 없다). 불합격: 불합격 취소 (처리 대기로 돌아간다)
/// - 합격, 불합격, 불합격 취소는 확인 시트를 거치고, 끝나면(실패해도) 서버 값을 다시 받아 화면을 맞춘다. 처리 중에는 단추가 잠긴다
/// - 메모는 추가와 삭제(확인 시트)가 있다. 메모를 쓰는 중에 나가면 확인을 받는다 (저장하면 확인 없이 나간다)
/// - 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받고, 쓰던 메모는 그대로 둔다
class ApplicationReviewPage extends ConsumerStatefulWidget {
  const ApplicationReviewPage({
    super.key,
    required this.applicationId,
    this.preset,
  });

  final int applicationId;
  final ApplicationReviewPreset? preset;

  @override
  ConsumerState<ApplicationReviewPage> createState() =>
      _ApplicationReviewPageState();
}

class _ApplicationReviewPageState extends ConsumerState<ApplicationReviewPage>
    with WidgetsBindingObserver {
  late final TextEditingController _memo = TextEditingController(
    text: widget.preset?.memoText,
  );
  bool _presetShown = false;

  ApplicationDetailNotifier get _n =>
      ref.read(applicationDetailProvider(widget.applicationId).notifier);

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
    _memo.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _n.refresh();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  ApplicationDetailState get _state =>
      ref.read(applicationDetailProvider(widget.applicationId));

  // ------------------------------------------------------------ 동작

  Future<void> _accept(ApplicationRecord r) async {
    final ok = await showActivityConfirmSheet(context, acceptConfirm(r.name));
    if (!ok || !mounted) return;
    _report(await _n.accept(), '합격 처리했어요.', failure: '합격 처리하지 못했어요.');
  }

  Future<void> _reject(ApplicationRecord r) async {
    final ok = await showActivityConfirmSheet(context, rejectConfirm(r.name));
    if (!ok || !mounted) return;
    _report(await _n.reject(), '불합격 처리했어요.', failure: '불합격 처리하지 못했어요.');
  }

  Future<void> _cancelReject(ApplicationRecord r) async {
    final ok = await showActivityConfirmSheet(
      context,
      cancelRejectConfirm(r.name),
    );
    if (!ok || !mounted) return;
    _report(
      await _n.cancelReject(),
      '불합격을 취소했어요. 처리 대기로 돌아왔어요.',
      failure: '불합격을 취소하지 못했어요.',
    );
  }

  void _report(
    ApplicationActionResult result,
    String done, {
    required String failure,
  }) {
    if (!mounted) return;
    switch (result) {
      case ApplicationActionResult.done:
        _toast(done);
      case ApplicationActionResult.alreadyMember:
        _toast('이미 부원이라 합격시킬 수 없어요.', tone: SmashSnackTone.error);
      case ApplicationActionResult.anonymized:
        _toast(anonymizedAcceptMessage, tone: SmashSnackTone.error);
      case ApplicationActionResult.gone:
        break; // 화면이 "찾을 수 없어요"로 바뀐다
      case ApplicationActionResult.failedRechecked:
        _toast(
          '$failure ${ErrorMessages.of(_state.lastError)}',
          tone: SmashSnackTone.error,
        );
      case ApplicationActionResult.failedUnverified:
        _toast(
          '$failure 상태를 확인하지 못했어요. 당겨서 새로고침해 주세요.',
          tone: SmashSnackTone.error,
        );
      case ApplicationActionResult.ignored:
        break;
    }
  }

  Future<void> _addMemo() async {
    final text = _memo.text;
    final result = await _n.addMemo(text);
    if (!mounted) return;
    switch (result) {
      case MemoResult.done:
        _memo.clear();
        FocusScope.of(context).unfocus();
        _toast('메모를 추가했어요.');
      case MemoResult.failed:
        _toast(
          '메모를 추가하지 못했어요. ${ErrorMessages.of(_state.lastError)} 쓴 내용은 그대로 두었어요.',
          tone: SmashSnackTone.error,
        );
      case MemoResult.ignored:
        break;
    }
  }

  Future<void> _deleteMemo(ApplicationMemoItem m) async {
    final ok = await showActivityConfirmSheet(context, deleteMemoConfirm());
    if (!ok || !mounted) return;
    final result = await _n.deleteMemo(m.id);
    if (!mounted) return;
    switch (result) {
      case MemoResult.done:
        _toast('메모를 지웠어요.');
      case MemoResult.failed:
        _toast(
          '메모를 지우지 못했어요. ${ErrorMessages.of(_state.lastError)}',
          tone: SmashSnackTone.error,
        );
      case MemoResult.ignored:
        break;
    }
  }

  void _presetOnce(ApplicationDetailState state) {
    final kind = widget.preset?.openConfirm;
    final r = state.record;
    if (_presetShown || kind == null || r == null) return;
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final data = switch (kind) {
        'reject' => rejectConfirm(r.name),
        'cancelReject' => cancelRejectConfirm(r.name),
        _ => acceptConfirm(r.name),
      };
      showActivityConfirmSheet(context, data);
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _statusPanel(ApplicationRecord r) {
    final String? note;
    final IconData noteIcon;
    if (r.blockedByMember) {
      note = '이미 부원이에요. 같은 학번의 계정이 있어서 합격시킬 수 없어요.';
      noteIcon = Icons.how_to_reg_outlined;
    } else if (r.status == ApplicationStatus.accepted) {
      note = '합격했어요. 지원자가 앱에서 가입하면 부원이 돼요. 아직 가입하지 않았다면 가입 대기 관리에서 볼 수 있어요.';
      noteIcon = Icons.check;
    } else if (r.status == ApplicationStatus.rejected) {
      note = '불합격이에요. 불합격 취소를 누르면 처리 대기로 돌아가요.';
      noteIcon = Icons.close;
    } else {
      note = null;
      noteIcon = Icons.info_outline;
    }
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            children: [
              ApplicationStatusPill(status: r.status),
              if (r.blockedByMember) const AlreadyMemberPill(),
              if (r.appliedDateFullText.isNotEmpty)
                SmashLabel(
                  '${r.appliedDateFullText} 지원',
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
            ],
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.sm),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        noteIcon,
                        size: 18,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.sm),
                    Expanded(child: SmashLabel(note, style: SmashText.body)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmashLabel(
          label,
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: 2),
        SmashLabel(
          value.isEmpty ? '없음' : value,
          style: SmashText.tabular(SmashText.body),
        ),
      ],
    ),
  );

  Widget _infoPanel(ApplicationRecord r) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('지원자 정보', style: SmashText.heading),
        ),
        const SizedBox(height: SmashSpacing.sm),
        _info('이름', r.name),
        _info('학번', r.studentNo),
        _info('학과', r.department),
        _info('전화번호', formatPhone(r.phone)),
        _info('희망 활동 시간', r.availabilityText),
      ],
    ),
  );

  Widget _answersPanel(ApplicationRecord r) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('질문 답변', style: SmashText.heading),
        ),
        const SizedBox(height: SmashSpacing.sm),
        if (r.answers.isEmpty)
          SmashLabel(
            '받은 답변이 없어요.',
            style: SmashText.body.copyWith(color: SmashColors.textSecondary),
          )
        else
          for (final a in r.answers) _info(a.question, a.answer),
      ],
    ),
  );

  Widget _memoPanel(ApplicationDetailState state, ApplicationRecord r) {
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: SmashLabel('임원 메모', style: SmashText.heading),
          ),
          const SizedBox(height: SmashSpacing.sm),
          if (r.memos.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: SmashLabel(
                '아직 메모가 없어요.',
                style: SmashText.body.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
          for (final m in r.memos)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      label:
                          '${m.writerName}, ${m.createdAt.replaceFirst('T', ' ')}, ${m.content}',
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SmashLabel(
                              '${m.writerName} · ${m.createdAt.replaceFirst('T', ' ')}',
                              style: SmashText.tabular(
                                SmashText.caption.copyWith(
                                  color: SmashColors.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            SmashLabel(m.content, style: SmashText.body),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SmashIconButton(
                    icon: Icons.delete_outline,
                    semanticLabel: '${m.writerName}님이 쓴 메모 지우기',
                    onPressed: state.deletingMemoIds.contains(m.id)
                        ? null
                        : () => _deleteMemo(m),
                  ),
                ],
              ),
            ),
          SmashTextField(
            label: '메모 쓰기',
            hint: '지원자에 대한 메모를 남겨 주세요',
            controller: _memo,
            maxLines: 3,
            minLines: 1,
            enabled: !state.addingMemo,
          ),
          const SizedBox(height: SmashSpacing.sm),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _memo,
            builder: (context, value, _) => SmashButton(
              label: '메모 추가',
              icon: Icons.add,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              isLoading: state.addingMemo,
              onPressed: value.text.trim().isEmpty || state.addingMemo
                  ? null
                  : _addMemo,
            ),
          ),
        ],
      ),
    );
  }

  Widget? _bottomBar(ApplicationDetailState state, ApplicationRecord r) {
    final busy = state.busy;
    switch (r.status) {
      case ApplicationStatus.pending:
        // 글자가 크면 단추가 화면을 다 덮으므로 높이를 줄이고 넘치면 안에서 스크롤한다 (안내 막대가 보일 자리를 남긴다)
        return SmashBottomBar(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  MediaQuery.sizeOf(context).height *
                  (MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.5
                      ? 0.22
                      : 0.4),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SmashButton(
                    label: '합격 처리',
                    icon: Icons.check,
                    isLoading: state.acting,
                    onPressed: (busy || r.alreadyMember)
                        ? null
                        : () => _accept(r),
                  ),
                  if (r.alreadyMember)
                    Padding(
                      padding: const EdgeInsets.only(top: SmashSpacing.xs),
                      child: SmashLabel(
                        '이미 부원이라 합격시킬 수 없어요.',
                        style: SmashText.caption.copyWith(
                          color: SmashColors.textSecondary,
                        ),
                      ),
                    ),
                  const SizedBox(height: SmashSpacing.sm),
                  SmashButton(
                    label: '불합격 처리',
                    icon: Icons.close,
                    variant: SmashButtonVariant.danger,
                    onPressed: busy ? null : () => _reject(r),
                  ),
                ],
              ),
            ),
          ),
        );
      case ApplicationStatus.rejected:
        return SmashBottomBar(
          child: SmashButton(
            label: '불합격 취소',
            icon: Icons.undo,
            variant: SmashButtonVariant.secondary,
            isLoading: state.acting,
            onPressed: busy ? null : () => _cancelReject(r),
          ),
        );
      case ApplicationStatus.accepted:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(applicationDetailProvider(widget.applicationId));
    _presetOnce(state);
    final r = state.record;

    final Widget body;
    if (state.phase == DetailPhase.gone) {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(SmashSpacing.md),
        children: [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.event_busy_outlined,
              title: '지원서를 찾을 수 없어요',
              message: '지원서가 없어졌을 수 있어요. 목록에서 다시 확인해 주세요.',
              liveRegion: true,
            ),
          ),
        ],
      );
    } else if (r == null) {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(SmashSpacing.md),
        children: [
          if (state.phase == DetailPhase.failed)
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.error_outline,
                title: '지원서를 불러오지 못했어요',
                message: ErrorMessages.of(state.loadError),
                actionLabel: '다시 시도',
                onAction: _n.load,
                liveRegion: true,
              ),
            )
          else
            Semantics(
              container: true,
              label: '지원서를 불러오고 있어요',
              child: const ExcludeSemantics(
                child: SmashSkeletonPulse(
                  child: Column(
                    children: [
                      SmashSkeleton(height: 80),
                      SizedBox(height: SmashSpacing.md),
                      SmashSkeleton(height: 200),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    } else {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(SmashSpacing.md),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          _statusPanel(r),
          const SizedBox(height: SmashSpacing.md),
          _infoPanel(r),
          const SizedBox(height: SmashSpacing.md),
          _answersPanel(r),
          const SizedBox(height: SmashSpacing.md),
          _memoPanel(state, r),
          const SizedBox(height: SmashSpacing.md),
        ],
      );
    }

    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => _memo.text.trim().isNotEmpty,
        changes: _memo,
        busy: state.addingMemo,
        busyMessage: '메모를 저장하는 중이에요. 잠시만 기다려 주세요.',
        message: '쓰던 메모가 사라져요.',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: r == null ? '지원서' : '${r.name} 지원서',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          bottom: r == null ? null : _bottomBar(state, r),
          body: RefreshIndicator(onRefresh: () => _n.refresh(), child: body),
        ),
      ),
    );
  }
}
