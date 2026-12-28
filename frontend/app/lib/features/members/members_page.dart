import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import 'member_detail_page.dart';
import 'member_messages.dart';
import 'member_models.dart';
import 'member_widgets.dart';
import 'members_provider.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class MembersPreset {
  const MembersPreset({
    this.query = '',
    this.filter = const MemberFilter.all(),
    this.snack,
  });

  final String query;
  final MemberFilter filter;
  final String? snack;
}

/// 운영 메뉴 "부원 관리": 활동 중인 부원을 찾아 보고, 한 명을 눌러 상세에서 처리한다.
///
/// - 서버가 주는 `GET /admin/members`에는 가입 전과 불합격 계정도 있다. 그 사람들은 가입 대기 관리의 몫이라 활동 중(ACTIVE)인 사람만 보인다.
///   모르는 상태의 계정은 활동 중인지 알 수 없어 넣지 않고, 몇 명이 빠졌는지 알린다
/// - 검색(이름 또는 학번 부분 일치)은 입력하는 즉시, 필터 칩(전체, 임원, 미배정, 조별)과 함께 적용된다
/// - 이름순(가나다, 영문은 대소문자 구분 없이, 같으면 학번순)으로 앱이 직접 정렬한다. 필터 칩은 전체, 임원, 조별(요일 월→일, 시간순), 미배정(맨 끝) 순서이다. 부원이 수백 명이어도 보이는 줄만 그리고(`SliverList.builder`), 조 이름은 맵으로 한 번에 찾는다
/// - 이름이 같은데 구분 이름이 없는 부원이 있으면 맨 위에 알리고, 누르면 그 부원들만 보인다
/// - 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받는다
class MembersPage extends ConsumerStatefulWidget {
  const MembersPage({super.key, this.preset});

  final MembersPreset? preset;

  @override
  ConsumerState<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends ConsumerState<MembersPage>
    with WidgetsBindingObserver {
  late final TextEditingController _search = TextEditingController(
    text: widget.preset?.query,
  );
  late MemberFilter _filter = widget.preset?.filter ?? const MemberFilter.all();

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

  Future<void> _refresh() async {
    final ok = await _n.refresh();
    if (!ok) {
      _toast('새로고침하지 못했어요. 보이는 목록은 이전에 받은 값이에요.', tone: SmashSnackTone.error);
    }
  }

  Future<void> _open(MemberSummary m) async {
    final exit = await Navigator.of(context).push<MemberDetailExit>(
      MaterialPageRoute(builder: (_) => MemberDetailPage(memberId: m.id)),
    );
    if (!mounted || exit == null) return;
    switch (exit.kind) {
      case MemberDetailExitKind.deleted:
        _toast('${exit.name}님을 삭제했어요.');
      case MemberDetailExitKind.gone:
        _toast(MemberMessages.gone);
    }
    _n.refresh();
  }

  // ------------------------------------------------------------ 화면

  /// 고른 조가 목록에서 없어졌으면(조가 지워진 경우) 전체로 본다
  MemberFilter _effective(MembersState state) {
    if (_filter.kind == MemberFilterKind.group &&
        !state.groupLabels.containsKey(_filter.groupId)) {
      return const MemberFilter.all();
    }
    // 구분 이름을 모두 정했으면 더 볼 부원이 없다
    if (_filter.kind == MemberFilterKind.sameName &&
        state.needsDistinctNameCount == 0) {
      return const MemberFilter.all();
    }
    return _filter;
  }

  Widget _filterChips(MembersState state, MemberFilter current) =>
      SmashChipRow<MemberFilter>(
        semanticLabel: '부원 골라 보기',
        padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
        selected: current,
        onChanged: (f) => setState(() => _filter = f),
        options: [
          const SmashChipOption(
            value: MemberFilter.all(),
            label: '전체',
            icon: Icons.people_outline,
          ),
          const SmashChipOption(
            value: MemberFilter.admin(),
            label: '임원',
            icon: Icons.admin_panel_settings_outlined,
          ),
          for (final g in state.groups)
            SmashChipOption(
              value: MemberFilter.group(g.id),
              label: g.label,
              icon: Icons.groups_outlined,
            ),
          const SmashChipOption(
            value: MemberFilter.unassigned(),
            label: '미배정',
            icon: Icons.warning_amber_outlined,
          ),
          if (current.kind == MemberFilterKind.sameName)
            const SmashChipOption(
              value: MemberFilter.sameName(),
              label: '구분 이름 필요',
              icon: Icons.badge_outlined,
            ),
        ],
      );

  /// 이름이 같은데 구분 이름이 없는 부원이 있을 때의 안내. 누르면 그 부원들만 보인다
  Widget _distinctNameNotice(MembersState state, MemberFilter current) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.md,
          SmashSpacing.md,
          SmashSpacing.md,
          0,
        ),
        child: SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          message: MemberMessages.needDistinctNames(
            state.needsDistinctNameCount,
          ),
          actionLabel: current.kind == MemberFilterKind.sameName
              ? null
              : '이 부원들만 보기',
          onAction: () => setState(() {
            _search.clear();
            _filter = const MemberFilter.sameName();
          }),
        ),
      );

  Widget _summary(MembersState state, int shown, bool narrowed) {
    final total = state.activeMembers.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
      child: Semantics(
        liveRegion: true,
        child: SmashLabel(
          narrowed ? '$shown명 · 전체 $total명' : '전체 $total명',
          style: SmashText.bodyStrong,
        ),
      ),
    );
  }

  Widget _row(MemberSummary m, Map<int, String> labels) {
    final group = m.groupId == null ? null : labels[m.groupId];
    final groupText = m.groupId == null ? '미배정' : (group ?? '조 정보 없음');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.md,
        0,
        SmashSpacing.md,
        SmashSpacing.sm,
      ),
      child: SmashPanel(
        onTap: () => _open(m),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label:
                    '${m.shownName}${m.isAdmin ? ', 임원' : ''}, 학번 ${m.studentNo}, $groupText',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          SmashLabel(m.shownName, style: SmashText.bodyStrong),
                          if (m.isAdmin) const MemberAdminPill(),
                        ],
                      ),
                      const SizedBox(height: SmashSpacing.xs),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          SmashLabel(
                            m.studentNo,
                            style: SmashText.tabular(
                              SmashText.caption.copyWith(
                                color: SmashColors.textSecondary,
                              ),
                            ),
                          ),
                          MemberGroupPill(
                            label: m.groupId == null
                                ? null
                                : (group ?? '조 정보 없음'),
                          ),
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

  Widget _stateBox(Widget child) => Padding(
    padding: const EdgeInsets.all(SmashSpacing.md),
    child: SmashPanel(child: child),
  );

  List<Widget> _slivers(MembersState state) {
    switch (state.phase) {
      case MembersPhase.loading:
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(SmashSpacing.md),
              child: Semantics(
                container: true,
                label: '부원 목록을 불러오고 있어요',
                child: const ExcludeSemantics(
                  child: SmashSkeletonPulse(
                    child: Column(
                      children: [
                        SmashSkeleton(height: 72),
                        SizedBox(height: SmashSpacing.sm),
                        SmashSkeleton(height: 72),
                        SizedBox(height: SmashSpacing.sm),
                        SmashSkeleton(height: 72),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ];
      case MembersPhase.failed:
        return [
          SliverToBoxAdapter(
            child: _stateBox(
              SmashStateMessage(
                icon: Icons.error_outline,
                title: '부원 목록을 불러오지 못했어요',
                message: ErrorMessages.of(state.loadError),
                actionLabel: '다시 시도',
                onAction: _n.load,
                liveRegion: true,
              ),
            ),
          ),
        ];
      case MembersPhase.ready:
        final active = state.activeMembers;
        if (active.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: _stateBox(
                const SmashStateMessage(
                  icon: Icons.people_outline,
                  title: '활동 중인 부원이 없어요',
                  message: '가입을 기다리는 사람은 가입 대기 관리에서 볼 수 있어요.',
                  liveRegion: true,
                ),
              ),
            ),
          ];
        }
        final filter = _effective(state);
        final shown = filterMembers(
          state.members,
          query: _search.text,
          filter: filter,
        );
        final narrowed =
            _search.text.trim().isNotEmpty ||
            filter.kind != MemberFilterKind.all;
        final labels = state.groupLabels;
        return [
          SliverToBoxAdapter(child: _summary(state, shown.length, narrowed)),
          const SliverToBoxAdapter(child: SizedBox(height: SmashSpacing.sm)),
          if (state.unknownStatusCount > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  0,
                  SmashSpacing.md,
                  SmashSpacing.sm,
                ),
                child: SmashInlineNotice(
                  message:
                      '상태를 알 수 없는 계정 ${state.unknownStatusCount}개는 목록에 넣지 않았어요.',
                  tone: SmashNoticeTone.warning,
                ),
              ),
            ),
          if (shown.isEmpty)
            SliverToBoxAdapter(
              child: _stateBox(
                SmashStateMessage(
                  icon: Icons.search_off,
                  title: '찾는 부원이 없어요',
                  message: '검색어나 필터를 바꿔 보세요.',
                  actionLabel: '검색과 필터 지우기',
                  onAction: () => setState(() {
                    _search.clear();
                    _filter = const MemberFilter.all();
                  }),
                  liveRegion: true,
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => _row(shown[i], labels),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: SmashSpacing.lg)),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(membersProvider);
    final ready = state.phase == MembersPhase.ready;
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '부원 관리',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (ready && state.activeMembers.isNotEmpty) ...[
                if (state.needsDistinctNameCount > 0)
                  SliverToBoxAdapter(
                    child: _distinctNameNotice(state, _effective(state)),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(SmashSpacing.md),
                    child: SmashTextField(
                      label: '이름이나 학번으로 검색',
                      hint: '예: 김서연, 2026',
                      controller: _search,
                      prefix: const Icon(Icons.search),
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _filterChips(state, _effective(state)),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: SmashSpacing.md),
                ),
              ],
              ..._slivers(state),
            ],
          ),
        ),
      ),
    );
  }
}
