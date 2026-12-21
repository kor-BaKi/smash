import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../members/member_detail_page.dart';
import '../members/members_provider.dart';
import 'group_models.dart';
import 'group_sheets.dart';
import 'groups_provider.dart';
import 'roster_models.dart';
import 'semester_provider.dart';

/// 조 편성표가 어디서 열렸는가
enum RosterSource {
  /// 조 관리에서: 지금 저장된 조 배정. 조원 이름을 누르면 부원 상세로 간다
  managed,

  /// 새 학기 조 편성 미리보기에서: 배정 예정인 부원이 연한 배경으로 구분된다. 읽기 전용
  preview,
}

/// 조 편성표: 열 = 조(월~금 × 1-3시/3-5시), 위에서 아래로 조장, 부조장, 조원(가나다순).
/// 머리글(조 이름과 총원)은 세로로 스크롤해도 맨 위에 고정되고, 가로 스크롤은 머리글과 본문이 함께 움직인다.
/// 행은 보이는 만큼만 만든다 (`ListView.builder`). 열 너비는 글자 크기에 맞춰 늘어나서 이름이 잘리지 않는다.
/// 데이터는 조 관리나 새 학기 조 편성이 이미 받아 둔 값을 공유한다 (이 화면이 서버에 새로 요청하지 않는다)
class GroupRosterPage extends ConsumerStatefulWidget {
  const GroupRosterPage({super.key, required this.source});

  final RosterSource source;

  @override
  ConsumerState<GroupRosterPage> createState() => _GroupRosterPageState();
}

class _GroupRosterPageState extends ConsumerState<GroupRosterPage> {
  bool get _preview => widget.source == RosterSource.preview;

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  Future<void> _create() async {
    final state = ref.read(membersProvider);
    final created = await showGroupCreateSheet(
      context,
      existing: [
        for (final g in state.groups) GroupSlot(g.dayOfWeek, g.timeSlot),
      ],
      onSubmit: (slots) => ref.read(groupActionsProvider).createGroups(slots),
    );
    if (created) _toast('조를 만들었어요.');
  }

  Future<void> _openMember(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => MemberDetailPage(memberId: id)),
    );
    if (mounted) ref.read(membersProvider.notifier).refresh();
  }

  Widget _stateBox(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.all(SmashSpacing.md),
    child: SmashPanel(child: child),
  );

  Widget _body(MembersState members) {
    switch (members.phase) {
      case MembersPhase.loading:
        return Padding(
          padding: const EdgeInsets.all(SmashSpacing.md),
          child: Semantics(
            container: true,
            label: '조 편성표를 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 72),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 160),
                  ],
                ),
              ),
            ),
          ),
        );
      case MembersPhase.failed:
        return _stateBox(
          SmashStateMessage(
            icon: Icons.error_outline,
            title: '조 편성표를 불러오지 못했어요',
            message: ErrorMessages.of(members.loadError),
            actionLabel: '다시 시도',
            onAction: ref.read(membersProvider.notifier).load,
            liveRegion: true,
          ),
        );
      case MembersPhase.ready:
        if (members.groups.isEmpty) {
          return _stateBox(
            SmashStateMessage(
              icon: Icons.groups_outlined,
              title: '아직 만든 조가 없어요',
              message: '조를 만들면 표로 볼 수 있어요.',
              actionLabel: _preview ? null : '조 만들기',
              onAction: _preview ? null : _create,
              liveRegion: true,
            ),
          );
        }
        final data = _preview
            ? buildPreviewRoster(members, ref.watch(semesterProvider))
            : buildManagedRoster(members);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SmashSpacing.md,
                SmashSpacing.md,
                SmashSpacing.md,
                SmashSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: SmashLabel(
                      '전체 ${data.totalCount}명',
                      style: SmashText.tabular(SmashText.bodyStrong),
                    ),
                  ),
                  if (_preview)
                    Padding(
                      padding: const EdgeInsets.only(top: SmashSpacing.xs),
                      child: SmashLabel(
                        rosterLegend,
                        style: SmashText.caption.copyWith(
                          color: SmashColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RosterTable(
                data: data,
                onOpenMember: _preview ? null : _openMember,
              ),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(membersProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '조 편성표',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: _body(members),
      ),
    );
  }
}

/// 미리보기 표 위의 짧은 범례
const String rosterLegend = '연한 배경은 배정 예정이에요. 아직 저장되지 않았어요.';

/// 표 본체: 가로와 세로로 스크롤된다. 머리글 행은 세로 스크롤 밖(가로 스크롤 안)에 있어서 맨 위에 고정된다.
/// [onOpenMember]가 null이면 읽기 전용이다
class RosterTable extends StatefulWidget {
  const RosterTable({super.key, required this.data, this.onOpenMember});

  final RosterData data;
  final void Function(int memberId)? onOpenMember;

  static const headerKey = ValueKey('roster-header');
  static const listKey = ValueKey('roster-rows');

  @override
  State<RosterTable> createState() => _RosterTableState();
}

class _RosterTableState extends State<RosterTable> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();

  static const double _minColumnWidth = 104;
  static const double _cellPadding = SmashSpacing.sm;

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  TextStyle get _nameStyle => SmashText.body;
  TextStyle get _strongStyle => SmashText.bodyStrong;
  TextStyle get _captionStyle =>
      SmashText.caption.copyWith(color: SmashColors.textSecondary);

  /// 모든 열이 같은 너비를 쓴다: 가장 긴 글자(이름, 조 이름, 보조 표시)가 한 줄에 들어갈 너비 (글자 크기를 반영)
  double _columnWidth(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    var widest = 0.0;
    void take(String? text, TextStyle style) {
      if (text == null || text.isEmpty) return;
      widest = math.max(widest, measure(text, style));
    }

    for (final c in widget.data.columns) {
      take(c.title, _strongStyle);
      take('${c.total}명', SmashText.tabular(_captionStyle));
      for (final p in c.members) {
        take(p.name, _nameStyle);
      }
      for (final l in [c.leader, c.vice]) {
        if (l == null) continue;
        take(l.shownName, _strongStyle);
        take(l.note, _captionStyle);
        take(l.role, _captionStyle);
      }
    }
    final factor = scaler.scale(14) / 14;
    return math.max(
      _minColumnWidth * math.max(1.0, factor),
      widest + _cellPadding * 2 + 2,
    );
  }

  BoxDecoration _cellBox({Color? color, bool top = false}) => BoxDecoration(
    color: color,
    border: Border(
      right: const BorderSide(color: SmashColors.line),
      bottom: const BorderSide(color: SmashColors.line),
      top: top ? const BorderSide(color: SmashColors.line) : BorderSide.none,
    ),
  );

  Widget _header(RosterColumn c, double width) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(
        horizontal: _cellPadding,
        vertical: SmashSpacing.sm,
      ),
      decoration: _cellBox(color: SmashColors.brandTintSoft, top: true),
      child: Semantics(
        container: true,
        header: true,
        label: '${c.title}, ${c.total}명',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmashLabel(c.title, style: _strongStyle),
              SmashLabel(
                '${c.total}명',
                style: SmashText.tabular(_captionStyle),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(double width) =>
      Container(width: width, decoration: _cellBox());

  Widget _leaderCell(RosterLeader? l, double width) {
    if (l == null) return _empty(width);
    final tappable = l.set && l.userId != null && widget.onOpenMember != null;
    final label = [l.role, l.shownName, if (l.note != null) l.note!].join(', ');
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SmashSpacing.minTouchTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _cellPadding,
          vertical: SmashSpacing.xs,
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SmashLabel(l.role, style: _captionStyle),
              SmashLabel(
                l.shownName,
                style: l.set
                    ? _strongStyle
                    : _nameStyle.copyWith(color: SmashColors.textDisabled),
              ),
              if (l.note != null) SmashLabel(l.note!, style: _captionStyle),
            ],
          ),
        ),
      ),
    );
    return Container(
      width: width,
      decoration: _cellBox(),
      child: Semantics(
        container: true,
        label: label,
        button: tappable,
        onTap: tappable ? () => widget.onOpenMember!(l.userId!) : null,
        excludeSemantics: true,
        child: tappable
            ? InkWell(
                onTap: () => widget.onOpenMember!(l.userId!),
                child: content,
              )
            : content,
      ),
    );
  }

  Widget _personCell(RosterPerson? p, double width) {
    if (p == null) return _empty(width);
    final tappable = widget.onOpenMember != null;
    final label = p.planned ? '${p.name}, 배정 예정' : p.name;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SmashSpacing.minTouchTarget),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _cellPadding,
            vertical: SmashSpacing.xs,
          ),
          child: ExcludeSemantics(child: SmashLabel(p.name, style: _nameStyle)),
        ),
      ),
    );
    return Container(
      width: width,
      decoration: _cellBox(color: p.planned ? SmashColors.brandTint : null),
      child: Semantics(
        container: true,
        label: label,
        button: tappable,
        onTap: tappable ? () => widget.onOpenMember!(p.id) : null,
        excludeSemantics: true,
        child: tappable
            ? InkWell(onTap: () => widget.onOpenMember!(p.id), child: content)
            : content,
      ),
    );
  }

  Widget _row(int index, double width, bool hasLeaderRows) {
    final cols = widget.data.columns;
    final Widget Function(RosterColumn) cell;
    if (hasLeaderRows && index == 0) {
      cell = (c) => _leaderCell(c.leader, width);
    } else if (hasLeaderRows && index == 1) {
      cell = (c) => _leaderCell(c.vice, width);
    } else {
      final i = index - (hasLeaderRows ? 2 : 0);
      cell = (c) =>
          _personCell(i < c.members.length ? c.members[i] : null, width);
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final c in cols) cell(c)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.data.columns;
    final width = _columnWidth(context);
    final hasLeaderRows = widget.data.hasGroups;
    final rowCount = (hasLeaderRows ? 2 : 0) + widget.data.memberRows;
    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = math.max(width * cols.length, constraints.maxWidth);
        return Scrollbar(
          controller: _horizontal,
          child: SingleChildScrollView(
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              height: constraints.maxHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KeyedSubtree(
                    key: RosterTable.headerKey,
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final c in cols) _header(c, width)],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      key: RosterTable.listKey,
                      controller: _vertical,
                      padding: EdgeInsets.only(
                        bottom:
                            SmashSpacing.lg +
                            MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: rowCount,
                      itemBuilder: (context, i) =>
                          _row(i, width, hasLeaderRows),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
