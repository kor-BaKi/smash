import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'assign_model.dart';

/// 화면에 보이는 사람 한 명 (구분 이름이 붙은 이름, 필요할 때만 학번 끝 4자리, 나인지)
class AssignPersonView {
  const AssignPersonView({
    required this.userId,
    required this.name,
    this.tail,
    this.isMe = false,
    this.status = AssignMemberStatus.candidate,
  });

  final int userId;
  final String name;
  final String? tail;
  final bool isMe;
  final AssignMemberStatus status;

  /// 스크린리더가 읽는 이름: "김하늘, 학번 끝 0101, 나"
  String get spoken =>
      [name, if (tail != null) '학번 끝 $tail', if (isMe) '나'].join(', ');
}

/// 숫자는 폭이 같은 글자로
TextStyle _tabular(TextStyle style) => SmashText.tabular(style);

/// 활동 이름과 (오늘 활동이 둘 이상이면) 활동 고르기
class AssignActivityHeader extends StatelessWidget {
  const AssignActivityHeader({
    super.key,
    required this.activities,
    required this.selectedId,
    required this.onSelect,
    this.enabled = true,
  });

  final List<AssignActivity> activities;
  final int? selectedId;
  final ValueChanged<int> onSelect;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    AssignActivity? selected;
    for (final a in activities) {
      if (a.activityId == selectedId) selected = a;
    }
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashLabel(
            '배정할 활동',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.xs),
          Semantics(
            header: true,
            child: SmashLabel(
              selected?.title ?? '활동',
              style: SmashText.heading,
            ),
          ),
          if (activities.length > 1) ...[
            const SizedBox(height: SmashSpacing.sm),
            Wrap(
              spacing: SmashSpacing.sm,
              runSpacing: SmashSpacing.sm,
              children: [
                for (final a in activities)
                  SmashChip(
                    label: a.isMine ? '${a.label} (내 조)' : a.label,
                    selected: a.activityId == selectedId,
                    onPressed: enabled ? () => onSelect(a.activityId) : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 남은 사람 수를 가장 크게, 배정한 사람과 함께 이동하는 사람 수를 보조로
class AssignSummary extends StatelessWidget {
  const AssignSummary({
    super.key,
    required this.total,
    required this.assigned,
    required this.remaining,
  });

  final int total;
  final int assigned;
  final int remaining;

  @override
  Widget build(BuildContext context) {
    final done = remaining == 0 && total > 0;
    final headline = total == 0
        ? '함께 이동하는 사람이 없어요'
        : done
        ? '모두 배정했어요'
        : '남은 사람 $remaining명';
    return SmashPanel(
      variant: done ? SmashPanelVariant.tinted : SmashPanelVariant.plain,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: total == 0
            ? headline
            : '$headline. 함께 이동하는 사람 $total명 중 $assigned명을 배정했어요',
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(
                done ? Icons.check_circle_outline : Icons.groups_outlined,
                size: 24,
                color: done ? SmashColors.brand : SmashColors.textSecondary,
              ),
              const SizedBox(width: SmashSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmashLabel(headline, style: _tabular(SmashText.heading)),
                    if (total > 0)
                      SmashLabel(
                        '함께 이동 $total명 중 $assigned명 배정',
                        style: _tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 호차 카드: 번호와 인원(n/4), 넣을 호차 표시, 들어 있는 사람(누르면 뺀다), 빈 호차 지우기.
/// 카드의 머리글을 누르면 "넣을 호차"로 고른다. 가득 차면(4명) 아이콘과 글자로 알린다
class AssignGroupCard extends StatelessWidget {
  const AssignGroupCard({
    super.key,
    required this.number,
    required this.members,
    required this.active,
    required this.onSelect,
    required this.onRemoveMember,
    this.onDelete,
    this.enabled = true,
  });

  /// 1부터 (호차 번호)
  final int number;
  final List<AssignPersonView> members;
  final bool active;
  final VoidCallback onSelect;
  final ValueChanged<int> onRemoveMember;

  /// 빈 호차를 지운다 (사람이 있으면 null)
  final VoidCallback? onDelete;
  final bool enabled;

  bool get full => members.length >= maxPeoplePerGroup;

  String get _headerSpoken {
    final parts = <String>[
      '$number호차',
      '${members.length}명, 최대 $maxPeoplePerGroup명',
      if (full) '가득 찼어요',
      if (active) '지금 사람을 넣을 호차예요' else '누르면 사람을 넣을 호차로 골라요',
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final radius = SmashRadius.circular(SmashRadius.md);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active ? SmashColors.brandTintSoft : SmashColors.surface,
        borderRadius: radius,
        border: Border.all(
          color: active ? SmashColors.brand : SmashColors.line,
          width: active ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SmashSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 스크린리더가 호차 고르기를 아래 글자와 따로 짚게 한다
            Semantics(
              container: true,
              child: SmashPressable(
                onPressed: enabled ? onSelect : null,
                semanticLabel: _headerSpoken,
                borderRadius: SmashRadius.circular(SmashRadius.sm),
                builder: (context, states) => Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SmashSpacing.sm,
                    vertical: SmashSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        active
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 22,
                        color: active ? SmashColors.brand : SmashColors.border,
                      ),
                      const SizedBox(width: SmashSpacing.sm),
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: SmashSpacing.sm,
                          runSpacing: 2,
                          children: [
                            SmashLabel(
                              '$number호차',
                              style: _tabular(SmashText.heading),
                            ),
                            SmashLabel(
                              '${members.length}/$maxPeoplePerGroup명',
                              style: _tabular(
                                SmashText.bodyStrong.copyWith(
                                  color: full
                                      ? SmashColors.brandDeep
                                      : SmashColors.textSecondary,
                                ),
                              ),
                            ),
                            if (full)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.lock_outline,
                                    size: 16,
                                    color: SmashColors.brandDeep,
                                  ),
                                  const SizedBox(width: 2),
                                  SmashLabel(
                                    '가득 찼어요',
                                    style: SmashText.caption.copyWith(
                                      color: SmashColors.brandDeep,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      if (active && !full)
                        SmashLabel(
                          '넣을 호차',
                          style: SmashText.caption.copyWith(
                            color: SmashColors.brand,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (members.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.sm,
                  SmashSpacing.xs,
                  SmashSpacing.sm,
                  SmashSpacing.sm,
                ),
                child: SmashLabel(
                  '아직 비어 있어요. 아래 사람을 누르면 들어가요.',
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.sm,
                  SmashSpacing.xs,
                  SmashSpacing.sm,
                  SmashSpacing.sm,
                ),
                child: Wrap(
                  spacing: SmashSpacing.sm,
                  runSpacing: SmashSpacing.sm,
                  children: [
                    for (final m in members)
                      AssignMemberChip(
                        person: m,
                        number: number,
                        onRemove: enabled
                            ? () => onRemoveMember(m.userId)
                            : null,
                      ),
                  ],
                ),
              ),
            if (onDelete != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SmashButton(
                  label: '호차 지우기',
                  icon: Icons.delete_outline,
                  variant: SmashButtonVariant.text,
                  size: SmashButtonSize.medium,
                  onPressed: enabled ? onDelete : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 호차 안의 사람 한 명. 누르면 호차에서 빠지고 배정 안 된 사람으로 돌아간다.
/// 후보가 아닌 사람(응답이 바뀐 사람, 탈퇴한 회원)은 경고 표시가 붙는다
class AssignMemberChip extends StatelessWidget {
  const AssignMemberChip({
    super.key,
    required this.person,
    required this.number,
    required this.onRemove,
  });

  final AssignPersonView person;
  final int number;
  final VoidCallback? onRemove;

  String? get _warning => switch (person.status) {
    AssignMemberStatus.candidate => null,
    AssignMemberStatus.changed => '응답이 바뀐 사람',
    AssignMemberStatus.withdrawn => '탈퇴했어요',
  };

  @override
  Widget build(BuildContext context) {
    final warning = _warning;
    return SmashPressable(
      onPressed: onRemove,
      semanticLabel:
          '${person.spoken}${warning == null ? '' : ', $warning'}, $number호차. 누르면 호차에서 빼요',
      borderRadius: SmashRadius.circular(SmashRadius.sm),
      minSize: const Size(SmashSpacing.minTouchTarget, 44),
      builder: (context, states) => DecoratedBox(
        decoration: BoxDecoration(
          color: states.contains(WidgetState.pressed)
              ? SmashColors.surfacePressed
              : (warning == null ? SmashColors.surface : SmashColors.warningBg),
          borderRadius: SmashRadius.circular(SmashRadius.sm),
          border: Border.all(
            color: warning == null ? SmashColors.line : SmashColors.warning,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SmashSpacing.sm,
            vertical: SmashSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SmashLabel(person.name, style: SmashText.bodyStrong),
                  ),
                  if (person.isMe) ...[
                    const SizedBox(width: SmashSpacing.xs),
                    const SmashBadge(
                      label: '나',
                      tone: SmashBadgeTone.info,
                      showIcon: false,
                    ),
                  ],
                  const SizedBox(width: SmashSpacing.xs),
                  const Icon(
                    Icons.close,
                    size: 18,
                    color: SmashColors.textSecondary,
                  ),
                ],
              ),
              if (person.tail != null)
                SmashLabel(
                  '학번 끝 ${person.tail}',
                  style: _tabular(
                    SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
              if (warning != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.warning_amber_outlined,
                      size: 16,
                      color: SmashColors.warning,
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: SmashLabel(
                        warning,
                        style: SmashText.caption.copyWith(
                          color: SmashColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 배정 안 된 사람 한 명. 누르면 넣을 호차에 들어간다
class AssignPersonTile extends StatelessWidget {
  const AssignPersonTile({
    super.key,
    required this.person,
    required this.targetNumber,
    required this.onPressed,
  });

  final AssignPersonView person;

  /// 누르면 들어갈 호차 번호 (1부터)
  final int targetNumber;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SmashPressable(
      onPressed: onPressed,
      semanticLabel: '${person.spoken}, 배정 안 됨. 누르면 $targetNumber호차에 넣어요',
      borderRadius: SmashRadius.circular(SmashRadius.sm),
      minSize: const Size(SmashSpacing.minTouchTarget, 56),
      builder: (context, states) => DecoratedBox(
        decoration: BoxDecoration(
          color: states.contains(WidgetState.pressed)
              ? SmashColors.surfacePressed
              : SmashColors.surface,
          borderRadius: SmashRadius.circular(SmashRadius.sm),
          border: Border.all(color: SmashColors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SmashSpacing.sm,
            vertical: SmashSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: SmashLabel(
                            person.name,
                            style: SmashText.bodyStrong,
                          ),
                        ),
                        if (person.isMe) ...[
                          const SizedBox(width: SmashSpacing.xs),
                          const SmashBadge(
                            label: '나',
                            tone: SmashBadgeTone.info,
                            showIcon: false,
                          ),
                        ],
                      ],
                    ),
                    if (person.tail != null)
                      SmashLabel(
                        '학번 끝 ${person.tail}',
                        style: _tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: SmashSpacing.xs),
              const Icon(Icons.add, size: 22, color: SmashColors.brand),
            ],
          ),
        ),
      ),
    );
  }
}

/// 사람 타일을 두 칸(폭이 좁거나 글자가 크면 한 칸)으로 놓는다
class AssignPersonGrid extends StatelessWidget {
  const AssignPersonGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final twoColumns = constraints.maxWidth >= 300 && scale < 1.3;
        final width = twoColumns
            ? (constraints.maxWidth - SmashSpacing.sm) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: SmashSpacing.sm,
          runSpacing: SmashSpacing.sm,
          children: [
            for (final c in children) SizedBox(width: width, child: c),
          ],
        );
      },
    );
  }
}
