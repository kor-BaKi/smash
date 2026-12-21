import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../groups/group_models.dart';
import '../home/provider/auth_provider.dart';
import '../members/member_models.dart';
import 'availability_messages.dart';
import 'availability_provider.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class AvailabilityPreset {
  const AvailabilityPreset({this.snack, this.skipEntryRefresh = false});

  final String? snack;

  /// 진입할 때 내 정보를 다시 받지 않는다 (갤러리의 고정 장면)
  final bool skipEntryRefresh;
}

/// 가능 요일 제출: 월~금 × 1-3시/3-5시 격자에서 참여할 수 있는 조를 모두 고른다.
///
/// - 만들어진 조만 고를 수 있다 (없는 칸은 흐리게 "만들어지지 않았어요"). 칸을 누르면 고르기/해제
/// - 조 목록과 내 선택을 모두 받아야 제출할 수 있다. 처음이면 "제출하기", 이미 냈으면 "저장하기"이고, 서버 값과 같으면 꺼진다.
///   1개 이상 골라야 한다 (서버는 빈 선택도 받지만 앱은 막는다)
/// - 열 때 내 정보를 조용히 다시 받는다. 조가 이미 정해졌으면(서버 409이거나 내 정보에 조가 있으면) 선택판 대신 안내가 보인다
/// - 성공하면 화면을 닫고 홈에서 토스트로 알린다. 실패는 토스트와 화면 안 문구로 함께 알린다.
///   서버에 닿았는지 알 수 없는 오류는 내 가능 요일을 다시 받아 방금 고른 것과 같으면 성공으로 본다
/// - 고른 것이 서버 값과 다른 채로 나가면 확인한다
class AvailabilityPage extends ConsumerStatefulWidget {
  const AvailabilityPage({super.key, this.preset});

  final AvailabilityPreset? preset;

  @override
  ConsumerState<AvailabilityPage> createState() => _AvailabilityPageState();
}

class _AvailabilityPageState extends ConsumerState<AvailabilityPage> {
  AvailabilityFormNotifier get _n =>
      ref.read(availabilityFormProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
      if (!(widget.preset?.skipEntryRefresh ?? false)) {
        ref.read(authProvider.notifier).refreshUser();
      }
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  Future<void> _submit() async {
    final outcome = await _n.submit();
    if (!mounted) return;
    if (outcome.ok) {
      ref
          .read(availabilitySummaryProvider.notifier)
          .setSubmitted(outcome.count);
      _toast(
        outcome.firstTime
            ? AvailabilityMessages.submitted
            : AvailabilityMessages.saved,
      );
      Navigator.of(context).pop(true);
      return;
    }
    final kind = outcome.error!;
    _toast(AvailabilityMessages.forError(kind), tone: SmashSnackTone.error);
    if (kind == AvailabilityErrorKind.alreadyAssigned) {
      ref.read(authProvider.notifier).refreshUser();
    }
  }

  // ------------------------------------------------------------ 화면

  Widget _intro() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SmashLabel(AvailabilityMessages.intro, style: SmashText.body),
      const SizedBox(height: SmashSpacing.xs),
      SmashLabel(
        AvailabilityMessages.hint,
        style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
      ),
    ],
  );

  Widget _cell(
    AvailabilityFormState state,
    String day,
    String dayName,
    (String, String) slot,
  ) {
    MemberGroup? group;
    for (final g in state.groups) {
      if (g.dayOfWeek == day && g.timeSlot == slot.$1) group = g;
    }
    final exists = group != null;
    final selected = exists && state.selected.contains(group.id);
    final label = '$dayName ${slot.$2}';
    final semantic = !exists
        ? '$label, ${AvailabilityMessages.notCreated}'
        : (selected ? '$label, 선택됨' : '$label, 선택 안 됨');
    final enabled = exists && !state.submitting;
    return Expanded(
      child: MergeSemantics(
        child: Semantics(
          selected: selected,
          child: SmashPressable(
            semanticLabel: semantic,
            borderRadius: BorderRadius.circular(SmashRadius.md),
            minSize: const Size(SmashSpacing.minTouchTarget, 56),
            onPressed: enabled ? () => _n.toggle(group!.id) : null,
            builder: (context, states) {
              final pressed = states.contains(WidgetState.pressed);
              final background = !exists
                  ? SmashColors.fillDisabled
                  : selected
                  ? SmashColors.brandTint
                  : (pressed
                        ? SmashColors.surfacePressed
                        : SmashColors.surface);
              final border = !exists
                  ? SmashColors.line
                  : selected
                  ? SmashColors.brand
                  : SmashColors.border;
              final textColor = !exists
                  ? SmashColors.textDisabled
                  : selected
                  ? SmashColors.brandDeep
                  : SmashColors.text;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(SmashRadius.md),
                  border: Border.all(color: border, width: selected ? 2 : 1),
                ),
                child: Padding(
                  // 글자 2.0배, 폭 320에서도 "만들어지지 않았어요"가 한 줄 폭에 들어가도록 좌우 여백을 줄였다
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
                              if (selected)
                                const Icon(
                                  Icons.check,
                                  size: 20,
                                  color: SmashColors.brand,
                                ),
                              SmashLabel(
                                slot.$2,
                                style: SmashText.bodyStrong.copyWith(
                                  color: textColor,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                          if (!exists)
                            SmashLabel(
                              AvailabilityMessages.notCreated,
                              style: SmashText.caption.copyWith(
                                color: textColor,
                              ),
                              textAlign: TextAlign.center,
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
      ),
    );
  }

  Widget _grid(AvailabilityFormState state) {
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < GroupChoices.days.length; i++) ...[
            if (i > 0) const SizedBox(height: SmashSpacing.md),
            Semantics(
              header: true,
              child: SmashLabel(
                '${GroupChoices.days[i].$2}요일',
                style: SmashText.bodyStrong,
              ),
            ),
            const SizedBox(height: SmashSpacing.xs),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < GroupChoices.slots.length; j++) ...[
                    if (j > 0) const SizedBox(width: SmashSpacing.sm),
                    _cell(
                      state,
                      GroupChoices.days[i].$1,
                      GroupChoices.days[i].$2,
                      GroupChoices.slots[j],
                    ),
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
    label: '가능 요일 화면을 불러오고 있어요',
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 48),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 240),
          ],
        ),
      ),
    ),
  );

  Widget _body(AvailabilityFormState state, bool assigned) {
    if (assigned) {
      return SmashPanel(
        child: SmashStateMessage(
          icon: Icons.groups_outlined,
          title: AvailabilityMessages.assignedTitle,
          message: state.error == AvailabilityErrorKind.alreadyAssigned
              ? AvailabilityMessages.alreadyAssigned
              : AvailabilityMessages.assignedMessage,
          actionLabel: AvailabilityMessages.goHome,
          onAction: () => Navigator.of(context).maybePop(),
          liveRegion: true,
        ),
      );
    }
    switch (state.phase) {
      case FormPhase.loading:
        return _skeleton();
      case FormPhase.failed:
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: AvailabilityMessages.loadFailedTitle,
            message: '잠시 뒤 다시 시도해 주세요.',
            actionLabel: '다시 시도',
            onAction: _n.load,
            liveRegion: true,
          ),
        );
      case FormPhase.ready:
        if (state.groups.isEmpty) {
          return const SmashPanel(
            child: SmashStateMessage(
              icon: Icons.groups_outlined,
              title: AvailabilityMessages.noGroupsTitle,
              message: AvailabilityMessages.noGroupsMessage,
              liveRegion: true,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _intro(),
            const SizedBox(height: SmashSpacing.md),
            _grid(state),
            const SizedBox(height: SmashSpacing.md),
            Semantics(
              liveRegion: true,
              child: SmashLabel(
                AvailabilityMessages.selectedCount(state.selected.length),
                style: SmashText.tabular(SmashText.bodyStrong),
              ),
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.md),
                child: SmashInlineNotice(
                  message: AvailabilityMessages.forError(state.error!),
                  tone: SmashNoticeTone.danger,
                ),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(availabilityFormProvider);
    final hasGroup =
        ref.watch(authProvider.select((s) => s.user?.groupId)) != null;
    final assigned = state.assigned || hasGroup;
    final showBar =
        !assigned && state.phase == FormPhase.ready && state.groups.isNotEmpty;
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () =>
            !assigned && state.phase == FormPhase.ready && state.changed,
        busy: state.submitting,
        busyMessage: '제출하는 중이에요. 잠시만 기다려 주세요.',
        message: AvailabilityMessages.leaveMessage,
        stayLabel: '계속 고르기',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: AvailabilityMessages.title,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          bottom: showBar
              ? SmashBottomBar(
                  child: SmashButton(
                    label: state.hasSubmittedBefore
                        ? AvailabilityMessages.save
                        : AvailabilityMessages.submit,
                    isLoading: state.submitting,
                    onPressed: state.canSubmit ? _submit : null,
                  ),
                )
              : null,
          body: ListView(
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [_body(state, assigned)],
          ),
        ),
      ),
    );
  }
}
