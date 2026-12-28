import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/radius.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/carryover_candidate_model.dart';
import '../model/guarantee_period.dart';
import '../provider/activity_provider.dart';

/// 서버가 준 날짜("2026-12-20")를 "12월 20일 (토)"로 바꾼다. 요일은 날짜로 계산한다 (시각은 만들지 않는다).
/// 날짜를 읽지 못하면 받은 글자를 그대로 돌려준다.
String carryoverDateLabel(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return date;
  return '${d.month}월 ${d.day}일 (${_weekdayShort(d)})';
}

/// 스크린리더가 읽는 날짜 ("12월 20일 토요일")
String carryoverDateSpoken(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return date;
  return '${d.month}월 ${d.day}일 ${_weekdayShort(d)}요일';
}

/// 이월할 수 있는 범위를 부르는 말. 이월은 활동이 든 보장 기간 안에서만 된다 (서버 규칙).
///
/// - 회차 안: 그 활동 기간의 날짜 범위. 회차가 일부를 덮은 달의 남은 구간도 달 전체가 아니므로 날짜 범위이다
/// - 회차가 없는 달: "같은 달 안에서"
/// - 기간을 받지 못했으면(null): 달이라고 단정하지 않는다
String carryoverScope(GuaranteePeriod? period, String activityDate) {
  if (period == null) return '같은 활동 기간 안에서';
  if (period.isWholeMonth) return '같은 달 안에서';
  final reference = DateTime.tryParse(activityDate) ?? period.start;
  return '${GuaranteePeriodText.range(period, reference)} 안에서';
}

/// 앞으로 있을 날을 골랐을 때 확정 전에 보이는 안내
String carryoverAheadNotice(String date) {
  final d = DateTime.tryParse(date);
  final day = d == null ? date : '${d.month}월 ${d.day}일';
  return '$day 활동을 미리 쓰는 거예요. 그날은 정규 참여를 할 수 없어요.';
}

/// 화면을 연 사이 활동 기간이 바뀌어 서버가 거절했을 때의 안내
const carryoverPeriodChanged = '활동 기간이 바뀌어서 이 날짜로는 이월할 수 없어요. 날짜를 다시 확인해 주세요.';

String _weekdayShort(DateTime d) => '월화수목금토일'[d.weekday - 1];

/// 갤러리와 테스트가 시트 안의 상태(고른 후보, 확정 중, 확정 실패 문구)를 서버 없이 보이려고 미리 넣는 값
class CarryoverSheetPreset {
  const CarryoverSheetPreset({
    this.selected,
    this.submitting = false,
    this.error,
  });

  /// 고른 후보의 날짜 (yyyy-MM-dd)
  final String? selected;
  final bool submitting;
  final String? error;
}

/// 이월 시트를 연다. 이월을 확정하면 true, 그 밖에는(닫기, 확정 전에 나감) false를 돌려준다 (닫으면 서버를 부르지 않는다).
///
/// - 순서: 후보를 불러온다 → 하나를 고른다(선택 표시) → "이월하기"를 눌러야 확정한다. 서버 호출은 예전과 같다
///   (후보 조회 GET carryover-candidates, 확정 POST participation의 type=CARRYOVER와 대상).
///   대상은 활동이 있는 날이면 targetActivityId, 아직 활동이 없는 예정 날짜이면 targetDate로 보낸다
/// - 조 이름([groupLabel])은 머리에 한 번만 보이고, 후보는 "앞으로 있을 활동"(FUTURE)과 "참여하지 못한 활동"(PAST_ABSENT) 두 묶음이다.
///   한쪽이 비면 그 묶음의 제목은 없다. 앞으로 있을 날을 고르면 그날은 정규 참여를 할 수 없다고 미리 알린다
/// - 확정하는 동안은 버튼과 선택 줄이 잠기고 시트는 닫히지 않는다. 확정에 실패하면 시트를 닫지 않고 시트 안에 알린다
///   (이월할 수 없는 날짜이면 후보를 다시 불러온다)
Future<bool> showCarryoverSheet(
  BuildContext context, {
  required int activityId,
  required String activityDate,
  required String groupLabel,
  CarryoverSheetPreset? preset,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '이월할 날짜를 골라 주세요',
    enableDrag: false,
    builder: (_) => _CarryoverSheet(
      activityId: activityId,
      activityDate: activityDate,
      groupLabel: groupLabel,
      preset: preset,
    ),
  );
  return result == true;
}

class _CarryoverSheet extends ConsumerStatefulWidget {
  const _CarryoverSheet({
    required this.activityId,
    required this.activityDate,
    required this.groupLabel,
    this.preset,
  });

  final int activityId;

  /// 응답하려는 활동의 날짜 (서버 값). 이 날이 든 보장 기간 안에서 이월한다
  final String activityDate;
  final String groupLabel;
  final CarryoverSheetPreset? preset;

  @override
  ConsumerState<_CarryoverSheet> createState() => _CarryoverSheetState();
}

class _CarryoverSheetState extends ConsumerState<_CarryoverSheet> {
  /// 고른 후보의 날짜. 예정 날짜에는 활동 id가 없어서 날짜로 가린다
  late String? _selected = widget.preset?.selected;
  bool _loaded = false;
  GuaranteePeriod? _period;
  late bool _submitting = widget.preset?.submitting ?? false;
  late String? _error = widget.preset?.error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loaded = false;
      // 미리 넣은 상태(갤러리)는 처음 한 번 그대로 보인다
      if (widget.preset == null) _error = null;
    });
    final notifier = ref.read(activityProvider.notifier);
    final (_, period) = await (
      notifier.loadCarryoverCandidates(widget.activityId),
      notifier.guaranteePeriodOf(widget.activityDate),
    ).wait;
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _period = period;
    });
    // 다시 불러온 목록에 없는 날짜는 선택에서 뺀다
    final stillThere = ref
        .read(activityProvider)
        .carryoverCandidates
        .any((c) => c.date == _selected);
    if (!stillThere) setState(() => _selected = null);
  }

  Future<void> _confirm() async {
    final target = ref
        .read(activityProvider)
        .carryoverCandidates
        .where((c) => c.date == _selected)
        .firstOrNull;
    if (target == null || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final failure = await ref
        .read(activityProvider.notifier)
        .participate(
          activityId: widget.activityId,
          type: 'CARRYOVER',
          targetActivityId: target.targetActivityId,
          targetDate: target.targetActivityId == null ? target.date : null,
          announce: false,
        );
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = failure.message;
    });
    if (failure.code == 'INVALID_CARRYOVER_TARGET') {
      // 서버가 후보로 인정하지 않는다: 후보와 기간을 다시 받아 맞춘다. 그 사이 기간이 바뀌었으면 그 이유를 알린다
      final before = _period;
      await _load();
      if (!mounted) return;
      final after = _period;
      final changed = before != null && after != null && !before.sameAs(after);
      setState(
        () => _error = changed ? carryoverPeriodChanged : failure.message,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidates = ref.watch(
      activityProvider.select((s) => s.carryoverCandidates),
    );
    final loading =
        !_loaded ||
        ref.watch(activityProvider.select((s) => s.isLoadingCandidates));
    final failed = ref.watch(
      activityProvider.select((s) => s.candidatesFailed),
    );

    final future = candidates.where((c) => c.isFuture).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final past = candidates.where((c) => !c.isFuture).toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    final scope = carryoverScope(_period, widget.activityDate);

    Widget body;
    if (loading) {
      body = const _CandidateSkeleton();
    } else if (failed) {
      body = SmashStateMessage(
        icon: Icons.error_outline,
        title: '이월할 활동을 불러오지 못했어요',
        actionLabel: '다시 시도',
        onAction: _load,
        liveRegion: true,
      );
    } else if (candidates.isEmpty) {
      body = SmashStateMessage(
        icon: Icons.event_busy_outlined,
        title: '이월할 수 있는 활동이 없어요',
        message: '$scope 놓친 활동이나 앞으로 있을 활동이 있을 때 이월할 수 있어요',
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (future.isNotEmpty)
            _Group(
              title: '앞으로 있을 활동',
              items: future,
              selected: _selected,
              locked: _submitting,
              onSelect: (date) => setState(() {
                _selected = date;
                _error = null;
              }),
            ),
          if (future.isNotEmpty && past.isNotEmpty)
            const SizedBox(height: SmashSpacing.md),
          if (past.isNotEmpty)
            _Group(
              title: '참여하지 못한 활동',
              items: past,
              selected: _selected,
              locked: _submitting,
              onSelect: (date) => setState(() {
                _selected = date;
                _error = null;
              }),
            ),
          if (future.any((c) => c.date == _selected)) ...[
            const SizedBox(height: SmashSpacing.md),
            Semantics(
              liveRegion: true,
              child: SmashInlineNotice(
                message: carryoverAheadNotice(_selected!),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: SmashSpacing.md),
            SmashInlineNotice(tone: SmashNoticeTone.warning, message: _error!),
          ],
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '이월하기',
            isLoading: _submitting,
            onPressed: _selected == null || _submitting ? null : _confirm,
          ),
        ],
      );
    }

    return PopScope(
      // 확정하는 동안은 닫히지 않는다 (결과를 보지 못하고 나가지 않도록)
      canPop: !_submitting,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SmashBadge(label: widget.groupLabel),
              // 기간을 받기 전에는 비워 둔다 (문구가 바뀌며 깜빡이지 않게)
              if (!loading)
                SmashLabel('$scope 보충할 수 있어요', style: SmashText.caption),
            ],
          ),
          const SizedBox(height: SmashSpacing.md),
          // 실패 안내가 후보 목록 없이 단독으로 나올 때도 오류가 보이게 한다
          if (_error != null && (loading || failed || candidates.isEmpty)) ...[
            SmashInlineNotice(tone: SmashNoticeTone.warning, message: _error!),
            const SizedBox(height: SmashSpacing.md),
          ],
          body,
        ],
      ),
    );
  }
}

/// 한 묶음의 제목과 후보 줄들
class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.items,
    required this.selected,
    required this.locked,
    required this.onSelect,
  });

  final String title;
  final List<CarryoverCandidate> items;
  final String? selected;
  final bool locked;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel(
            title,
            style: SmashText.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: SmashColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: SmashSpacing.sm),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: SmashSpacing.sm),
          _CandidateRow(
            label: carryoverDateLabel(items[i].date),
            spoken: carryoverDateSpoken(items[i].date),
            selected: items[i].date == selected,
            enabled: !locked,
            onTap: () => onSelect(items[i].date),
          ),
        ],
      ],
    );
  }
}

/// 후보 한 줄: 연한 회색 면, 고르면 연한 주색 면과 체크 아이콘(색뿐 아니라 아이콘과 굵은 글자로도 구분한다)
class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.label,
    required this.spoken,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String spoken;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  static const double minHeight = 56;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: SmashPressable(
        onPressed: enabled ? onTap : null,
        borderRadius: SmashRadius.circular(SmashRadius.md),
        minSize: const Size(SmashSpacing.minTouchTarget, minHeight),
        semanticLabel: selected ? '$spoken, 선택됨' : spoken,
        builder: (context, states) {
          final pressed = states.contains(WidgetState.pressed);
          final focused = states.contains(WidgetState.focused);
          return Container(
            constraints: const BoxConstraints(minHeight: minHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: SmashSpacing.md,
              vertical: SmashSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? SmashColors.brandTint
                  : pressed
                  ? SmashColors.fillDisabled
                  : SmashColors.background,
              borderRadius: SmashRadius.circular(SmashRadius.md),
            ),
            foregroundDecoration: (selected || focused)
                ? BoxDecoration(
                    borderRadius: SmashRadius.circular(SmashRadius.md),
                    border: Border.all(color: SmashColors.brand, width: 2),
                  )
                : null,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 22,
                    color: selected ? SmashColors.brand : SmashColors.border,
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                Expanded(
                  child: SmashLabel(
                    label,
                    style: (selected ? SmashText.bodyStrong : SmashText.body)
                        .copyWith(
                          color: selected
                              ? SmashColors.brandDeep
                              : SmashColors.text,
                        ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 후보를 불러오는 동안의 자리 표시
class _CandidateSkeleton extends StatelessWidget {
  const _CandidateSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '이월할 활동을 불러오고 있어요',
      child: ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: Column(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(height: SmashSpacing.sm),
                const SmashSkeleton(
                  height: _CandidateRow.minHeight,
                  radius: SmashRadius.md,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
