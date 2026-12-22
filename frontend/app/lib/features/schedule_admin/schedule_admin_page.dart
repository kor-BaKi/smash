import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../groups/group_models.dart';
import '../groups/groups_page.dart';
import 'schedule_messages.dart';
import 'schedule_models.dart';
import 'schedule_provider.dart';
import 'schedule_sheets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class SchedulePreset {
  const SchedulePreset({this.snack, this.openSave = false});

  /// 화면이 열리면 띄우는 오류 토스트
  final String? snack;

  /// 화면이 열리면 저장 단추를 누른 것처럼 한다 (끄기 확인 시트 장면)
  final bool openSave;
}

/// 정규활동 요일: 월~금 × 1-3시/3-5시 격자에서 매일 아침 활동을 자동으로 만들 칸을 켜고 끈다.
///
/// - 칸을 누르면 켜짐/꺼짐이 바뀐다. 글자("켜짐", "꺼짐")와 모양(켜짐은 표시와 굵은 테두리)으로 함께 알린다
/// - 그 요일과 시간대의 조가 없는 칸(`groupExists == false`): 꺼져 있으면 켤 수 없고(누르면 안내만), 켜져 있으면 끌 수 있으며 경고가 보인다
/// - 저장은 하단 바: 서버 값과 다른 칸이 있을 때만 켜진다. 서버에는 지금 화면의 칸 전부를 보낸다 (칸마다 갱신하는 요청이다)
/// - 끄는 칸이 있으면 저장 전에 확인 시트를 거친다. 켜기만 하는 변경은 확인 없이 저장한다
/// - 저장하지 않은 변경이 있으면 나갈 때 확인한다
/// - 실패는 오류 코드별 문구를 토스트와 화면 안(시트에서는 시트 안)에 함께 보인다
class ScheduleAdminPage extends ConsumerStatefulWidget {
  const ScheduleAdminPage({super.key, this.preset});

  final SchedulePreset? preset;

  @override
  ConsumerState<ScheduleAdminPage> createState() => _ScheduleAdminPageState();
}

class _ScheduleAdminPageState extends ConsumerState<ScheduleAdminPage> {
  ScheduleNotifier get _n => ref.read(scheduleAdminProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
      final snack = widget.preset?.snack;
      if (snack != null) {
        showSmashSnackBar(context, snack, tone: SmashSnackTone.error);
      }
      if (widget.preset?.openSave ?? false) _save();
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  void _tap(String day, String time) {
    final result = _n.toggle(day, time);
    if (result == ToggleResult.blockedNoGroup) {
      _toast(ScheduleMessages.blockedHint);
    }
  }

  /// 저장 한 번. 실패하면 오류 토스트를 띄우고 문구를 돌려준다 (성공이면 null)
  Future<String?> _doSave() async {
    final result = await _n.save();
    if (!mounted) return null;
    if (result.ok) {
      _toast(ScheduleMessages.saved);
      return null;
    }
    final message = ScheduleMessages.forError(result.error!);
    _toast(message, tone: SmashSnackTone.error);
    return message;
  }

  Future<void> _save() async {
    final state = ref.read(scheduleAdminProvider);
    if (!state.canSave) return;
    final off = state.turnedOff;
    if (off.isEmpty) {
      await _doSave();
      return;
    }
    await showScheduleOffSheet(
      context,
      labels: [for (final s in off) scheduleLabel(s.dayOfWeek, s.timeSlot)],
      onConfirm: _doSave,
    );
  }

  // ------------------------------------------------------------ 화면

  Widget _intro() => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmashLabel(ScheduleMessages.intro, style: SmashText.body),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          ScheduleMessages.intro2,
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
      ],
    ),
  );

  Widget _cell(
    ScheduleState state,
    (String, String) day,
    (String, String) slot,
  ) {
    final row = state.slotOf(day.$1, slot.$1);
    final label = scheduleLabel(day.$1, slot.$1);
    final spoken = scheduleSpokenLabel(day.$1, slot.$1);
    if (row == null) {
      return Expanded(
        child: _cellFrame(
          semantic: '$spoken, ${ScheduleMessages.notConfigured}',
          kind: ScheduleCellKind.missing,
          on: false,
          label: label,
          lines: const [ScheduleMessages.notConfigured],
          onPressed: null,
        ),
      );
    }
    final on = state.isOn(row);
    final changed = on != row.isActive;
    final blocked = !on && !row.groupExists && !row.isActive;
    final warn = on && !row.groupExists;
    final lines = [
      on ? ScheduleMessages.on : ScheduleMessages.off,
      if (!row.groupExists && !warn) ScheduleMessages.noGroup,
      if (changed) ScheduleMessages.changed,
    ];
    final semantic = [
      spoken,
      on ? ScheduleMessages.on : ScheduleMessages.off,
      if (!row.groupExists) ScheduleMessages.noGroup,
      if (warn) ScheduleMessages.noGroupWarning,
      if (changed) ScheduleMessages.changed,
    ].join(', ');
    return Expanded(
      child: _cellFrame(
        semantic: semantic,
        kind: blocked ? ScheduleCellKind.blocked : ScheduleCellKind.normal,
        on: on,
        label: label,
        lines: lines,
        warning: warn ? ScheduleMessages.noGroupWarning : null,
        onPressed: state.saving ? null : () => _tap(day.$1, slot.$1),
      ),
    );
  }

  Widget _cellFrame({
    required String semantic,
    required ScheduleCellKind kind,
    required bool on,
    required String label,
    required List<String> lines,
    required VoidCallback? onPressed,
    String? warning,
  }) {
    final missing = kind == ScheduleCellKind.missing;
    final blocked = kind == ScheduleCellKind.blocked;
    final dim = missing || blocked;
    return MergeSemantics(
      child: Semantics(
        toggled: missing ? null : on,
        enabled: !missing,
        child: SmashPressable(
          semanticLabel: semantic,
          borderRadius: BorderRadius.circular(SmashRadius.md),
          minSize: const Size(SmashSpacing.minTouchTarget, 64),
          onPressed: onPressed,
          builder: (context, states) {
            final pressed = states.contains(WidgetState.pressed);
            final background = dim
                ? SmashColors.fillDisabled
                : on
                ? SmashColors.brandTint
                : (pressed ? SmashColors.surfacePressed : SmashColors.surface);
            final border = dim
                ? SmashColors.line
                : on
                ? SmashColors.brand
                : SmashColors.border;
            final textColor = dim
                ? SmashColors.textDisabled
                : on
                ? SmashColors.brandDeep
                : SmashColors.text;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(SmashRadius.md),
                border: Border.all(color: border, width: on && !dim ? 2 : 1),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SmashSpacing.xs,
                  vertical: SmashSpacing.sm,
                ),
                child: Center(
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: SmashSpacing.xs,
                          children: [
                            if (on && !missing)
                              const Icon(
                                Icons.check,
                                size: 20,
                                color: SmashColors.brand,
                              ),
                            SmashLabel(
                              label,
                              style: SmashText.bodyStrong.copyWith(
                                color: textColor,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                        for (final line in lines)
                          SmashLabel(
                            line,
                            style: SmashText.caption.copyWith(color: textColor),
                            textAlign: TextAlign.center,
                          ),
                        if (warning != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: SmashSpacing.xs,
                              children: [
                                const Icon(
                                  Icons.warning_amber_outlined,
                                  size: 16,
                                  color: SmashColors.warning,
                                ),
                                SmashLabel(
                                  warning,
                                  style: SmashText.caption.copyWith(
                                    color: SmashColors.warning,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _grid(ScheduleState state) {
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < GroupChoices.days.length; i++) ...[
            if (i > 0) const SizedBox(height: SmashSpacing.sm),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < GroupChoices.slots.length; j++) ...[
                    if (j > 0) const SizedBox(width: SmashSpacing.sm),
                    _cell(state, GroupChoices.days[i], GroupChoices.slots[j]),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _skeleton() => Semantics(
    container: true,
    label: ScheduleMessages.loading,
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 320),
          ],
        ),
      ),
    ),
  );

  Widget _body(ScheduleState state) {
    switch (state.phase) {
      case SchedulePhase.loading:
        return _skeleton();
      case SchedulePhase.failed:
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: ScheduleMessages.loadFailedTitle,
            message: ScheduleMessages.loadFailedMessage,
            actionLabel: ScheduleMessages.retry,
            onAction: _n.load,
            liveRegion: true,
          ),
        );
      case SchedulePhase.ready:
        if (state.slots.isEmpty) {
          return SmashPanel(
            child: SmashStateMessage(
              icon: Icons.event_busy_outlined,
              title: ScheduleMessages.emptyTitle,
              message: ScheduleMessages.emptyMessage,
              actionLabel: ScheduleMessages.retry,
              onAction: _n.load,
              liveRegion: true,
            ),
          );
        }
        final someNoGroup = state.slots.any((s) => !s.groupExists);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _intro(),
            const SizedBox(height: SmashSpacing.md),
            _grid(state),
            if (someNoGroup)
              Align(
                alignment: Alignment.centerLeft,
                child: SmashButton(
                  label: ScheduleMessages.goGroups,
                  variant: SmashButtonVariant.text,
                  size: SmashButtonSize.medium,
                  expanded: false,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const GroupsPage()),
                  ),
                ),
              ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.md),
                child: SmashInlineNotice(
                  message: ScheduleMessages.forError(state.error!),
                  tone: SmashNoticeTone.danger,
                ),
              ),
          ],
        );
    }
  }

  Widget? _bar(ScheduleState state) {
    if (state.phase != SchedulePhase.ready || state.slots.isEmpty) return null;
    final n = state.changedSlots.length;
    return SmashBottomBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (n > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: Semantics(
                liveRegion: true,
                child: SmashLabel(
                  ScheduleMessages.changedCount(n),
                  style: SmashText.tabular(SmashText.bodyStrong),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          SmashButton(
            label: ScheduleMessages.save,
            isLoading: state.saving,
            onPressed: state.canSave ? _save : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scheduleAdminProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => state.phase == SchedulePhase.ready && state.changed,
        busy: state.saving,
        busyMessage: ScheduleMessages.saving,
        message: ScheduleMessages.leaveMessage,
        stayLabel: ScheduleMessages.leaveStay,
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: ScheduleMessages.title,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          bottom: _bar(state),
          body: RefreshIndicator(
            onRefresh: _n.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(SmashSpacing.md),
              children: [_body(state)],
            ),
          ),
        ),
      ),
    );
  }
}
