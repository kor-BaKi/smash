import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../members/member_detail_page.dart';
import '../semester_admin/semester_admin_page.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'group_models.dart';
import 'groups_page.dart';
import 'roster_page.dart';
import 'semester_confirm_bar.dart';
import 'semester_models.dart';
import 'semester_provider.dart';
import 'semester_sheets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class SemesterPreset {
  const SemesterPreset({
    this.openReset = false,
    this.resetText = '',
    this.resetSubmitOnOpen = false,
    this.openConfirm,
    this.openChangeFor,
    this.openManualFor,
    this.openUnsubmitted = false,
    this.search = '',
    this.snack,
    this.showScheduleHint = false,
  });

  final bool openReset;
  final String resetText;
  final bool resetSubmitOnOpen;

  /// 'confirm' 또는 'confirmChecked': 열자마자 확정 확인 시트를 연다
  final String? openConfirm;

  /// 미리보기에서 이 부원의 조 바꾸기 시트를 연다
  final int? openChangeFor;

  /// 이 부원의 조 정하기 시트를 연다 (미리보기의 배정 못 한 부원, 또는 완료 화면)
  final int? openManualFor;

  /// 열자마자 미제출 부원 시트를 연다
  final bool openUnsubmitted;
  final String search;
  final String? snack;

  /// 초기화가 성공한 직후처럼 "학기 일정도 등록했나요?" 안내를 처음부터 보인다
  final bool showScheduleHint;
}

/// 운영 메뉴 "새 학기 조 편성": 새 학기를 시작하며 지난 학기를 정리하고, 가능 요일을 받은 뒤 조를 자동으로 나눈다.
///
/// 한 페이지에 세 단계가 순서대로 있다.
/// 1. 지난 학기 정리: 새 학기 시작하기 시트(서버 영향 요약, "초기화" 입력). 되돌릴 수 없다
/// 2. 가능 요일 받기: 설명뿐이다 (제출 현황을 알려 주는 서버 API가 없어서 숫자를 보이지 않는다)
/// 3. 자동 배정: 미리보기(서버는 저장하지 않음) → 부원별로 조 바꾸기 → 확정(되돌릴 수 없음). 확정 뒤에는 조가 없는 부원을 직접 정한다
///
/// 미리보기에서 바꾼 것이 있는데 나가려 하면 확인을 받는다. 쓰기가 끝나면 항상 부원과 조를 서버에서 다시 받는다
class SemesterPage extends ConsumerStatefulWidget {
  const SemesterPage({super.key, this.preset});

  final SemesterPreset? preset;

  @override
  ConsumerState<SemesterPage> createState() => _SemesterPageState();
}

class _SemesterPageState extends ConsumerState<SemesterPage> {
  late final TextEditingController _search = TextEditingController(
    text: widget.preset?.search,
  );
  int? _filterGroupId;
  bool _presetShown = false;

  /// 초기화가 성공한 직후 한 번 보이는 "학기 일정도 등록했나요?" 안내. 화면 안에만 두고 저장하지 않는다
  late bool _scheduleHint = widget.preset?.showScheduleHint ?? false;

  SemesterNotifier get _n => ref.read(semesterProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(membersProvider.notifier).load();
      _n.loadStatus();
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  // ------------------------------------------------------------ 동작

  Future<void> _startReset() async {
    final p = widget.preset;
    final done = await showSemesterResetSheet(
      context,
      initialText: p?.resetText ?? '',
      submitOnOpen: p?.resetSubmitOnOpen ?? false,
    );
    if (!done) return;
    _toast('지난 학기를 정리했어요.');
    if (mounted) setState(() => _scheduleHint = true);
  }

  Future<void> _confirm({bool checked = false}) async {
    final state = ref.read(semesterProvider);
    if (state.preview == null || state.confirmTotal == 0) return;
    final ok = await showConfirmAssignmentSheet(
      context,
      count: state.confirmTotal,
      initialChecked: checked,
    );
    if (!ok || !mounted) return;
    final outcome = await _n.confirm();
    if (!mounted) return;
    if (!outcome.ok) {
      _toast(
        GroupMessages.forConfirm(outcome.error!),
        tone: SmashSnackTone.error,
      );
    } else if (outcome.directFailed > 0) {
      _toast(
        GroupMessages.forManualAssign(outcome.directKind!),
        tone: SmashSnackTone.error,
      );
    } else {
      _toast('${outcome.savedCount}명의 조가 정해졌어요.');
    }
  }

  Future<void> _loadPreview() async {
    await _n.loadPreview();
    if (!mounted) return;
    if (ref.read(semesterProvider).previewPhase == LoadPhase.failed) {
      _toast(GroupMessages.previewFailed, tone: SmashSnackTone.error);
    }
  }

  Future<void> _openRoster() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const GroupRosterPage(source: RosterSource.preview),
      ),
    );
  }

  List<GroupPickOption> _previewOptions(PreviewAssignment a) {
    final dist = {
      for (final d in ref.read(semesterProvider).distribution) d.groupId: d,
    };
    return [
      for (final id in a.availableGroupIds)
        if (dist[id] != null)
          GroupPickOption(
            groupId: id,
            label: dist[id]!.label,
            count: dist[id]!.count,
          ),
    ];
  }

  Future<void> _changeGroup(PreviewAssignment a) async {
    final state = ref.read(semesterProvider);
    final picked = await showGroupPickSheet(
      context,
      title: '${a.shownName}님의 조 바꾸기',
      options: _previewOptions(a),
      currentGroupId: state.currentGroupOf(a),
    );
    if (picked != null) _n.changeGroup(a.userId, picked);
  }

  /// 조가 없는 부원의 조를 정한다. 확정 전에는 앱에만 담아 두고(확정할 때 저장), 확정 뒤에는 바로 저장한다.
  /// 이미 정한 부원이면 지금 조가 표시되고 "정한 조 취소"로 선택을 지울 수 있다
  Future<void> _manualAssign(PreviewUnassigned u) async {
    final view = buildGroupsView(ref.read(membersProvider));
    final state = ref.read(semesterProvider);
    final confirmed = state.confirmed;
    final chosen = state.direct
        .where((d) => d.userId == u.userId)
        .map((d) => d.groupId)
        .firstOrNull;
    // 미리보기 중에는 배정 예정인 부원까지 센 조별 인원 (조별 인원 막대와 같은 값)
    final planned = state.preview == null || confirmed
        ? const <int, int>{}
        : {for (final d in state.distribution) d.groupId: d.count};
    final picked = await showGroupPickSheet(
      context,
      title: '${u.shownName}님의 조 정하기',
      options: [
        for (final g in view.groups)
          GroupPickOption(
            groupId: g.group.id,
            label: g.group.label,
            count: planned[g.group.id] ?? g.count,
          ),
      ],
      currentGroupId: chosen,
      emptyMessage: '조를 먼저 만들어 주세요.',
      notice: confirmed
          ? GroupMessages.manualSavedNow
          : GroupMessages.manualSavedBeforeConfirm,
      clearLabel: chosen != null && !confirmed ? '정한 조 취소' : null,
    );
    if (picked == null || !mounted) return;
    if (!confirmed) {
      if (picked == groupPickCleared) {
        _n.clearDirect(u.userId);
      } else {
        _n.chooseDirect(u.userId, picked);
      }
      return;
    }
    final error = await _n.manualAssign(u.userId, picked);
    if (!mounted) return;
    if (error == null) {
      _toast('${u.shownName}님의 조를 정했어요.');
    } else {
      _toast(GroupMessages.forManualAssign(error), tone: SmashSnackTone.error);
    }
  }

  void _presetOnce(SemesterState state) {
    final p = widget.preset;
    if (_presetShown || p == null) return;
    if (p.openReset) {
      _presetShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startReset();
      });
      return;
    }
    final preview = state.preview;
    if (p.openUnsubmitted && state.status != null) {
      _presetShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openUnsubmitted(state.status!);
      });
      return;
    }
    if (p.openConfirm != null && preview != null && !state.confirmed) {
      _presetShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _confirm(checked: p.openConfirm == 'confirmChecked');
      });
    } else if (p.openChangeFor != null && preview != null) {
      final a = preview.assignments
          .where((x) => x.userId == p.openChangeFor)
          .firstOrNull;
      if (a != null) {
        _presetShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _changeGroup(a);
        });
      }
    } else if (p.openManualFor != null && preview != null) {
      final u =
          (state.confirmed
                  ? state.leftover
                  : [
                      ...state.unassignedNow,
                      for (final d in state.direct)
                        PreviewUnassigned(
                          userId: d.userId,
                          name: d.name,
                          distinctName: d.distinctName,
                          reason: 'NO_AVAILABILITY',
                        ),
                    ])
              .where((x) => x.userId == p.openManualFor)
              .firstOrNull;
      if (u != null) {
        _presetShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _manualAssign(u);
        });
      }
    }
  }

  // ------------------------------------------------------------ 화면 조각

  Widget _heading(String text) => Semantics(
    header: true,
    child: SmashLabel(text, style: SmashText.heading),
  );

  Widget _caption(String text) => SmashLabel(
    text,
    style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
  );

  Widget _step(String title, List<Widget> children) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(title),
        const SizedBox(height: SmashSpacing.sm),
        ...children,
      ],
    ),
  );

  Widget _resetResult(ResetResult r) {
    final lines = <String>[
      '조가 풀린 부원 ${r.releasedCount}명',
      if (r.availabilityDeletedCount != null)
        '지운 가능 요일 ${r.availabilityDeletedCount}건',
      if (r.leaderClearedCount != null) '비운 조장 자리 ${r.leaderClearedCount}개',
      if (r.viceLeaderClearedCount != null)
        '비운 부조장 자리 ${r.viceLeaderClearedCount}개',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: SmashSpacing.sm),
      child: SmashInlineNotice(title: '방금 정리했어요', message: lines.join('\n')),
    );
  }

  /// 초기화 직후 한 번: 학기 일정 등록을 잊지 않게 알린다. "학기 일정 보기"는 학기 일정 화면으로 가고, "나중에"는 닫는다
  Widget _scheduleHintCard() => SmashPanel(
    variant: SmashPanelVariant.tinted,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('학기 일정도 등록했나요?'),
        const SizedBox(height: SmashSpacing.xs),
        _caption('학기 일정을 등록하면 그 기간에만 활동 투표가 올라와요.'),
        const SizedBox(height: SmashSpacing.md),
        SmashButton(
          label: '학기 일정 보기',
          size: SmashButtonSize.medium,
          onPressed: () {
            setState(() => _scheduleHint = false);
            Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const SemesterAdminPage()),
            );
          },
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashButton(
          label: '나중에',
          variant: SmashButtonVariant.text,
          size: SmashButtonSize.medium,
          onPressed: () => setState(() => _scheduleHint = false),
        ),
      ],
    ),
  );

  Widget _step1(SemesterState state) => _step('1. 지난 학기 정리', [
    _caption('새 학기를 시작할 때 한 번만 해요. 지난 학기의 조 배정, 가능 요일, 조장과 부조장 자리가 지워져요.'),
    const SizedBox(height: SmashSpacing.sm),
    SmashButton(
      label: '새 학기 시작하기',
      icon: Icons.restart_alt,
      variant: SmashButtonVariant.secondary,
      size: SmashButtonSize.medium,
      onPressed: state.resetting ? null : _startReset,
    ),
    if (state.lastReset != null) _resetResult(state.lastReset!),
  ]);

  /// 가능 요일 제출 현황 (맨 위 카드): 제출 N명, 미제출 M명, 대상 T명. 미제출이 있으면 목록 시트로 가는 단추가 있다.
  /// 받지 못해도(서버 미배포 404, 권한 403, 네트워크) 작은 오류와 "다시 시도"만 보이고 아래 기능은 그대로 쓴다
  Widget _statusCard(SemesterState state) {
    final status = state.status;
    final Widget body;
    if (state.statusPhase == LoadPhase.failed) {
      body = SmashInlineNotice(
        message: GroupMessages.statusFailed,
        tone: SmashNoticeTone.warning,
        actionLabel: '다시 시도',
        onAction: _n.loadStatus,
      );
    } else if (status == null) {
      body = Semantics(
        container: true,
        label: '가능 요일 제출 현황을 불러오고 있어요',
        child: const ExcludeSemantics(
          child: SmashSkeletonPulse(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashSkeleton(height: 22, width: 200),
                SizedBox(height: SmashSpacing.xs),
                SmashSkeleton(height: 16, width: 100),
              ],
            ),
          ),
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: SmashLabel(
              '제출 ${status.submittedCount}명 · 미제출 ${status.notSubmittedCount}명',
              style: SmashText.tabular(SmashText.bodyStrong),
            ),
          ),
          const SizedBox(height: SmashSpacing.xs),
          _caption('대상 ${status.targetCount}명'),
          if (status.notSubmittedCount > 0) ...[
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '미제출 부원 보기',
              icon: Icons.people_outline,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              onPressed: () => _openUnsubmitted(status),
            ),
          ] else if (status.targetCount > 0) ...[
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(GroupMessages.allSubmitted, style: SmashText.body),
          ],
        ],
      );
    }
    return _step('가능 요일 제출 현황', [body]);
  }

  Future<void> _openUnsubmitted(AvailabilityStatus status) async {
    final id = await showUnsubmittedSheet(
      context,
      members: status.notSubmitted,
    );
    if (id == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => MemberDetailPage(memberId: id)),
    );
    if (!mounted) return;
    ref.read(membersProvider.notifier).refresh();
    _n.loadStatus(silent: true);
  }

  Widget _step2() => _step('2. 가능 요일 받기', [
    SmashLabel(
      '새 학기를 시작하면 부원이 가능 요일을 다시 내야 해요. 부원은 앱 홈의 안내 카드에서 낼 수 있어요. 아직 내지 않은 부원은 자동 배정에서 제외돼요.',
      style: SmashText.body,
    ),
  ]);

  Widget _errorBanner(SemesterState state) {
    final kind = state.confirmError;
    if (kind == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashInlineNotice(
        message: GroupMessages.forConfirm(kind),
        tone: SmashNoticeTone.danger,
        actionLabel: '미리보기 다시 만들기',
        onAction: _loadPreview,
      ),
    );
  }

  Widget _step3Header(SemesterState state, MembersState members) {
    final children = <Widget>[];
    if (members.phase == MembersPhase.loading) {
      children.add(const SmashSkeletonPulse(child: SmashSkeleton(height: 48)));
    } else if (members.phase == MembersPhase.failed) {
      children.add(
        SmashStateMessage(
          icon: Icons.error_outline,
          title: '조 정보를 불러오지 못했어요',
          message: ErrorMessages.of(members.loadError),
          actionLabel: '다시 시도',
          onAction: ref.read(membersProvider.notifier).load,
          liveRegion: true,
        ),
      );
    } else if (members.groups.isEmpty) {
      children.addAll([
        SmashLabel('조를 먼저 만들어 주세요', style: SmashText.bodyStrong),
        const SizedBox(height: SmashSpacing.xs),
        _caption('자동 배정은 만들어 둔 조로 나눠요.'),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '조 관리 열기',
          icon: Icons.groups_outlined,
          variant: SmashButtonVariant.secondary,
          size: SmashButtonSize.medium,
          onPressed: _openGroups,
        ),
      ]);
    } else if (state.confirmed) {
      children.addAll(_completion(state));
    } else {
      switch (state.previewPhase) {
        case LoadPhase.idle:
          children.addAll([
            _caption('아직 저장되지 않아요. 확정해야 저장돼요.'),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '미리보기 만들기',
              icon: Icons.auto_awesome_outlined,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              onPressed: _loadPreview,
            ),
          ]);
        case LoadPhase.loading:
          children.add(
            Semantics(
              container: true,
              label: '미리보기를 만들고 있어요',
              child: const ExcludeSemantics(
                child: SmashSkeletonPulse(child: SmashSkeleton(height: 72)),
              ),
            ),
          );
        case LoadPhase.failed:
          children.add(
            SmashStateMessage(
              icon: Icons.error_outline,
              title: GroupMessages.previewFailed,
              message: '잠시 뒤 다시 시도해 주세요.',
              actionLabel: '다시 시도',
              onAction: _loadPreview,
              liveRegion: true,
            ),
          );
        case LoadPhase.ready:
          children.addAll([
            _errorBanner(state),
            _caption('아직 저장되지 않아요. 아래에서 조를 바꾸고 맨 아래 단추로 확정해야 저장돼요.'),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '미리보기 다시 만들기',
              icon: Icons.refresh,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              isLoading: false,
              onPressed: state.confirming ? null : _loadPreview,
            ),
          ]);
      }
    }
    return _step('3. 자동 배정', children);
  }

  Future<void> _openGroups() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const GroupsPage()));
    if (mounted) ref.read(membersProvider.notifier).refresh();
  }

  List<Widget> _completion(SemesterState state) {
    return [
      Semantics(
        liveRegion: true,
        child: SmashLabel(
          '${state.confirmedCount}명의 조가 정해졌어요.',
          style: SmashText.bodyStrong,
        ),
      ),
      if (state.confirmedDirect > 0)
        Padding(
          padding: const EdgeInsets.only(top: SmashSpacing.xs),
          child: _caption(
            '자동 배정 ${state.confirmedAuto}명 · 직접 정함 ${state.confirmedDirect}명',
          ),
        ),
      if (state.saveFailedCount > 0)
        Padding(
          padding: const EdgeInsets.only(top: SmashSpacing.sm),
          child: SmashInlineNotice(
            title: GroupMessages.directPartial(state.saveFailedCount),
            message: GroupMessages.forManualAssign(state.saveFailKind!),
            tone: SmashNoticeTone.danger,
          ),
        ),
      const SizedBox(height: SmashSpacing.sm),
      SmashButton(
        label: '조 관리 열기',
        icon: Icons.groups_outlined,
        size: SmashButtonSize.medium,
        onPressed: _openGroups,
      ),
      const SizedBox(height: SmashSpacing.sm),
      SmashButton(
        label: '다시 미리보기',
        icon: Icons.refresh,
        variant: SmashButtonVariant.secondary,
        size: SmashButtonSize.medium,
        onPressed: _loadPreview,
      ),
    ];
  }

  Widget _leftoverPanel(SemesterState state) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('조가 없는 부원 ${state.leftover.length}명'),
        const SizedBox(height: SmashSpacing.xs),
        _caption('가능 요일을 내지 않아 자동 배정이 안 된 부원이에요. 직접 조를 정할 수 있어요.'),
        const SizedBox(height: SmashSpacing.sm),
        _manualErrorNotice(state),
        for (final u in state.leftover) _unassignedRow(state, u),
      ],
    ),
  );

  // ------------------------------------------------------------ 미리보기

  Widget _previewSummary(SemesterState state) {
    final p = state.preview!;
    final dist = state.distribution;
    final counts = [for (final d in dist) d.count];
    final min = counts.isEmpty ? 0 : counts.reduce((a, b) => a < b ? a : b);
    final max = counts.isEmpty ? 0 : counts.reduce((a, b) => a > b ? a : b);
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: SmashLabel(
              [
                '대상 ${p.targetCount}명',
                '배정 ${p.assignments.length}명',
                if (state.direct.isNotEmpty) '직접 정함 ${state.direct.length}명',
                '배정 못 함 ${state.unassignedNow.length}명',
              ].join(' · '),
              style: SmashText.bodyStrong,
            ),
          ),
          if (state.confirmTotal == 0)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.sm),
              child: const SmashInlineNotice(
                message: '배정할 부원이 없어요. 아래에서 조를 직접 정할 수 있어요.',
              ),
            ),
          if (state.changedCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.xs),
              child: _caption('내가 바꾼 조 ${state.changedCount}명'),
            ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: '표로 보기',
            icon: Icons.table_chart_outlined,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: _openRoster,
          ),
          const SizedBox(height: SmashSpacing.md),
          _heading('조별 인원'),
          const SizedBox(height: SmashSpacing.sm),
          for (final d in dist) _bar(d, max),
          if (dist.isNotEmpty) ...[
            const SizedBox(height: SmashSpacing.xs),
            _caption('가장 적은 조 $min명 · 가장 많은 조 $max명'),
          ],
        ],
      ),
    );
  }

  Widget _bar(PreviewDistribution d, int max) {
    final fraction = max == 0 ? 0.0 : d.count / max;
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.xs),
      child: Semantics(
        container: true,
        label: '${d.label}, ${d.count}명',
        child: ExcludeSemantics(
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: SmashLabel(d.label, style: SmashText.caption),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 12,
                      width: c.maxWidth * fraction,
                      decoration: BoxDecoration(
                        color: SmashColors.brandTint,
                        borderRadius: BorderRadius.circular(SmashRadius.full),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: SmashSpacing.sm),
              SizedBox(
                width: 40,
                child: SmashLabel(
                  '${d.count}명',
                  style: SmashText.tabular(SmashText.caption),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterBar(SemesterState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashTextField(
          label: '이름으로 검색',
          hint: '예: 김서연',
          controller: _search,
          prefix: const Icon(Icons.search),
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
        ),
        if (state.preview!.assignments.isNotEmpty) ...[
          const SizedBox(height: SmashSpacing.sm),
          SmashChipRow<int?>(
            semanticLabel: '조 골라 보기',
            selected: _filterGroupId,
            onChanged: (id) => setState(() => _filterGroupId = id),
            options: [
              const SmashChipOption(value: null, label: '전체'),
              for (final d in state.distribution)
                SmashChipOption(value: d.groupId, label: d.label),
            ],
          ),
        ],
      ],
    );
  }

  bool _matches(String name) {
    final q = _search.text.trim();
    return q.isEmpty || name.contains(q);
  }

  /// 검색어는 배정 목록, 직접 정한 부원, 배정 못 한 부원에 모두 걸린다. 조 칩은 배정 목록에만 걸린다
  List<PreviewAssignment> _visible(SemesterState state) {
    final list = [
      for (final a in state.preview!.assignments)
        if (_matches(a.shownName) &&
            (_filterGroupId == null ||
                state.currentGroupOf(a) == _filterGroupId))
          a,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  List<DirectAssignment> _visibleDirect(SemesterState state) => [
    for (final d in state.direct)
      if (_matches(d.shownName)) d,
  ];

  List<PreviewUnassigned> _visibleUnassigned(SemesterState state) => [
    for (final u in state.unassignedNow)
      if (_matches(u.shownName)) u,
  ];

  Widget _assignmentRow(SemesterState state, PreviewAssignment a) {
    final labels = {for (final d in state.distribution) d.groupId: d.label};
    final now = state.currentGroupOf(a);
    final changed = now != a.assignedGroupId;
    final groupLabel = labels[now] ?? '조 $now';
    final canChange = a.availableGroupIds.length > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.md,
          SmashSpacing.xs,
          SmashSpacing.xs,
          SmashSpacing.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: '${a.shownName}, $groupLabel${changed ? ', 바꿈' : ''}',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SmashLabel(a.shownName, style: SmashText.bodyStrong),
                      const SizedBox(height: SmashSpacing.xs),
                      Wrap(
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _pill(
                            Icons.groups_outlined,
                            groupLabel,
                            SmashBadgeTone.neutral,
                          ),
                          if (changed)
                            _pill(
                              Icons.edit_outlined,
                              '바꿨어요',
                              SmashBadgeTone.info,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Tooltip(
              message: canChange
                  ? '${a.shownName}님의 조 바꾸기'
                  : '${a.shownName}님은 가능한 조가 하나뿐이에요',
              child: SmashIconButton(
                icon: Icons.swap_horiz,
                semanticLabel: '${a.shownName}님의 조 바꾸기',
                onPressed: state.confirming ? null : () => _changeGroup(a),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label, SmashBadgeTone tone) {
    final (background, foreground) = SmashBadge.colorsFor(tone);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SmashRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: SmashLabel(
                label,
                style: SmashText.caption.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _unassignedRow(SemesterState state, PreviewUnassigned u) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label: '${u.shownName}, ${u.reasonText}',
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SmashLabel(u.shownName, style: SmashText.bodyStrong),
                  _caption(u.reasonText),
                ],
              ),
            ),
          ),
        ),
        SmashButton(
          label: '조 정하기',
          size: SmashButtonSize.medium,
          variant: SmashButtonVariant.secondary,
          expanded: false,
          isLoading: state.manualBusy.contains(u.userId),
          onPressed: state.manualBusy.contains(u.userId) || state.confirming
              ? null
              : () => _manualAssign(u),
        ),
      ],
    ),
  );

  Widget _manualErrorNotice(SemesterState state) {
    final kind = state.manualError;
    if (kind == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashInlineNotice(
        message: GroupMessages.forManualAssign(kind),
        tone: SmashNoticeTone.danger,
      ),
    );
  }

  Widget _unassignedPanel(SemesterState state, List<PreviewUnassigned> shown) =>
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading('배정 못 한 부원 ${state.unassignedNow.length}명'),
            const SizedBox(height: SmashSpacing.xs),
            _caption('가능 요일을 내지 않아 자동 배정이 안 된 부원이에요. 조 정하기는 확정할 때 저장돼요.'),
            const SizedBox(height: SmashSpacing.sm),
            _manualErrorNotice(state),
            for (final u in shown) _unassignedRow(state, u),
          ],
        ),
      );

  Widget _directPanel(SemesterState state, List<DirectAssignment> shown) {
    final labels = {for (final d in state.distribution) d.groupId: d.label};
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading('직접 정한 부원 ${state.direct.length}명'),
          const SizedBox(height: SmashSpacing.xs),
          _caption('확정할 때 저장돼요. 정한 조는 바꾸거나 취소할 수 있어요.'),
          const SizedBox(height: SmashSpacing.sm),
          for (final d in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      label:
                          '${d.shownName}, ${labels[d.groupId] ?? '조 ${d.groupId}'}, 직접 정함, 배정 예정',
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SmashLabel(
                              d.shownName,
                              style: SmashText.bodyStrong,
                            ),
                            _caption(labels[d.groupId] ?? '조 ${d.groupId}'),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SmashButton(
                    label: '조 바꾸기',
                    size: SmashButtonSize.medium,
                    variant: SmashButtonVariant.secondary,
                    expanded: false,
                    onPressed: state.confirming
                        ? null
                        : () => _manualAssign(
                            PreviewUnassigned(
                              userId: d.userId,
                              name: d.name,
                              distinctName: d.distinctName,
                              reason: 'NO_AVAILABILITY',
                            ),
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 화면 아래에 떠 있는 확정 바. 자동 배정과 직접 정한 부원을 합쳐 1명 이상일 때만 있다.
  /// 키보드가 올라와 있으면(검색 중) 숨긴다: 작은 화면에서 입력창과 목록을 가리지 않게 한다
  Widget? _bottomBar(SemesterState state, {required bool keyboardUp}) {
    final p = state.preview;
    if (keyboardUp ||
        state.previewPhase != LoadPhase.ready ||
        p == null ||
        state.confirmed ||
        state.confirmTotal == 0) {
      return null;
    }
    return SemesterConfirmBar(
      label: '${state.confirmTotal}명 배정 확정하기',
      isLoading: state.confirming,
      onPressed: state.confirming ? null : _confirm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(semesterProvider);
    final members = ref.watch(membersProvider);
    _presetOnce(state);
    final ready =
        state.previewPhase == LoadPhase.ready &&
        state.preview != null &&
        !state.confirmed &&
        members.phase == MembersPhase.ready &&
        members.groups.isNotEmpty;
    final visible = ready && state.preview!.assignments.isNotEmpty
        ? _visible(state)
        : const <PreviewAssignment>[];
    final visibleDirect = ready
        ? _visibleDirect(state)
        : const <DirectAssignment>[];
    final visibleUnassigned = ready
        ? _visibleUnassigned(state)
        : const <PreviewUnassigned>[];
    final anyShown =
        visible.isNotEmpty ||
        visibleDirect.isNotEmpty ||
        visibleUnassigned.isNotEmpty;
    final hasAny =
        ready &&
        (state.preview!.assignments.isNotEmpty ||
            state.direct.isNotEmpty ||
            state.unassignedNow.isNotEmpty);
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () =>
            state.preview != null &&
            !state.confirmed &&
            (state.changedCount > 0 || state.direct.isNotEmpty),
        busy: state.confirming || state.resetting,
        busyMessage: '처리하는 중이에요. 잠시만 기다려 주세요.',
        message: '나가면 미리보기가 사라져요.',
        stayLabel: '계속 보기',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: '새 학기 조 편성',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          floatingBottom: true,
          bottom: _bottomBar(
            state,
            keyboardUp: MediaQuery.viewInsetsOf(context).bottom > 0,
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              await Future.wait([
                ref.read(membersProvider.notifier).refresh(),
                _n.loadStatus(silent: true),
              ]);
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(SmashSpacing.md),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _statusCard(state),
                      const SizedBox(height: SmashSpacing.md),
                      _step1(state),
                      if (_scheduleHint) ...[
                        const SizedBox(height: SmashSpacing.md),
                        _scheduleHintCard(),
                      ],
                      const SizedBox(height: SmashSpacing.md),
                      _step2(),
                      const SizedBox(height: SmashSpacing.md),
                      _step3Header(state, members),
                      if (state.confirmed && state.leftover.isNotEmpty) ...[
                        const SizedBox(height: SmashSpacing.md),
                        _leftoverPanel(state),
                      ],
                      if (ready) ...[
                        const SizedBox(height: SmashSpacing.md),
                        if (state.preview!.targetCount == 0)
                          const SmashPanel(
                            child: SmashStateMessage(
                              icon: Icons.person_outline,
                              title: '자동 배정할 부원이 없어요',
                              message: '조가 없는 활동 중인 부원이 없거나, 아직 가입하지 않았어요.',
                              liveRegion: true,
                            ),
                          )
                        else ...[
                          _previewSummary(state),
                          if (hasAny) ...[
                            const SizedBox(height: SmashSpacing.md),
                            _filterBar(state),
                            const SizedBox(height: SmashSpacing.md),
                          ],
                        ],
                      ],
                    ]),
                  ),
                ),
                if (hasAny && !anyShown)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SmashSpacing.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: SmashPanel(
                        child: SmashStateMessage(
                          icon: Icons.search_off,
                          title: '찾는 부원이 없어요',
                          message: '검색어나 조 칩을 바꿔 보세요.',
                          actionLabel: '검색과 필터 지우기',
                          onAction: () => setState(() {
                            _search.clear();
                            _filterGroupId = null;
                          }),
                          liveRegion: true,
                        ),
                      ),
                    ),
                  ),
                if (visible.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SmashSpacing.md,
                    ),
                    sliver: SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) =>
                          _assignmentRow(state, visible[i]),
                    ),
                  ),
                if (visibleDirect.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      SmashSpacing.md,
                      SmashSpacing.sm,
                      SmashSpacing.md,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _directPanel(state, visibleDirect),
                    ),
                  ),
                if (ready &&
                    (visibleUnassigned.isNotEmpty ||
                        (state.unassignedNow.isNotEmpty &&
                            _search.text.trim().isEmpty)))
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      SmashSpacing.md,
                      SmashSpacing.sm,
                      SmashSpacing.md,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _unassignedPanel(state, visibleUnassigned),
                    ),
                  ),
                // 떠 있는 확정 바가 마지막 항목을 가리지 않게 바 높이(여백과 안전 영역 포함)만큼 비운다
                SliverToBoxAdapter(
                  child: Builder(
                    builder: (inner) => SizedBox(
                      height:
                          SmashSpacing.xl + MediaQuery.paddingOf(inner).bottom,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
