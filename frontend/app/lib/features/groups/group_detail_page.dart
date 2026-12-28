import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import '../members/member_detail_page.dart';
import '../members/member_models.dart';
import '../members/member_widgets.dart';
import '../members/members_provider.dart';
import 'group_messages.dart';
import 'group_models.dart';
import 'group_sheets.dart';
import 'groups_provider.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class GroupDetailPreset {
  const GroupDetailPreset({
    this.openSheet,
    this.pickedId,
    this.submitOnOpen = false,
    this.moveOnOpen,
    this.snack,
    this.snackError = false,
  });

  /// 열자마자 시트를 연다: 'leader', 'vice', 'clearLeader', 'clearVice', 'release'(첫 조원), 'releaseLeader'(조장인 조원)
  final String? openSheet;
  final int? pickedId;
  final bool submitOnOpen;

  /// 이 조 소속이 아닌 사람: null이면 옮길지 고르는 단계에서 멈추고, 값이 있으면 그대로 저장한다
  final bool? moveOnOpen;
  final String? snack;
  final bool snackError;
}

/// 조 상세: 조 이름과 인원, 조장과 부조장(지정, 바꾸기, 해제), 조원 목록(조에서 빼기, 탭하면 부원 상세).
///
/// - 조장과 부조장은 활동 중인 임원만 맡는다. 조장 시트에서는 이 조의 부조장을, 부조장 시트에서는 이 조의 조장을 목록에서 뺀다
/// - 이 조 소속이 아닌 임원을 고르면 이 조로 옮길지 먼저 묻는다. 묻지 않고 옮기지 않는다
/// - 해제와 조에서 빼기는 확인 시트를 거친다. 조에서 빼는 부원이 이 조의 조장이나 부조장이면 확인 문구에 그 자리도 비워진다고 적는다
/// - 모든 쓰기는 끝나면(실패해도) 서버에서 다시 받아 화면을 맞춘다
class GroupDetailPage extends ConsumerStatefulWidget {
  const GroupDetailPage({super.key, required this.groupId, this.preset});

  final int groupId;
  final GroupDetailPreset? preset;

  @override
  ConsumerState<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends ConsumerState<GroupDetailPage> {
  bool _presetShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final snack = widget.preset?.snack;
      if (mounted && snack != null) {
        showSmashSnackBar(
          context,
          snack,
          tone: widget.preset!.snackError
              ? SmashSnackTone.error
              : SmashSnackTone.info,
        );
      }
    });
  }

  GroupActions get _actions => ref.read(groupActionsProvider);

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  void _report(GroupActionResult r, String done) {
    if (r.ok) {
      _toast(done);
    } else {
      _toast(GroupMessages.forWrite(r.error!), tone: SmashSnackTone.error);
    }
  }

  Future<void> _pickLeader(
    GroupSummary g,
    GroupsView v, {
    required bool vice,
  }) async {
    final p = widget.preset;
    final role = vice ? '부조장' : '조장';
    void toastDone(bool move) =>
        _toast(move ? '이 조로 옮기고 $role으로 지정했어요.' : '$role을 지정했어요.');
    var moved = false;
    final done = await showGroupLeaderSheet(
      context,
      title: vice ? '${g.group.label} 부조장 지정' : '${g.group.label} 조장 지정',
      admins: v.admins,
      currentId: vice ? g.group.viceLeaderUserId : g.group.leaderUserId,
      excludeId: vice ? g.group.leaderUserId : g.group.viceLeaderUserId,
      role: role,
      groupId: g.group.id,
      groupIdOf: (userId) => ref
          .read(membersProvider)
          .members
          .where((m) => m.id == userId)
          .firstOrNull
          ?.groupId,
      groupLabelOf: (groupId) => groupId == null
          ? '조 없음'
          : ref.read(membersProvider).groupLabels[groupId] ?? '다른 조',
      onSubmit: (userId, {required move}) {
        moved = move;
        if (move) {
          return _actions.setLeaderAndMove(g.group.id, userId, vice: vice);
        }
        return vice
            ? _actions.setViceLeader(g.group.id, userId)
            : _actions.setLeader(g.group.id, userId);
      },
      // 저장하는 동안 시트를 닫았어도 결과는 알린다
      onLateResult: (result, {required move}) => result.ok
          ? toastDone(move)
          : _toast(
              leaderResultMessage(result, role: role, move: move),
              tone: SmashSnackTone.error,
            ),
      preselectedId: p?.pickedId,
      submitOnOpen: p?.submitOnOpen ?? false,
      moveOnOpen: p?.moveOnOpen,
    );
    if (done) toastDone(moved);
  }

  Future<void> _clearLeader(GroupSummary g, {required bool vice}) async {
    final name = (vice ? g.viceLeaderName : g.leaderName) ?? '이 부원';
    final ok = await showActivityConfirmSheet(
      context,
      clearLeaderConfirm(groupLabel: g.group.label, name: name, vice: vice),
    );
    if (!ok || !mounted) return;
    final r = vice
        ? await _actions.clearViceLeader(g.group.id)
        : await _actions.clearLeader(g.group.id);
    _report(r, vice ? '부조장 자리를 비웠어요.' : '조장 자리를 비웠어요.');
  }

  Future<void> _release(GroupSummary g, MemberSummary m) async {
    final ok = await showActivityConfirmSheet(
      context,
      releaseMemberConfirm(
        name: m.shownName,
        groupLabel: g.group.label,
        wasLeader: g.group.leaderUserId == m.id,
        wasViceLeader: g.group.viceLeaderUserId == m.id,
      ),
    );
    if (!ok || !mounted) return;
    _report(await _actions.releaseMember(m.id), '${m.shownName}님을 조에서 뺐어요.');
  }

  Future<void> _openMember(MemberSummary m) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => MemberDetailPage(memberId: m.id)),
    );
    if (mounted) ref.read(membersProvider.notifier).refresh();
  }

  void _presetOnce(GroupSummary? g, GroupsView v) {
    final p = widget.preset;
    if (_presetShown || p?.openSheet == null || g == null) return;
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      switch (p!.openSheet) {
        case 'leader':
          await _pickLeader(g, v, vice: false);
        case 'vice':
          await _pickLeader(g, v, vice: true);
        case 'clearLeader':
          await _clearLeader(g, vice: false);
        case 'clearVice':
          await _clearLeader(g, vice: true);
        case 'release':
          if (g.members.isNotEmpty) await _release(g, g.members.first);
        case 'releaseLeader':
          final leader = g.members
              .where((m) => m.id == g.group.leaderUserId)
              .firstOrNull;
          if (leader != null) await _release(g, leader);
      }
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _header(GroupSummary g) => SmashPanel(
    child: Row(
      children: [
        const Icon(Icons.groups_outlined, color: SmashColors.brand, size: 32),
        const SizedBox(width: SmashSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: SmashLabel(g.group.label, style: SmashText.heading),
              ),
              SmashLabel(
                '${g.count}명',
                style: SmashText.tabular(
                  SmashText.body.copyWith(color: SmashColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _leaderRow(GroupSummary g, GroupsView v, {required bool vice}) {
    final role = vice ? '부조장' : '조장';
    final has = vice ? g.hasViceLeader : g.hasLeader;
    final name = vice ? g.viceLeaderName : g.leaderName;
    final shown = has ? (name ?? '이름을 확인할 수 없어요') : '미지정';
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label: '$role, $shown',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmashLabel(
                      role,
                      style: SmashText.caption.copyWith(
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    SmashLabel(
                      shown,
                      style: has
                          ? SmashText.bodyStrong
                          : SmashText.body.copyWith(
                              color: SmashColors.textSecondary,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SmashIconButton(
            icon: Icons.edit_outlined,
            semanticLabel: has ? '$role 바꾸기' : '$role 지정',
            onPressed: () => _pickLeader(g, v, vice: vice),
          ),
          if (has)
            SmashIconButton(
              icon: Icons.person_off_outlined,
              semanticLabel: '$role 해제',
              onPressed: () => _clearLeader(g, vice: vice),
            ),
        ],
      ),
    );
  }

  Widget _leadersPanel(GroupSummary g, GroupsView v) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _leaderRow(g, v, vice: false),
        _leaderRow(g, v, vice: true),
        SmashLabel(
          '조장과 부조장은 활동 중인 임원만 맡을 수 있어요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ],
    ),
  );

  Widget _memberRow(GroupSummary g, MemberSummary m) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: SmashPanel(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.md,
        SmashSpacing.xs,
        SmashSpacing.xs,
        SmashSpacing.xs,
      ),
      onTap: () => _openMember(m),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label:
                  '${m.shownName}${m.isAdmin ? ', 임원' : ''}, 학번 ${m.studentNo}',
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
                    SmashLabel(
                      m.studentNo,
                      style: SmashText.tabular(
                        SmashText.caption.copyWith(
                          color: SmashColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Tooltip(
            message: '${m.shownName}님을 조에서 빼기',
            child: SmashIconButton(
              icon: Icons.person_remove_outlined,
              semanticLabel: '${m.shownName}님을 조에서 빼기',
              onPressed: () => _release(g, m),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(membersProvider);
    final v = buildGroupsView(state);
    final g = v.summaryOf(widget.groupId);
    _presetOnce(g, v);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: g?.group.label ?? '조',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            await ref.read(membersProvider.notifier).refresh();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: g == null
                ? [
                    SmashPanel(
                      child: SmashStateMessage(
                        icon: Icons.groups_outlined,
                        title: state.phase == MembersPhase.loading
                            ? '불러오고 있어요'
                            : '조를 찾을 수 없어요',
                        message: state.phase == MembersPhase.loading
                            ? null
                            : '목록으로 돌아가서 새로고침해 주세요.',
                        liveRegion: true,
                      ),
                    ),
                  ]
                : [
                    _header(g),
                    const SizedBox(height: SmashSpacing.md),
                    _leadersPanel(g, v),
                    const SizedBox(height: SmashSpacing.md),
                    SmashSectionHeader(
                      title: '조원 ${g.count}명',
                      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                    ),
                    if (g.members.isEmpty)
                      const SmashPanel(
                        child: SmashStateMessage(
                          icon: Icons.person_outline,
                          title: '조원이 없어요',
                          message:
                              '새 학기 조 편성에서 자동으로 나누거나, 부원 상세에서 조를 정할 수 있어요.',
                        ),
                      )
                    else
                      for (final m in g.members) _memberRow(g, m),
                  ],
          ),
        ),
      ),
    );
  }
}
