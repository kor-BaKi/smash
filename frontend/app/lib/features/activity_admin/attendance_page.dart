import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../home/model/attendance_model.dart';
import '../home/model/guarantee_period.dart';
import '../home/provider/guarantee_revision.dart';
import 'activity_day_model.dart';
import 'attendance_provider.dart';

/// 출석 현황: 보장 기간을 고르고 조별 충족, 남은 횟수(끝난 기간이면 미달), 타조참 기록을 본다 (읽기 전용).
///
/// - 기간: 서버의 오늘이 든 기간에서 시작하고 이전/다음 기간 단추로 옮긴다. 오늘이 든 기간보다 뒤로는 가지 않는다
/// - 옮기는 동안은 보던 내용을 그대로 두고, 오래 걸리면 흐려진다. 다 받으면 기간과 내용이 한꺼번에 바뀐다
/// - 기간이 끝나기 전에는 "미달"이라고 하지 않는다. 미달은 서버가 `isFinalShortfall`로 알려 준 부원만이다
/// - 부원은 남은 횟수가 많은 순, 같으면 이름순. 학번은 서버가 출석 응답에 주지 않아 보이지 않는다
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

  Widget _periodHeader(AttendanceViewState st, GuaranteePeriod period) {
    final today = st.today ?? period.start;
    final status = period.ended ? '끝난 기간' : '지금 진행 중인 기간';
    return SmashPanel(
      child: Row(
        children: [
          SmashIconButton(
            icon: Icons.chevron_left,
            semanticLabel: '이전 기간',
            onPressed: () => _n.move(-1),
          ),
          Expanded(
            child: Semantics(
              header: true,
              liveRegion: true,
              label:
                  '${GuaranteePeriodText.name(period, today)}, ${GuaranteePeriodText.spokenRange(period, today)}, $status',
              excludeSemantics: true,
              child: Column(
                children: [
                  SmashLabel(
                    GuaranteePeriodText.name(period, today),
                    style: SmashText.tabular(SmashText.heading),
                    textAlign: TextAlign.center,
                  ),
                  SmashLabel(
                    GuaranteePeriodText.range(period, today),
                    style: SmashText.tabular(SmashText.caption),
                    textAlign: TextAlign.center,
                  ),
                  SmashLabel(
                    status,
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          SmashIconButton(
            icon: Icons.chevron_right,
            semanticLabel: '다음 기간',
            onPressed: st.canGoNext ? () => _n.move(1) : null,
          ),
        ],
      ),
    );
  }

  /// 받는 동안 보던 내용을 그대로 두고, 0.4초쯤 넘게 걸릴 때만 흐리게 한다 (빨리 오면 아무 변화도 없다)
  Widget _steady({required bool waiting, required Widget child}) =>
      AnimatedOpacity(
        opacity: waiting ? 0.5 : 1,
        duration: Duration(milliseconds: waiting ? 700 : 100),
        curve: waiting ? const Interval(0.6, 1) : Curves.linear,
        child: child,
      );

  Widget _failure(Object? error, String title, VoidCallback retry) =>
      SmashPanel(
        child: SmashStateMessage(
          icon: Icons.error_outline,
          title: title,
          message: ErrorMessages.of(error),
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

  List<Widget> _groupTab(AttendanceViewState st, GuaranteePeriod period) {
    final g = st.group;
    return [
      const SmashSectionHeader(title: '조 고르기'),
      Wrap(
        spacing: SmashSpacing.sm,
        runSpacing: SmashSpacing.sm,
        children: [
          for (final item in st.groups)
            SmashChip(
              label: item.label,
              selected: item.id == st.selectedGroupId,
              onPressed: () => _n.selectGroup(item.id),
            ),
        ],
      ),
      const SizedBox(height: SmashSpacing.md),
      if (g.status == LoadStatus.failed)
        _failure(g.error, '조별 현황을 불러오지 못했어요', _n.retryGroup)
      else if (g.data == null)
        _loading('조별 현황을 불러오고 있어요')
      else
        ..._groupBody(g.data!, period),
    ];
  }

  List<Widget> _groupBody(GroupAttendance a, GuaranteePeriod period) {
    if (a.members.isEmpty) {
      return [
        const SmashPanel(
          child: SmashStateMessage(
            icon: Icons.person_off_outlined,
            title: '이 조에는 부원이 없어요',
            message: '이 기간에 보여 드릴 출석이 없어요.',
            liveRegion: true,
          ),
        ),
      ];
    }
    final left = a.members.where((m) => m.remaining > 0).length;
    final finals = a.members.where((m) => m.isFinalShortfall).length;
    return [
      SmashSectionHeader(title: '${a.groupLabel} · 보장 ${a.guaranteedCount}회'),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.md,
          0,
          SmashSpacing.md,
          SmashSpacing.sm,
        ),
        child: SmashLabel(
          a.guaranteedCount == 0
              ? '이 기간에는 채울 정규 활동이 없어요'
              : finals > 0
              ? '미달 $finals명'
              : left > 0
              ? '남은 횟수가 있는 부원 $left명'
              : '모두 채웠어요',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ),
      for (final m in a.members)
        _memberRow(
          m.name,
          fulfilled: m.fulfilled,
          guaranteed: m.guaranteed,
          remaining: m.remaining,
          isFinal: m.isFinalShortfall,
        ),
    ];
  }

  Widget _memberRow(
    String name, {
    required int fulfilled,
    required int guaranteed,
    required int remaining,
    required bool isFinal,
    String? sub,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: Semantics(
        container: true,
        label: [
          name,
          ?sub,
          '보장 $guaranteed회 중 $fulfilled회 충족',
          '남은 $remaining회',
          if (isFinal) '미달',
        ].join(', '),
        excludeSemantics: true,
        child: SmashPanel(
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
                    const SizedBox(height: SmashSpacing.xs),
                    Wrap(
                      spacing: SmashSpacing.sm,
                      children: [
                        SmashLabel(
                          '충족 $fulfilled / 보장 $guaranteed',
                          style: SmashText.tabular(SmashText.caption),
                        ),
                        SmashLabel(
                          '남은 $remaining회',
                          style: SmashText.tabular(
                            SmashText.caption.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isFinal) ...[
                const SizedBox(width: SmashSpacing.sm),
                const SmashBadge(label: '미달', tone: SmashBadgeTone.danger),
              ] else if (guaranteed > 0 && remaining == 0) ...[
                const SizedBox(width: SmashSpacing.sm),
                const SmashBadge(label: '충족', tone: SmashBadgeTone.success),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 남은 횟수(미달), 타조참

  List<Widget> _shortfallTab(AttendanceViewState st, GuaranteePeriod period) {
    final s = st.shortfall;
    if (s.status == LoadStatus.failed) {
      return [_failure(s.error, '부원의 남은 횟수를 불러오지 못했어요', _n.retryShortfall)];
    }
    if (s.data == null) return [_loading('부원의 남은 횟수를 불러오고 있어요')];
    final list = s.data!;
    if (list.isEmpty) {
      return [
        SmashPanel(
          child: SmashStateMessage(
            icon: Icons.check_circle_outline,
            title: period.ended ? '미달 부원이 없어요' : '남은 횟수가 있는 부원이 없어요',
            message: '이 기간에 더 채울 횟수가 남은 부원이 없어요.',
            liveRegion: true,
          ),
        ),
      ];
    }
    return [
      SmashSectionHeader(
        title: list.any((m) => m.isFinalShortfall)
            ? '미달 부원 ${list.length}명'
            : '남은 횟수가 있는 부원 ${list.length}명',
      ),
      for (final m in list)
        _memberRow(
          m.name,
          fulfilled: m.fulfilled,
          guaranteed: m.guaranteed,
          remaining: m.remaining,
          isFinal: m.isFinalShortfall,
          sub: m.groupLabel,
        ),
    ];
  }

  List<Widget> _otherTab(AttendanceViewState st) {
    final s = st.otherGroup;
    if (s.status == LoadStatus.failed) {
      return [_failure(s.error, '타조참 기록을 불러오지 못했어요', _n.retryOtherGroup)];
    }
    if (s.data == null) return [_loading('타조참 기록을 불러오고 있어요')];
    if (s.data!.isEmpty) {
      return [
        const SmashPanel(
          child: SmashStateMessage(
            icon: Icons.swap_horiz,
            title: '이 기간에는 타조참 기록이 없어요',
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

  List<Widget> _content(AttendanceViewState st) {
    final period = st.period;
    if (period == null) {
      return [
        switch (st.phase) {
          LoadStatus.loading => _loading('출석 현황을 불러오고 있어요'),
          LoadStatus.failed => _failure(st.error, '출석 현황을 불러오지 못했어요', _n.start),
          LoadStatus.ready => const SmashPanel(
            child: SmashStateMessage(
              icon: Icons.groups_outlined,
              title: '조가 아직 없어요',
              message: '조를 만들면 출석 현황을 볼 수 있어요.',
              liveRegion: true,
            ),
          ),
        },
      ];
    }
    return [
      _periodHeader(st, period),
      const SizedBox(height: SmashSpacing.md),
      SmashSegmentedControl<AttendanceTab>(
        semanticLabel: '보기 고르기',
        selected: st.tab,
        onChanged: _n.selectTab,
        segments: [
          const SmashSegment(value: AttendanceTab.group, label: '조별'),
          SmashSegment(
            value: AttendanceTab.shortfall,
            label: period.ended ? '미달' : '남은 횟수',
          ),
          const SmashSegment(value: AttendanceTab.otherGroup, label: '타조참'),
        ],
      ),
      const SizedBox(height: SmashSpacing.md),
      _steady(
        waiting: st.moving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: switch (st.tab) {
            AttendanceTab.group => _groupTab(st, period),
            AttendanceTab.shortfall => _shortfallTab(st, period),
            AttendanceTab.otherGroup => _otherTab(st),
          },
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(guaranteeRevisionProvider, (_, _) => _n.refresh());
    ref.listen(attendanceViewProvider.select((s) => s.moveFailures), (_, _) {
      showSmashSnackBar(
        context,
        '기간을 옮기지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
    });
    final st = ref.watch(attendanceViewProvider);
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
            children: _content(st),
          ),
        ),
      ),
    );
  }
}
