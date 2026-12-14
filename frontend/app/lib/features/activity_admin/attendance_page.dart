import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../home/model/attendance_model.dart';
import 'activity_day_model.dart';
import 'attendance_provider.dart';

/// 출석 현황: 달을 고르고 조별 충족, 미달 부원, 타조참 기록을 본다 (읽기 전용).
///
/// - 달: 이전/다음 달 단추. 서버의 이번 달보다 뒤로는 가지 않는다
/// - 세 구역(조별, 미달, 타조참)은 각각 불러오고 각각 실패와 다시 시도가 있다. 달을 빨리 바꿔도 이전 달 응답은 버려진다
/// - 이름은 가나다 순, 숫자는 같은 폭 숫자. 학번은 서버가 출석 응답에 주지 않아 보이지 않는다
/// - 입력창이 없어서 나가기 보호는 쓰지 않는다
class AttendanceStatusPage extends ConsumerStatefulWidget {
  const AttendanceStatusPage({super.key});

  @override
  ConsumerState<AttendanceStatusPage> createState() =>
      _AttendanceStatusPageState();
}

class _AttendanceStatusPageState extends ConsumerState<AttendanceStatusPage>
    with WidgetsBindingObserver {
  AttendanceNotifier get _n => ref.read(attendanceViewProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _n.start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _n.refresh();
  }

  Widget _monthHeader(AttendanceViewState st) {
    return SmashPanel(
      child: Row(
        children: [
          SmashIconButton(
            icon: Icons.chevron_left,
            semanticLabel: '이전 달',
            onPressed: () => _n.changeMonth(-1),
          ),
          Expanded(
            child: Semantics(
              header: true,
              liveRegion: true,
              child: SmashLabel(
                '${st.year}년 ${st.month}월',
                style: SmashText.tabular(SmashText.heading),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          SmashIconButton(
            icon: Icons.chevron_right,
            semanticLabel: '다음 달',
            onPressed: st.canGoNext ? () => _n.changeMonth(1) : null,
          ),
        ],
      ),
    );
  }

  Widget _failure<T>(Section<T> s, String title, VoidCallback retry) =>
      SmashPanel(
        child: SmashStateMessage(
          icon: Icons.error_outline,
          title: title,
          message: ErrorMessages.of(s.error),
          actionLabel: '다시 시도',
          onAction: retry,
          liveRegion: true,
        ),
      );

  Widget _loading(String label) => Semantics(
    container: true,
    label: label,
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(child: SmashSkeleton(height: 160)),
    ),
  );

  // ------------------------------------------------------------ 조별

  List<Widget> _groupTab(AttendanceViewState st) {
    final groups = st.groups;
    final widgets = <Widget>[];
    switch (groups.status) {
      case LoadStatus.idle:
      case LoadStatus.loading:
        if (groups.data == null) return [_loading('조 목록을 불러오고 있어요')];
      case LoadStatus.failed:
        if (groups.data == null) {
          return [_failure(groups, '조 목록을 불러오지 못했어요', _n.retryGroups)];
        }
      case LoadStatus.ready:
        break;
    }
    final list = groups.data ?? const [];
    widgets.add(const SmashSectionHeader(title: '조 고르기'));
    widgets.add(
      Wrap(
        spacing: SmashSpacing.sm,
        runSpacing: SmashSpacing.sm,
        children: [
          for (final g in list)
            SmashChip(
              label: g.label,
              selected: g.id == st.selectedGroupId,
              onPressed: () => _n.selectGroup(g.id),
            ),
        ],
      ),
    );
    widgets.add(const SizedBox(height: SmashSpacing.md));
    if (st.selectedGroupId == null) {
      widgets.add(
        SmashPanel(
          child: SmashStateMessage(
            icon: Icons.groups_outlined,
            title: '조를 골라 주세요',
            message: '고른 조의 이번 달 충족 현황을 보여 드려요.',
            liveRegion: true,
          ),
        ),
      );
      return widgets;
    }
    final g = st.group;
    if (g.status == LoadStatus.failed) {
      widgets.add(_failure(g, '조별 현황을 불러오지 못했어요', _n.retryGroup));
    } else if (g.data == null) {
      widgets.add(_loading('조별 현황을 불러오고 있어요'));
    } else {
      widgets.addAll(_groupBody(g.data!, st));
    }
    return widgets;
  }

  List<Widget> _groupBody(GroupAttendance a, AttendanceViewState st) {
    if (a.members.isEmpty) {
      return [
        SmashPanel(
          child: SmashStateMessage(
            icon: Icons.person_off_outlined,
            title: '이 조에는 부원이 없어요',
            message: '${st.month}월에 보여 드릴 출석이 없어요.',
            liveRegion: true,
          ),
        ),
      ];
    }
    final short = a.members.where((m) => m.isShortfall).length;
    return [
      SmashSectionHeader(title: '${a.groupLabel} · 보장 ${a.guaranteedCount}회'),
      Padding(
        padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
        child: SmashLabel(
          short == 0 ? '모두 채웠어요' : '$short명이 아직 못 채웠어요',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ),
      for (final m in a.members)
        _memberRow(m.name, m.fulfilled, m.guaranteed, m.shortfall),
    ];
  }

  Widget _memberRow(
    String name,
    int fulfilled,
    int guaranteed,
    int shortfall, {
    String? sub,
  }) {
    final short = shortfall > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        child: Semantics(
          container: true,
          label:
              '$name${sub == null ? '' : ', $sub'}, $guaranteed회 중 $fulfilled회 참여${short ? ', $shortfall회 부족' : ', 충족'}',
          child: ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SmashLabel(name, style: SmashText.bodyStrong),
                      if (sub != null)
                        SmashLabel(
                          sub,
                          style: SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                SmashLabel(
                  '$fulfilled / $guaranteed',
                  style: SmashText.tabular(SmashText.bodyStrong),
                ),
                const SizedBox(width: SmashSpacing.sm),
                SmashBadge(
                  label: short ? '$shortfall회 부족' : '충족',
                  tone: short ? SmashBadgeTone.warning : SmashBadgeTone.success,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 미달, 타조참

  List<Widget> _shortfallTab(AttendanceViewState st) {
    final s = st.shortfall;
    if (s.status == LoadStatus.failed) {
      return [_failure(s, '미달 부원을 불러오지 못했어요', _n.retryShortfall)];
    }
    if (s.data == null) return [_loading('미달 부원을 불러오고 있어요')];
    if (s.data!.isEmpty) {
      return [
        SmashPanel(
          child: SmashStateMessage(
            icon: Icons.check_circle_outline,
            title: '${st.month}월에는 못 채운 부원이 없어요',
            message: '모든 부원이 보장 횟수를 채웠어요.',
            liveRegion: true,
          ),
        ),
      ];
    }
    return [
      SmashSectionHeader(title: '못 채운 부원 ${s.data!.length}명'),
      for (final m in s.data!)
        _memberRow(
          m.name,
          m.fulfilled,
          m.guaranteed,
          m.shortfall,
          sub: m.groupLabel,
        ),
    ];
  }

  List<Widget> _otherTab(AttendanceViewState st) {
    final s = st.otherGroup;
    if (s.status == LoadStatus.failed) {
      return [_failure(s, '타조참 기록을 불러오지 못했어요', _n.retryOtherGroup)];
    }
    if (s.data == null) return [_loading('타조참 기록을 불러오고 있어요')];
    if (s.data!.isEmpty) {
      return [
        SmashPanel(
          child: SmashStateMessage(
            icon: Icons.swap_horiz,
            title: '${st.month}월에는 타조참 기록이 없어요',
            message: '다른 조 활동에 참여한 부원이 없어요.',
            liveRegion: true,
          ),
        ),
      ];
    }
    return [
      SmashSectionHeader(title: '타조참 ${s.data!.length}명'),
      for (final m in s.data!)
        Padding(
          padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
          child: SmashPanel(
            child: Semantics(
              container: true,
              label:
                  '${m.name}, ${m.count}회, ${[for (final a in m.activities) '${a.date} ${a.groupLabel}'].join(', ')}',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SmashLabel(
                            m.name,
                            style: SmashText.bodyStrong,
                          ),
                        ),
                        SmashLabel(
                          '${m.count}회',
                          style: SmashText.tabular(SmashText.bodyStrong),
                        ),
                      ],
                    ),
                    const SizedBox(height: SmashSpacing.xs),
                    for (final a in m.activities)
                      SmashLabel(
                        '${_shortDate(a.date)} · ${a.groupLabel}',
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
        ),
    ];
  }

  String _shortDate(String text) {
    final d = parseServerDay(text);
    return d == null ? text : dayShort(d);
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(attendanceViewProvider);
    final body = switch (st.tab) {
      AttendanceTab.group => _groupTab(st),
      AttendanceTab.shortfall => _shortfallTab(st),
      AttendanceTab.otherGroup => _otherTab(st),
    };
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '출석 현황',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [
              _monthHeader(st),
              const SizedBox(height: SmashSpacing.md),
              SmashSegmentedControl<AttendanceTab>(
                semanticLabel: '보기 고르기',
                selected: st.tab,
                onChanged: _n.selectTab,
                segments: const [
                  SmashSegment(value: AttendanceTab.group, label: '조별'),
                  SmashSegment(value: AttendanceTab.shortfall, label: '미달'),
                  SmashSegment(value: AttendanceTab.otherGroup, label: '타조참'),
                ],
              ),
              const SizedBox(height: SmashSpacing.md),
              ...body,
            ],
          ),
        ),
      ),
    );
  }
}
