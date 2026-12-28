import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../home/provider/auth_provider.dart';
import 'assign_model.dart';
import 'assign_provider.dart';
import 'assign_sheets.dart';
import 'assign_widgets.dart';

/// 갤러리에서 화면의 한 장면을 바로 보여 주려는 값 (앱에서는 쓰지 않는다)
class TransportAssignPreset {
  const TransportAssignPreset({
    this.snack,
    this.openConfirm = false,
    this.openReset = false,
    this.openConflict = false,
  });

  /// 열 때 띄울 스낵바 문구
  final String? snack;

  /// 열자마자 저장 확인 시트를 띄운다
  final bool openConfirm;

  /// 열자마자 전체 초기화 확인창을 띄운다
  final bool openReset;

  /// 열자마자 정산 때문에 막힌 안내창을 띄운다
  final bool openConflict;
}

/// 임원의 호차 배정 화면: 활동 하나의 호차를 "넣을 호차를 고르고, 사람을 눌러 넣고 빼는" 탭 방식으로 정한다.
///
/// - 위에서부터: (경고와 안내), 활동, 남은 사람 수, 호차 카드들, 배정 안 된 사람, 이동 방법을 안 고른 사람, 혼자 이동하는 사람, 전체 초기화.
///   아래에는 넣을 호차와 저장이 항상 붙어 있다
/// - 후보는 함께 이동(TOGETHER)으로 응답한 사람만이다. 서버는 규칙을 강제하지 않아서 이 화면이 전부 막는다
///   (호차당 4명, 한 사람 한 호차, 빈 호차 없음)
/// - 저장은 항상 전체를 보낸다(서버가 전체 교체만 지원). 저장 전에 요약 확인을 거친다
/// - 저장하지 않은 변경이 있으면 나갈 때 확인을 받는다. 서버를 다시 받아도(앱 복귀, 당겨서 새로고침) 변경은 지우지 않는다
class TransportAssignPage extends ConsumerStatefulWidget {
  const TransportAssignPage({
    super.key,
    this.initialActivityId,
    this.initialLabel,
    this.preset,
  });

  /// 이 활동의 호차를 바로 연다 (없으면 오늘 내 조의 활동)
  final int? initialActivityId;

  /// [initialActivityId]가 오늘 활동에 없을 때 보일 이름
  final String? initialLabel;
  final TransportAssignPreset? preset;

  @override
  ConsumerState<TransportAssignPage> createState() =>
      _TransportAssignPageState();
}

class _TransportAssignPageState extends ConsumerState<TransportAssignPage>
    with WidgetsBindingObserver {
  bool _presetShown = false;

  TransportAssignNotifier get _notifier =>
      ref.read(transportAssignProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notifier.load(
        initialActivityId: widget.initialActivityId,
        initialLabel: widget.initialLabel,
      );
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
    if (state == AppLifecycleState.resumed) _notifier.refresh();
  }

  void _toast(String message, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, message, tone: tone);
  }

  // ------------------------------------------------------------ 동작

  void _addPerson(AssignState state, int userId) {
    final target = state.activeGroup + 1;
    final result = _notifier.addPerson(userId);
    switch (result) {
      case AssignAddResult.added:
        break;
      case AssignAddResult.full:
        _toast(
          '$target호차는 이미 $maxPeoplePerGroup명이에요. 다른 호차를 골라 주세요.',
          tone: SmashSnackTone.error,
        );
      case AssignAddResult.duplicate:
        _toast('이미 다른 호차에 있어요.', tone: SmashSnackTone.error);
      case AssignAddResult.noGroup:
        _toast('넣을 호차를 먼저 골라 주세요.', tone: SmashSnackTone.error);
      case AssignAddResult.notCandidate:
        _toast('함께 이동하는 사람만 호차에 넣을 수 있어요.', tone: SmashSnackTone.error);
    }
  }

  Future<void> _selectActivity(AssignState state, int activityId) async {
    if (activityId == state.activityId) return;
    if (state.dirty) {
      final ok = await showSmashConfirm(
        context: context,
        title: '다른 활동으로 바꿀까요?',
        message: '저장하지 않은 배정이 사라져요.',
        confirmLabel: '바꾸기',
        cancelLabel: '계속 배정하기',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await _notifier.selectActivity(activityId);
  }

  AssignSummaryData _summaryOf(AssignState state) => AssignSummaryData(
    groupSizes: [for (final g in state.draft.withoutEmpty().groups) g.length],
    unassignedCount: state.unassigned.length,
    staleCount: state.staleMembers.length,
    replacesExisting: state.server.withoutEmpty().groupCount > 0,
    notifies: state.activity?.isToday ?? false,
  );

  Future<void> _save() async {
    final state = ref.read(transportAssignProvider);
    if (state.blocker != null || state.busy) return;
    final ok = await showAssignConfirmSheet(context, _summaryOf(state));
    if (!ok || !mounted) return;
    final result = await _notifier.save();
    if (!mounted) return;
    switch (result) {
      case AssignSaveResult.saved:
        _toast('호차 배정을 저장했어요.');
      case AssignSaveResult.savedDespiteError:
        _toast('응답이 늦었지만 서버를 다시 확인했어요. 배정이 저장돼 있어요.');
      case AssignSaveResult.conflict:
        await _showConflict();
      case AssignSaveResult.rejected:
        _toast(
          ref.read(transportAssignProvider).lastMessage ??
              ErrorMessages.generic,
          tone: SmashSnackTone.error,
        );
      case AssignSaveResult.notSaved:
        _toast(
          '저장하지 못했어요. 서버의 배정은 그대로예요. 다시 저장해 주세요.',
          tone: SmashSnackTone.error,
        );
      case AssignSaveResult.unverified:
        _toast(
          '저장하지 못했어요. 서버 상태를 확인하지 못했으니 당겨서 새로고침해 주세요.',
          tone: SmashSnackTone.error,
        );
      case AssignSaveResult.ignored:
        break;
    }
  }

  Future<void> _showConflict() async {
    final message =
        ref.read(transportAssignProvider).conflictMessage ??
        '정산이 등록된 호차가 있어서 바꿀 수 없어요.';
    await showSmashAlert(
      context: context,
      title: '정산이 있어서 바꿀 수 없어요',
      message:
          '$message\n\n결제자에게 정산 삭제를 요청한 뒤 다시 저장해 주세요. 지금 정한 배정은 그대로 남아 있어요.',
      okLabel: '확인',
    );
  }

  Future<void> _reset() async {
    final state = ref.read(transportAssignProvider);
    if (state.busy) return;
    final ok = await showSmashConfirm(
      context: context,
      title: '호차 배정을 모두 지울까요?',
      message:
          '되돌릴 수 없어요. 부원 화면의 호차 표시도 사라져요. 부원에게 알림은 가지 않아요.${state.dirty ? '\n저장하지 않은 변경도 함께 사라져요.' : ''}',
      confirmLabel: '모두 지우기',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final result = await _notifier.resetAll();
    if (!mounted) return;
    switch (result) {
      case AssignResetResult.done:
        _toast('호차 배정을 모두 지웠어요.');
      case AssignResetResult.conflict:
        await _showConflict();
      case AssignResetResult.failed:
        _toast(
          ref.read(transportAssignProvider).lastMessage ??
              '호차 배정을 지우지 못했어요. 잠시 후 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
      case AssignResetResult.ignored:
        break;
    }
  }

  void _openPresetOnce(AssignState state) {
    final preset = widget.preset;
    if (_presetShown || preset == null || state.phase != AssignPhase.ready) {
      return;
    }
    if (!(preset.openConfirm || preset.openReset || preset.openConflict)) {
      return;
    }
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (preset.openConfirm) {
        await showAssignConfirmSheet(context, _summaryOf(state));
      } else if (preset.openReset) {
        await _reset();
      } else if (preset.openConflict) {
        await _showConflict();
      }
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _message({
    required IconData icon,
    required String title,
    String? message,
    String? actionLabel,
    VoidCallback? onAction,
  }) => SmashPanel(
    child: SmashStateMessage(
      icon: icon,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      liveRegion: true,
    ),
  );

  Widget _skeleton() => Semantics(
    container: true,
    label: '호차 배정을 불러오고 있어요',
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 120),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 120),
          ],
        ),
      ),
    ),
  );

  AssignPersonView _view(AssignState state, int userId, int? myId) {
    final p = state.known[userId];
    final status = state.statusOf(userId);
    return AssignPersonView(
      userId: userId,
      // 서버는 탈퇴한 사람의 이름을 따로 바꿔 둔다: 화면에서는 용어 사전의 "부원"으로 부른다
      name: status == AssignMemberStatus.withdrawn
          ? '탈퇴한 부원'
          : (p?.shownName ?? '알 수 없는 사람'),
      tail: state.tailOf(userId),
      isMe: myId != null && userId == myId,
      status: status,
    );
  }

  List<Widget> _body(AssignState state, int? myId) {
    switch (state.phase) {
      case AssignPhase.loading:
        return [_skeleton()];
      case AssignPhase.noActivity:
        return [
          _message(
            icon: Icons.event_busy_outlined,
            title: '오늘은 활동이 없어요',
            message: '호차는 활동이 있는 날에 배정할 수 있어요.',
            actionLabel: '다시 확인',
            onAction: () => _notifier.retry(),
          ),
        ];
      case AssignPhase.failed:
        return [
          _message(
            icon: Icons.error_outline,
            title: '호차 배정을 불러오지 못했어요',
            message: ErrorMessages.of(state.loadError),
            actionLabel: '다시 시도',
            onAction: () =>
                _notifier.retry(initialActivityId: widget.initialActivityId),
          ),
        ];
      case AssignPhase.gone:
        return [
          _message(
            icon: Icons.event_busy_outlined,
            title: '활동을 찾을 수 없어요',
            message: '활동이 바뀌었거나 없어졌을 수 있어요. 운영 메뉴에서 다시 열어 주세요.',
            actionLabel: '돌아가기',
            onAction: () => Navigator.of(context).maybePop(),
          ),
        ];
      case AssignPhase.ready:
        return _ready(state, myId);
    }
  }

  List<Widget> _ready(AssignState state, int? myId) {
    const gap = SizedBox(height: SmashSpacing.md);
    final draft = state.draft;
    final candidates = state.pool.candidates;
    final unassigned = state.unassigned;
    final stale = state.staleMembers;
    final enabled = !state.busy;
    final target = state.activeGroup + 1;

    return [
      if (state.conflict) ...[
        SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          title: '정산이 있어서 바꿀 수 없어요',
          message:
              '${state.conflictMessage ?? '정산이 등록된 호차가 있어서 바꿀 수 없어요.'}\n결제자에게 정산 삭제를 요청한 뒤 다시 저장해 주세요. 지금 정한 배정은 그대로 남아 있어요.',
        ),
        gap,
      ],
      if (state.serverChanged) ...[
        SmashInlineNotice(
          tone: SmashNoticeTone.info,
          title: '다른 곳에서 배정이 바뀌었어요',
          message: '저장하면 지금 화면의 배정으로 바뀌어요. 서버의 배정을 보려면 아래 버튼을 눌러 주세요.',
          actionLabel: '서버 배정으로 바꾸기',
          onAction: _notifier.adoptServer,
        ),
        gap,
      ],
      if (stale.isNotEmpty) ...[
        SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          title: '호차에 응답이 바뀐 사람이 있어요',
          message:
              '불참이나 혼자 이동으로 바꿨거나 탈퇴한 사람 ${stale.length}명이 호차에 있어요. 빼는 것을 권해요. 그대로 저장할 수도 있어요.',
        ),
        gap,
      ],
      AssignActivityHeader(
        activities: state.activities,
        selectedId: state.activityId,
        enabled: enabled,
        onSelect: (id) => _selectActivity(state, id),
      ),
      gap,
      if (state.activity?.isToday ?? false) ...[
        const SmashInlineNotice(message: assignNotifiesText),
        gap,
      ],
      AssignSummary(
        total: candidates.length,
        assigned: candidates.where((p) => draft.contains(p.userId)).length,
        remaining: unassigned.length,
      ),
      gap,
      SmashSectionHeader(title: '호차 ${draft.groupCount}개'),
      for (var i = 0; i < draft.groupCount; i++) ...[
        AssignGroupCard(
          number: i + 1,
          active: i == state.activeGroup,
          enabled: enabled,
          members: [for (final id in draft.groups[i]) _view(state, id, myId)],
          onSelect: () => _notifier.selectGroup(i),
          onRemoveMember: _notifier.removePerson,
          onDelete: draft.groups[i].isEmpty && draft.groupCount > 1
              ? () => _notifier.removeGroup(i)
              : null,
        ),
        const SizedBox(height: SmashSpacing.sm),
      ],
      SmashButton(
        label: '호차 추가',
        icon: Icons.add,
        variant: SmashButtonVariant.secondary,
        size: SmashButtonSize.medium,
        onPressed: enabled ? _notifier.addGroup : null,
      ),
      gap,
      SmashSectionHeader(title: '배정 안 된 사람 ${unassigned.length}명'),
      if (candidates.isEmpty)
        _message(
          icon: Icons.groups_outlined,
          title: '함께 이동하는 사람이 없어요',
          message: '응답한 사람 중 이동 방법을 "함께 이동"으로 고른 사람이 호차에 들어가요.',
        )
      else if (unassigned.isEmpty)
        SmashPanel(
          variant: SmashPanelVariant.tinted,
          child: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: SmashColors.brand),
              const SizedBox(width: SmashSpacing.sm),
              Expanded(
                child: SmashLabel(
                  '모두 배정했어요. 저장하면 호차가 정해져요.',
                  style: SmashText.bodyStrong,
                ),
              ),
            ],
          ),
        )
      else ...[
        SmashLabel(
          '사람을 누르면 $target호차에 들어가요. 호차 카드를 눌러 넣을 호차를 바꿔요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.sm),
        AssignPersonGrid(
          children: [
            for (final p in unassigned)
              AssignPersonTile(
                person: _view(state, p.userId, myId),
                targetNumber: target,
                onPressed: enabled ? () => _addPerson(state, p.userId) : null,
              ),
          ],
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '남은 사람 순서대로 채우기',
          icon: Icons.playlist_add,
          variant: SmashButtonVariant.secondary,
          size: SmashButtonSize.medium,
          onPressed: enabled ? _notifier.fillRemaining : null,
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          '앞 호차의 빈 자리부터 채우고, 모자라면 새 호차를 만들어요. 채운 뒤에도 사람을 눌러 바꿀 수 있어요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ],
      if (state.pool.undecided.isNotEmpty) ...[
        gap,
        SmashSectionHeader(
          title: '이동 방법을 아직 고르지 않았어요 ${state.pool.undecided.length}명',
        ),
        SmashPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: SmashSpacing.md,
                runSpacing: SmashSpacing.xs,
                children: [
                  for (final p in state.pool.undecided)
                    SmashLabel(
                      state.tailOf(p.userId) == null
                          ? p.shownName
                          : '${p.shownName} (끝 ${state.tailOf(p.userId)})',
                      style: SmashText.body,
                    ),
                ],
              ),
              const SizedBox(height: SmashSpacing.xs),
              SmashLabel(
                '"함께 이동"을 고르면 이 목록에서 호차에 넣을 수 있어요. 아래로 당겨서 새로고침해 주세요.',
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
      if (state.pool.alone.isNotEmpty) ...[
        gap,
        SmashPanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.directions_walk,
                size: 22,
                color: SmashColors.textSecondary,
              ),
              const SizedBox(width: SmashSpacing.sm),
              Expanded(
                child: SmashLabel(
                  '혼자 이동하는 사람 ${state.pool.alone.length}명은 호차에 넣지 않아요. '
                  '${state.pool.alone.map((p) => p.shownName).join(', ')}',
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      if (state.server.withoutEmpty().groupCount > 0) ...[
        gap,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SmashButton(
            label: '호차 배정 전체 초기화',
            icon: Icons.restart_alt,
            variant: SmashButtonVariant.danger,
            size: SmashButtonSize.medium,
            onPressed: enabled ? _reset : null,
          ),
        ),
      ],
    ];
  }

  Widget? _bottom(AssignState state) {
    if (state.phase != AssignPhase.ready) return null;
    final blocker = state.blocker;
    final target = state.activeGroup + 1;
    final inTarget = state.activeGroup < state.draft.groupCount
        ? state.draft.groups[state.activeGroup].length
        : 0;
    final targetFull = inTarget >= maxPeoplePerGroup;
    // 글자가 아주 크면 막대가 화면을 다 차지하지 않게 "넣을 호차" 줄은 접는다 (카드의 선택 표시와 위쪽 남은 사람 수가 같은 것을 알린다)
    final compact = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.5;
    return SmashBottomBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            Semantics(
              container: true,
              liveRegion: true,
              child: Wrap(
                spacing: SmashSpacing.md,
                runSpacing: 2,
                children: [
                  SmashLabel(
                    targetFull
                        ? '$target호차는 가득 찼어요'
                        : '넣을 호차 $target호차 ($inTarget/$maxPeoplePerGroup명)',
                    style: SmashText.tabular(SmashText.bodyStrong),
                  ),
                  SmashLabel(
                    '남은 사람 ${state.unassigned.length}명',
                    style: SmashText.tabular(
                      SmashText.body.copyWith(color: SmashColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          if (blocker != null) ...[
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.info_outline,
                    size: 16,
                    color: SmashColors.textSecondary,
                  ),
                ),
                const SizedBox(width: SmashSpacing.xs),
                Expanded(
                  child: SmashLabel(
                    assignBlockerText(blocker),
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '저장하기',
            isLoading: state.saving,
            onPressed: blocker == null && !state.busy ? _save : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transportAssignProvider);
    final myId = ref.watch(authProvider.select((s) => s.user?.id));
    _openPresetOnce(state);

    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => ref.read(transportAssignProvider).dirty,
        busy: state.busy,
        busyMessage: state.saving
            ? '배정을 저장하는 중이에요. 잠시만 기다려 주세요.'
            : '호차 배정을 지우는 중이에요. 잠시만 기다려 주세요.',
        message: '저장하지 않은 배정이 사라져요.',
        stayLabel: '계속 배정하기',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: '호차 배정',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          bottom: _bottom(state),
          body: RefreshIndicator(
            onRefresh: _notifier.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                SmashSpacing.md,
                SmashSpacing.md,
                SmashSpacing.md,
                SmashSpacing.lg,
              ),
              children: _body(state, myId),
            ),
          ),
        ),
      ),
    );
  }
}
