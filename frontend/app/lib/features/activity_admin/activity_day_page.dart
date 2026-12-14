import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../home/model/activity_admin_model.dart';
import '../home/page/participation_sheet.dart';
import 'activity_confirm_sheet.dart';
import 'activity_day_model.dart';
import 'activity_day_provider.dart';
import 'activity_photos_page.dart';

/// 갤러리에서 확인 시트나 안내를 바로 보이려는 값 (앱에서는 쓰지 않는다)
class ActivityDayPreset {
  const ActivityDayPreset({
    this.openConfirm,
    this.snack,
    this.openRecord = false,
  });

  /// 열자마자 첫 활동의 참여 현황 시트를 연다
  final bool openRecord;

  /// 열자마자 첫 활동의 확인 시트를 연다: 'cancel', 'restore', 'toFree', 'toRegular'
  final String? openConfirm;
  final String? snack;
}

/// 운영 탭의 "날짜별 활동 관리": 한 날짜의 활동을 보고, 취소와 복구, 정규와 자유 전환, 사진, 참여 현황으로 간다.
///
/// - 처음에는 서버가 정한 오늘이 열린다. 위쪽에서 하루씩, 한 주 안에서, 달력으로 날짜를 옮기고 "오늘로" 돌아온다
/// - 활동마다 카드: 시간과 조, 정규/자유와 취소됨(아이콘과 글자), 응답 인원. 취소된 활동은 흐리게 보이고 복구만 할 수 있다
/// - 취소, 복구, 유형 전환은 확인 시트에서 영향을 알리고 확인을 받은 뒤에만 서버에 보낸다. 처리 중에는 그 활동의 단추가 잠긴다
/// - 서버에 보내는 값은 토글이 아니라 정한 값이라 실패 뒤에 서버 값을 다시 받아 화면을 맞춘다
/// - 입력창이 없어서 나가기 보호(SmashLeaveGuard)는 쓰지 않는다 (잃을 작업 내용이 없다)
class ActivityDayPage extends ConsumerStatefulWidget {
  const ActivityDayPage({super.key, this.preset});

  final ActivityDayPreset? preset;

  @override
  ConsumerState<ActivityDayPage> createState() => _ActivityDayPageState();
}

class _ActivityDayPageState extends ConsumerState<ActivityDayPage>
    with WidgetsBindingObserver {
  bool _presetShown = false;

  ActivityDayNotifier get _notifier => ref.read(activityDayProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notifier.load();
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

  String _title(ActivitySummaryItem a) => '${a.groupLabel} 활동';

  // ------------------------------------------------------------ 동작

  Future<void> _cancel(ActivitySummaryItem a) async {
    final ok = await showActivityConfirmSheet(
      context,
      cancelActivityConfirm(_title(a)),
    );
    if (!ok || !mounted) return;
    _report(await _notifier.setCancelled(a.activityId, true), '활동을 취소했어요.');
  }

  Future<void> _restore(ActivitySummaryItem a) async {
    final ok = await showActivityConfirmSheet(
      context,
      restoreActivityConfirm(_title(a)),
    );
    if (!ok || !mounted) return;
    _report(await _notifier.setCancelled(a.activityId, false), '활동을 복구했어요.');
  }

  Future<void> _switchType(ActivitySummaryItem a) async {
    final data = a.isFree
        ? toRegularConfirm(_title(a))
        : toFreeConfirm(_title(a));
    final ok = await showActivityConfirmSheet(context, data);
    if (!ok || !mounted) return;
    _report(
      await _notifier.setType(a.activityId, a.otherType),
      a.isFree ? '정규 활동으로 바꿨어요.' : '자유 활동으로 바꿨어요.',
    );
  }

  void _report(DayActionResult result, String done) {
    if (!mounted) return;
    switch (result) {
      case DayActionResult.done:
        _toast(done);
      case DayActionResult.doneAfterError:
        _toast('응답이 늦었지만 서버를 다시 확인했어요. 이미 바뀌어 있어요.');
      case DayActionResult.failed:
        _toast(
          ref.read(activityDayProvider).lastMessage ??
              '바꾸지 못했어요. 서버의 활동은 그대로예요. 잠시 후 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
      case DayActionResult.unverified:
        _toast(
          '바꾸지 못했어요. 서버 상태를 확인하지 못했으니 당겨서 새로고침해 주세요.',
          tone: SmashSnackTone.error,
        );
      case DayActionResult.ignored:
        break;
    }
  }

  Future<void> _pickDate(ActivityDayState state) async {
    final base = state.selectedDate ?? state.serverToday ?? DateTime.now();
    final today = state.serverToday ?? base;
    final picked = await showSmashDatePicker(
      context: context,
      firstDate: DateTime(today.year - 2, 1, 1),
      lastDate: DateTime(today.year + 1, 12, 31),
      initialDate: base,
      today: today,
      title: '날짜 고르기',
    );
    if (picked != null && mounted) _notifier.openDate(picked);
  }

  /// "12월 10일 목 1-3시" (취소된 활동은 뒤에 "취소됨")
  String _recordTitle(ActivitySummaryItem a) =>
      a.isCancelled ? '${a.title} · 취소됨' : a.title;

  void _openRecord(ActivitySummaryItem a) {
    showActivityRecordSheet(
      context,
      activityId: a.activityId,
      title: _recordTitle(a),
    );
  }

  void _openPhotos(ActivitySummaryItem a) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivityPhotosPage(
          activityId: a.activityId,
          activityTitle: a.title,
        ),
      ),
    );
  }

  void _openPresetOnce(ActivityDayState state) {
    if (!_presetShown &&
        (widget.preset?.openRecord ?? false) &&
        state.phase == DayPhase.ready &&
        state.activities.isNotEmpty) {
      _presetShown = true;
      final first = state.activities.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openRecord(first);
      });
      return;
    }
    final kind = widget.preset?.openConfirm;
    if (_presetShown ||
        kind == null ||
        state.phase != DayPhase.ready ||
        state.activities.isEmpty) {
      return;
    }
    _presetShown = true;
    final a = state.activities.firstWhere(
      (x) => switch (kind) {
        'restore' => x.isCancelled,
        'toRegular' => x.isFree && !x.isCancelled,
        _ => !x.isCancelled && !x.isFree,
      },
      orElse: () => state.activities.first,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final data = switch (kind) {
        'restore' => restoreActivityConfirm(_title(a)),
        'toFree' => toFreeConfirm(_title(a)),
        'toRegular' => toRegularConfirm(_title(a)),
        _ => cancelActivityConfirm(_title(a)),
      };
      await showActivityConfirmSheet(context, data);
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _dateHeader(ActivityDayState state) {
    final date = state.selectedDate;
    final large = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.3;
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SmashIconButton(
                icon: Icons.chevron_left,
                semanticLabel: '하루 전',
                onPressed: date == null
                    ? null
                    : () => _notifier.openDate(addDays(date, -1)),
              ),
              Expanded(
                child: Column(
                  children: [
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: SmashLabel(
                        date == null ? '날짜를 확인하고 있어요' : dayHeading(date),
                        style: SmashText.heading,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (state.isToday)
                      const Padding(
                        padding: EdgeInsets.only(top: SmashSpacing.xs),
                        child: SmashBadge(
                          label: '오늘',
                          tone: SmashBadgeTone.info,
                          showIcon: false,
                        ),
                      ),
                  ],
                ),
              ),
              SmashIconButton(
                icon: Icons.chevron_right,
                semanticLabel: '하루 뒤',
                onPressed: date == null
                    ? null
                    : () => _notifier.openDate(addDays(date, 1)),
              ),
            ],
          ),
          if (date != null && !large) ...[
            const SizedBox(height: SmashSpacing.sm),
            _WeekStrip(
              days: weekOf(date),
              selected: date,
              today: state.serverToday,
              onSelect: _notifier.openDate,
            ),
          ],
          const SizedBox(height: SmashSpacing.sm),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            children: [
              SmashButton(
                label: '날짜 고르기',
                icon: Icons.calendar_month_outlined,
                variant: SmashButtonVariant.secondary,
                size: SmashButtonSize.medium,
                expanded: false,
                onPressed: () => _pickDate(state),
              ),
              if (!state.isToday)
                SmashButton(
                  label: '오늘로',
                  icon: Icons.today_outlined,
                  variant: SmashButtonVariant.text,
                  size: SmashButtonSize.medium,
                  expanded: false,
                  onPressed: _notifier.openToday,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(ActivitySummaryItem a, bool busy, ActivityDayState day) {
    final cancelled = a.isCancelled;
    return Opacity(
      opacity: cancelled ? 0.72 : 1,
      child: SmashPanel(
        child: Semantics(
          container: true,
          label: [
            a.groupLabel,
            if (cancelled) '취소된 활동',
            a.isFree ? '자유 활동' : '정규 활동',
            if (day.isPast) '지난 활동',
            '응답 ${a.respondedCount}명, 참여 ${a.participatingCount}명, 불참 ${a.absentCount}명',
          ].join(', '),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: SmashSpacing.sm,
                  runSpacing: SmashSpacing.xs,
                  children: [
                    SmashLabel(a.groupLabel, style: SmashText.heading),
                    if (cancelled)
                      const SmashBadge(
                        label: '취소됨',
                        tone: SmashBadgeTone.warning,
                      ),
                    SmashBadge(
                      label: a.isFree ? '자유 활동' : '정규 활동',
                      tone: a.isFree
                          ? SmashBadgeTone.neutral
                          : SmashBadgeTone.info,
                      showIcon: false,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SmashSpacing.sm),
              ExcludeSemantics(
                child: Row(
                  children: [
                    const Icon(
                      Icons.how_to_reg_outlined,
                      size: 18,
                      color: SmashColors.textSecondary,
                    ),
                    const SizedBox(width: SmashSpacing.xs),
                    Expanded(
                      child: SmashLabel(
                        '응답 ${a.respondedCount}명 (참여 ${a.participatingCount}, 불참 ${a.absentCount})',
                        style: SmashText.tabular(
                          SmashText.body.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!day.canChange) ...[
                const SizedBox(height: SmashSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.lock_outline,
                        size: 16,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.xs),
                    Expanded(
                      child: SmashLabel(
                        day.isPast
                            ? '지난 활동은 바꿀 수 없어요.'
                            : '오늘 날짜를 확인하지 못해서 지금은 바꿀 수 없어요. 아래로 당겨서 새로고침해 주세요.',
                        style: SmashText.caption.copyWith(
                          color: SmashColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (busy) ...[
                const SizedBox(height: SmashSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: SmashLabel(
                    '처리하는 중이에요',
                    style: SmashText.caption.copyWith(
                      color: SmashColors.brandDeep,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: SmashSpacing.sm),
              Wrap(
                spacing: SmashSpacing.sm,
                runSpacing: SmashSpacing.sm,
                children: [
                  if (cancelled && day.canChange)
                    SmashButton(
                      label: '활동 복구',
                      icon: Icons.undo,
                      size: SmashButtonSize.medium,
                      expanded: false,
                      onPressed: busy ? null : () => _restore(a),
                    ),
                  SmashButton(
                    label: '참여 현황',
                    icon: Icons.groups_outlined,
                    variant: SmashButtonVariant.secondary,
                    size: SmashButtonSize.medium,
                    expanded: false,
                    onPressed: busy ? null : () => _openRecord(a),
                  ),
                  SmashButton(
                    label: '사진',
                    icon: Icons.photo_library_outlined,
                    variant: SmashButtonVariant.secondary,
                    size: SmashButtonSize.medium,
                    expanded: false,
                    onPressed: busy ? null : () => _openPhotos(a),
                  ),
                  if (!cancelled && day.canChange)
                    SmashButton(
                      label: a.isFree ? '정규 활동으로 바꾸기' : '자유 활동으로 바꾸기',
                      icon: Icons.swap_horiz,
                      variant: SmashButtonVariant.text,
                      size: SmashButtonSize.medium,
                      expanded: false,
                      onPressed: busy ? null : () => _switchType(a),
                    ),
                  if (!cancelled && day.canChange)
                    SmashButton(
                      label: '활동 취소',
                      icon: Icons.event_busy_outlined,
                      variant: SmashButtonVariant.text,
                      size: SmashButtonSize.medium,
                      expanded: false,
                      onPressed: busy ? null : () => _cancel(a),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(ActivityDayState state) {
    const gap = SizedBox(height: SmashSpacing.md);
    switch (state.phase) {
      case DayPhase.loading:
        return [
          Semantics(
            container: true,
            label: '활동을 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 140),
                    SizedBox(height: SmashSpacing.md),
                    SmashSkeleton(height: 140),
                  ],
                ),
              ),
            ),
          ),
        ];
      case DayPhase.failed:
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: '활동을 불러오지 못했어요',
              message: ErrorMessages.of(state.loadError),
              actionLabel: '다시 시도',
              onAction: _notifier.retry,
              liveRegion: true,
            ),
          ),
        ];
      case DayPhase.ready:
        if (state.activities.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.event_busy_outlined,
                title: state.isFuture ? '아직 활동이 없어요' : '이 날은 활동이 없어요',
                message: state.isFuture
                    ? '활동은 그날이 되면 만들어져요. 그날 다시 확인해 주세요.'
                    : '다른 날짜를 골라 보세요.',
                liveRegion: true,
              ),
            ),
          ];
        }
        return [
          SmashSectionHeader(title: '활동 ${state.activities.length}개'),
          for (final a in state.activities) ...[
            _card(a, state.busyIds.contains(a.activityId), state),
            gap,
          ],
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(activityDayProvider);
    _openPresetOnce(state);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '날짜별 활동 관리',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _notifier.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [
              _dateHeader(state),
              const SizedBox(height: SmashSpacing.md),
              ..._body(state),
            ],
          ),
        ),
      ),
    );
  }
}

/// 한 주(월 ~ 일)의 날짜 칸. 고른 날짜는 굵은 테두리와 굵은 글자이고 서버의 오늘에는 "오늘" 글자가 붙는다
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.days,
    required this.selected,
    required this.today,
    required this.onSelect,
  });

  final List<DateTime> days;
  final DateTime selected;
  final DateTime? today;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(child: _cell(days[i])),
        ],
      ],
    );
  }

  Widget _cell(DateTime day) {
    final isSelected = sameDay(day, selected);
    final isToday = sameDay(day, today);
    return SmashPressable(
      onPressed: () => onSelect(day),
      semanticLabel:
          '${dayShort(day)}${isToday ? ', 오늘' : ''}${isSelected ? ', 선택됨' : ''}',
      borderRadius: BorderRadius.circular(6),
      minSize: const Size(36, 56),
      builder: (context, states) => DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? SmashColors.brandTintSoft : SmashColors.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? SmashColors.brand : SmashColors.line,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: SmashSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SmashLabel(
                weekdayShort(day),
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
              SmashLabel(
                '${day.day}',
                style: SmashText.tabular(
                  SmashText.bodyStrong.copyWith(
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? SmashColors.brandDeep
                        : SmashColors.text,
                  ),
                ),
              ),
              SmashLabel(
                isToday ? '오늘' : ' ',
                style: SmashText.caption.copyWith(
                  color: SmashColors.brand,
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
