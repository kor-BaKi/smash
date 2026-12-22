import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import 'free_period_messages.dart';
import 'free_period_models.dart';
import 'free_period_provider.dart';
import 'free_period_sheets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class FreePeriodPreset {
  const FreePeriodPreset({
    this.openAdd = false,
    this.addStart,
    this.addEnd,
    this.sheetError,
    this.openPeriodId,
    this.openDelete = false,
    this.snack,
  });

  /// 화면이 열리면 "기간 추가" 시트를 연다
  final bool openAdd;

  /// 추가 시트에 미리 넣는 날짜 (사전 검사 장면)
  final DateTime? addStart;
  final DateTime? addEnd;

  /// 시트가 열릴 때 이미 보이는 실패 문구 (오류 장면)
  final String? sheetError;

  /// 화면이 열리면 그 기간을 누른 것처럼 연다 (진행 중, 예정은 수정 시트, 지난 기간은 읽기 전용 시트)
  final int? openPeriodId;

  /// [openPeriodId]의 삭제 확인 시트를 바로 연다
  final bool openDelete;

  /// 화면이 열리면 띄우는 오류 토스트
  final String? snack;
}

/// 자유활동 기간 설정: 자유활동으로 만들 날짜 범위를 보고, 추가하고, 고치고, 지운다.
///
/// - 기간은 "진행 중", "예정", "지난 기간"으로 나눠 보인다 (비는 구역은 숨긴다). 날짜 판단의 "오늘"은 서버의 오늘(응답 머리글)이다
/// - 추가는 앱바의 + 아이콘, 수정은 진행 중과 예정 기간을 눌러 연다. 지난 기간은 읽기 전용 시트에서 지울 수만 있다
/// - 삭제는 시트에서 확인한다. 쓰기 실패는 오류 코드별 문구를 토스트와 시트 안에 함께 보인다
/// - 서버가 판정하기 전에 시트 안에서 미리 알린다 (종료일이 시작일보다 앞, 지난 날짜, 겹침)
class FreePeriodAdminPage extends ConsumerStatefulWidget {
  const FreePeriodAdminPage({super.key, this.preset});

  final FreePeriodPreset? preset;

  @override
  ConsumerState<FreePeriodAdminPage> createState() =>
      _FreePeriodAdminPageState();
}

class _FreePeriodAdminPageState extends ConsumerState<FreePeriodAdminPage> {
  FreePeriodNotifier get _n => ref.read(freePeriodAdminProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _n.load();
      if (!mounted) return;
      final preset = widget.preset;
      if (preset == null) return;
      if (preset.snack != null) {
        showSmashSnackBar(context, preset.snack!, tone: SmashSnackTone.error);
      }
      if (preset.openAdd) {
        _add(fromPreset: true);
      } else if (preset.openPeriodId != null) {
        final period = ref
            .read(freePeriodAdminProvider)
            .periods
            .where((p) => p.id == preset.openPeriodId)
            .firstOrNull;
        if (period == null) return;
        if (preset.openDelete) {
          _confirmDelete(period, fromPreset: true);
        } else {
          _open(period, fromPreset: true);
        }
      }
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  /// 쓰기 하나: 실패하면 오류 토스트를 띄우고 문구를 돌려준다 (성공이면 성공 토스트를 띄우고 null)
  Future<String?> _run(
    Future<FreePeriodResult> Function() action,
    FreePeriodOp op,
    String success,
  ) async {
    final result = await action();
    if (!mounted) return null;
    if (result.ok) {
      _toast(success);
      return null;
    }
    final message = FreePeriodMessages.forError(result.error!, op);
    _toast(message, tone: SmashSnackTone.error);
    return message;
  }

  FreePeriodState get _state => ref.read(freePeriodAdminProvider);

  Future<void> _add({bool fromPreset = false}) async {
    final today = _state.today;
    if (today == null || _state.phase != FreePeriodPhase.ready) return;
    await showFreePeriodEditSheet(
      context,
      today: today,
      others: _state.periods,
      onSubmit: (s, e) =>
          _run(() => _n.add(s, e), FreePeriodOp.save, FreePeriodMessages.added),
      initialStart: fromPreset ? widget.preset?.addStart : null,
      initialEnd: fromPreset ? widget.preset?.addEnd : null,
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
  }

  Future<void> _open(FreePeriod period, {bool fromPreset = false}) async {
    final today = _state.today;
    if (today == null) return;
    final PeriodSheetOutcome? outcome;
    if (periodKindOf(period, today) == PeriodKind.past) {
      outcome = await showPastPeriodSheet(
        context,
        period: period,
        today: today,
      );
    } else {
      outcome = await showFreePeriodEditSheet(
        context,
        period: period,
        today: today,
        others: [
          for (final p in _state.periods)
            if (p.id != period.id) p,
        ],
        onSubmit: (s, e) => _run(
          () => _n.update(period.id, s, e),
          FreePeriodOp.save,
          FreePeriodMessages.saved,
        ),
        initialError: fromPreset ? widget.preset?.sheetError : null,
      );
    }
    if (!mounted || outcome != PeriodSheetOutcome.delete) return;
    await _confirmDelete(period);
  }

  Future<void> _confirmDelete(
    FreePeriod period, {
    bool fromPreset = false,
  }) async {
    final today = _state.today;
    if (today == null) return;
    await showDeletePeriodSheet(
      context,
      period: period,
      today: today,
      onConfirm: () => _run(
        () => _n.delete(period.id),
        FreePeriodOp.delete,
        FreePeriodMessages.deleted,
      ),
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
  }

  // ------------------------------------------------------------ 화면

  Widget _intro() => SmashPanel(
    child: SmashLabel(FreePeriodMessages.intro, style: SmashText.body),
  );

  Widget _row(FreePeriod period, DateTime today, {required bool last}) {
    final kind = periodKindOf(period, today);
    final past = kind == PeriodKind.past;
    final color = past ? SmashColors.textSecondary : SmashColors.text;
    final spoken = [
      '${periodSpokenDate(period.start, today)}부터 ${periodSpokenDate(period.end, today)}까지',
      FreePeriodMessages.days(period.days),
      if (kind == PeriodKind.ongoing) FreePeriodMessages.ongoingChip,
      if (past) FreePeriodMessages.pastTitle,
    ].join(', ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SmashPressable(
          semanticLabel: spoken,
          minSize: const Size(double.infinity, 56),
          onPressed: () => _open(period),
          builder: (context, states) => ColoredBox(
            color: states.contains(WidgetState.pressed)
                ? SmashColors.surfacePressed
                : Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SmashSpacing.md,
                vertical: SmashSpacing.sm,
              ),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: SmashSpacing.xs,
                            children: [
                              SmashLabel(
                                periodDateText(period.start, today),
                                style: SmashText.body.copyWith(color: color),
                              ),
                              SmashLabel(
                                '~',
                                style: SmashText.body.copyWith(color: color),
                              ),
                              SmashLabel(
                                periodDateText(period.end, today),
                                style: SmashText.body.copyWith(color: color),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: SmashSpacing.sm,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SmashLabel(
                                FreePeriodMessages.days(period.days),
                                style: SmashText.tabular(
                                  SmashText.caption.copyWith(
                                    color: SmashColors.textSecondary,
                                  ),
                                ),
                              ),
                              if (kind == PeriodKind.ongoing)
                                const SmashBadge(
                                  label: FreePeriodMessages.ongoingChip,
                                  tone: SmashBadgeTone.info,
                                  showIcon: false,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.xs),
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: SmashColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!last)
          const Divider(height: 1, thickness: 1, color: SmashColors.line),
      ],
    );
  }

  Widget _section(String title, List<FreePeriod> list, DateTime today) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashSectionHeader(title: title),
        SmashPanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < list.length; i++)
                _row(list[i], today, last: i == list.length - 1),
            ],
          ),
        ),
      ],
    );
  }

  Widget _skeleton() => Semantics(
    container: true,
    label: FreePeriodMessages.loading,
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.sm),
            SmashSkeleton(height: 56),
          ],
        ),
      ),
    ),
  );

  Widget _body(FreePeriodState state) {
    switch (state.phase) {
      case FreePeriodPhase.loading:
        return _skeleton();
      case FreePeriodPhase.failed:
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: FreePeriodMessages.loadFailedTitle,
            message: FreePeriodMessages.loadFailedMessage,
            actionLabel: FreePeriodMessages.retry,
            onAction: _n.load,
            liveRegion: true,
          ),
        );
      case FreePeriodPhase.ready:
        final sections = state.sections!;
        final today = state.today!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _intro(),
            if (sections.isEmpty) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashPanel(
                child: SmashStateMessage(
                  icon: Icons.event_outlined,
                  title: FreePeriodMessages.emptyTitle,
                  message: FreePeriodMessages.emptyMessage,
                  actionLabel: FreePeriodMessages.addLabel,
                  onAction: _add,
                ),
              ),
            ] else ...[
              _section(
                FreePeriodMessages.sectionOngoing,
                sections.ongoing,
                today,
              ),
              _section(
                FreePeriodMessages.sectionUpcoming,
                sections.upcoming,
                today,
              ),
              _section(FreePeriodMessages.sectionPast, sections.past, today),
            ],
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(freePeriodAdminProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: FreePeriodMessages.title,
          onBack: () => Navigator.of(context).maybePop(),
          actions: [
            if (state.phase == FreePeriodPhase.ready)
              SmashIconButton(
                icon: Icons.add,
                semanticLabel: FreePeriodMessages.addLabel,
                onPressed: _add,
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [_body(state)],
          ),
        ),
      ),
    );
  }
}
