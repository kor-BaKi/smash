import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../members/members_provider.dart';
import 'group_detail_page.dart';
import 'group_models.dart';
import 'group_sheets.dart';
import 'groups_provider.dart';
import 'roster_page.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class GroupsPreset {
  const GroupsPreset({
    this.openCreate = false,
    this.createSelected = const [],
    this.createSubmitOnOpen = false,
    this.snack,
  });

  final bool openCreate;
  final List<GroupSlot> createSelected;
  final bool createSubmitOnOpen;
  final String? snack;
}

/// 운영 메뉴 "조 관리": 조 목록과 조 만들기. 조를 누르면 조 상세(조장, 부조장, 조원)로 간다.
///
/// - 데이터는 부원 목록과 같은 요청 둘(`GET /admin/members`, `GET /groups`)이고, 인원은 활동 중인 부원 목록에서 앱이 센다.
///   그래서 부원 관리 목록과 숫자가 항상 같다 (서버의 `memberCount`는 가입 전 계정이 섞일 수 있어 쓰지 않는다)
/// - 조는 서버에 수정/삭제가 없어서 만들기만 있다. 조 만들기 시트가 그 사실을 알린다
/// - 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받는다. 쓰기가 끝나면 항상 다시 받는다
class GroupsPage extends ConsumerStatefulWidget {
  const GroupsPage({super.key, this.preset});

  final GroupsPreset? preset;

  @override
  ConsumerState<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends ConsumerState<GroupsPage>
    with WidgetsBindingObserver {
  bool _presetShown = false;

  MembersNotifier get _n => ref.read(membersProvider.notifier);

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

  Future<void> _refresh() async {
    final ok = await _n.refresh();
    if (!ok) {
      _toast('새로고침하지 못했어요. 보이는 목록은 이전에 받은 값이에요.', tone: SmashSnackTone.error);
    }
  }

  Future<void> _create() async {
    final state = ref.read(membersProvider);
    final p = widget.preset;
    final created = await showGroupCreateSheet(
      context,
      existing: [
        for (final g in state.groups) GroupSlot(g.dayOfWeek, g.timeSlot),
      ],
      onSubmit: (slots) => ref.read(groupActionsProvider).createGroups(slots),
      preselected: p?.createSelected ?? const [],
      submitOnOpen: p?.createSubmitOnOpen ?? false,
    );
    if (created) _toast('조를 만들었어요.');
  }

  void _presetOnce(MembersState state) {
    final p = widget.preset;
    if (_presetShown || p == null || !p.openCreate) return;
    if (state.phase != MembersPhase.ready) return;
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _create();
    });
  }

  Future<void> _openRoster() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const GroupRosterPage(source: RosterSource.managed),
      ),
    );
    if (mounted) _n.refresh();
  }

  Future<void> _open(int groupId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => GroupDetailPage(groupId: groupId)),
    );
    if (mounted) _n.refresh();
  }

  // ------------------------------------------------------------ 화면

  Widget _summary(GroupsView v) => Semantics(
    liveRegion: true,
    child: SmashLabel('전체 ${v.activeCount}명', style: SmashText.bodyStrong),
  );

  Widget _card(GroupSummary g) {
    final leader = g.hasLeader
        ? '조장 ${g.leaderName ?? '이름을 확인할 수 없어요'}'
        : '조장 미지정';
    final vice = g.hasViceLeader
        ? '부조장 ${g.viceLeaderName ?? '이름을 확인할 수 없어요'}'
        : '부조장 미지정';
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        onTap: () => _open(g.group.id),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: '${g.group.label}, ${g.count}명, $leader, $vice',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          SmashLabel(
                            g.group.label,
                            style: SmashText.bodyStrong,
                          ),
                          SmashLabel(
                            '${g.count}명',
                            style: SmashText.tabular(
                              SmashText.caption.copyWith(
                                color: SmashColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SmashSpacing.xs),
                      Wrap(
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          _leaderChip(leader, g.hasLeader),
                          _leaderChip(vice, g.hasViceLeader),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const ExcludeSemantics(
              child: Icon(
                Icons.chevron_right,
                color: SmashColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _leaderChip(String text, bool set) => SmashLabel(
    text,
    style: SmashText.caption.copyWith(
      color: set ? SmashColors.text : SmashColors.textSecondary,
      fontWeight: set ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget _stateBox(Widget child) => SmashPanel(child: child);

  List<Widget> _body(MembersState state) {
    switch (state.phase) {
      case MembersPhase.loading:
        return [
          Semantics(
            container: true,
            label: '조 목록을 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 88),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 88),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 88),
                  ],
                ),
              ),
            ),
          ),
        ];
      case MembersPhase.failed:
        return [
          _stateBox(
            SmashStateMessage(
              icon: Icons.error_outline,
              title: '조 목록을 불러오지 못했어요',
              message: ErrorMessages.of(state.loadError),
              actionLabel: '다시 시도',
              onAction: _n.load,
              liveRegion: true,
            ),
          ),
        ];
      case MembersPhase.ready:
        final v = buildGroupsView(state);
        if (v.groups.isEmpty) {
          return [
            _stateBox(
              SmashStateMessage(
                icon: Icons.groups_outlined,
                title: '아직 만든 조가 없어요',
                message: '조는 요일과 시간대로 만들어요. 새 학기를 시작하기 전에 먼저 만들어 주세요.',
                actionLabel: '조 만들기',
                onAction: _create,
                liveRegion: true,
              ),
            ),
          ];
        }
        return [
          _summary(v),
          const SizedBox(height: SmashSpacing.md),
          for (final g in v.groups) _card(g),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(membersProvider);
    _presetOnce(state);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '조 관리',
          onBack: () => Navigator.of(context).maybePop(),
          actions: [
            if (state.phase == MembersPhase.ready)
              Tooltip(
                message: '조 편성표 보기',
                child: SmashIconButton(
                  icon: Icons.table_chart_outlined,
                  semanticLabel: '조 편성표 보기',
                  onPressed: _openRoster,
                ),
              ),
            if (state.phase == MembersPhase.ready)
              SmashIconButton(
                icon: Icons.add,
                semanticLabel: '조 만들기',
                onPressed: _create,
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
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
