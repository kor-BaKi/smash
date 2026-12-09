import 'package:flutter/material.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/radius.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';
import '../widget/home_poll_card.dart' show pollDeadlineLabel;
import 'poll_voters_sheet.dart';

/// 투표가 지금 어떤 상태인가. 서버가 응답 시점에 계산한 값(`isClosed`, `isExpired`)만 본다 (앱 시계로 판단하지 않는다).
///
/// - [open]: 진행 중
/// - [deadlinePassed]: 마감 시각이 지나 닫혔다 ("마감")
/// - [ended]: 임원이 직접 종료했다 ("종료")
enum PollPhase { open, deadlinePassed, ended }

PollPhase pollPhaseOf(PollInfo poll) {
  if (poll.isClosed) return PollPhase.ended;
  if (poll.isExpired) return PollPhase.deadlinePassed;
  return PollPhase.open;
}

/// 상태 배지: 색뿐 아니라 아이콘과 글자도 상태마다 다르다 (진행 중, 마감, 종료).
/// 투표의 청록과 성공 초록을 쓰지 않는다: 진행 중은 연한 주색, 마감은 주황 계열, 종료는 중립 회색이다
class PollPhaseBadge extends StatelessWidget {
  const PollPhaseBadge({super.key, required this.phase});

  final PollPhase phase;

  static String labelOf(PollPhase phase) => switch (phase) {
    PollPhase.open => '진행 중',
    PollPhase.deadlinePassed => '마감',
    PollPhase.ended => '종료',
  };

  static IconData iconOf(PollPhase phase) => switch (phase) {
    PollPhase.open => Icons.play_circle_outline,
    PollPhase.deadlinePassed => Icons.hourglass_bottom,
    PollPhase.ended => Icons.lock_outline,
  };

  static (Color, Color) colorsOf(PollPhase phase) => switch (phase) {
    PollPhase.open => SmashBadge.colorsFor(SmashBadgeTone.info),
    PollPhase.deadlinePassed => SmashBadge.colorsFor(SmashBadgeTone.warning),
    PollPhase.ended => SmashBadge.colorsFor(SmashBadgeTone.neutral),
  };

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = colorsOf(phase);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: SmashRadius.circular(SmashRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: SmashSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(iconOf(phase), size: 14, color: foreground),
            ),
            const SizedBox(width: SmashSpacing.xs),
            Flexible(
              child: SmashLabel(
                labelOf(phase),
                style: SmashText.caption.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 목록, 상세, 결과가 같이 쓰는 배지 줄: 투표, 기명 또는 익명, 상태
class PollBadges extends StatelessWidget {
  const PollBadges({super.key, required this.poll});

  final PollInfo poll;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SmashSpacing.sm,
      runSpacing: SmashSpacing.xs,
      children: [
        const SmashBadge(label: '투표', tone: SmashBadgeTone.poll),
        SmashBadge(
          label: poll.isAnonymous ? '익명 투표' : '기명 투표',
          showIcon: false,
        ),
        PollPhaseBadge(phase: pollPhaseOf(poll)),
      ],
    );
  }
}

/// 마감 줄의 글: "12월 20일 14:00 마감". 마감 시각이 없으면 임원이 직접 종료하는 투표다
String pollDeadlineText(PollInfo poll) =>
    pollDeadlineLabel(poll.closedAt) ?? '마감 시각 없이 임원이 직접 종료해요';

/// 마감, 종료된 투표 위에 붙는 안내 (색뿐 아니라 아이콘과 글자로도 구분한다)
String pollPhaseNotice(PollPhase phase) => switch (phase) {
  PollPhase.open => '',
  PollPhase.deadlinePassed => '마감 시각이 지나 투표가 닫혔어요. 결과만 볼 수 있어요',
  PollPhase.ended => '임원이 투표를 종료했어요. 결과만 볼 수 있어요',
};

/// 투표 위치와 결과를 한 번에 읽는 말 (스크린리더)
String pollSummaryRead(PollInfo poll) {
  final parts = <String>[
    poll.title,
    PollPhaseBadge.labelOf(pollPhaseOf(poll)),
    poll.isAnonymous ? '익명 투표' : '기명 투표',
    pollDeadlineText(poll),
    '${poll.totalVotes}명 참여',
    poll.myVotedOptionId != null ? '투표했어요' : '아직 투표하지 않았어요',
  ];
  return parts.join(', ');
}

/// 기명 투표의 "투표자 보기" 자리. 익명 투표에는 아무것도 없다 (이름 데이터가 비어 있는 지금 동작 그대로).
/// 투표한 사람이 한 명도 없으면 단추 대신 "아직 투표한 사람이 없어요" 안내만 보인다 (열어 봐야 빈 목록뿐이라서).
/// 선택지 줄에는 이름이 없다. 이름은 이 단추가 여는 투표자 시트에서 본다
class PollVotersEntry extends StatelessWidget {
  const PollVotersEntry({super.key, required this.poll});

  final PollInfo poll;

  @override
  Widget build(BuildContext context) {
    if (poll.isAnonymous) return const SizedBox.shrink();
    final anyVoter = poll.options.any((o) => o.voters.isNotEmpty);
    if (!anyVoter) {
      return const Padding(
        padding: EdgeInsets.only(top: SmashSpacing.xs),
        child: SmashLabel('아직 투표한 사람이 없어요', style: SmashText.caption),
      );
    }
    return SmashButton(
      label: '투표자 보기',
      icon: Icons.people_outline,
      variant: SmashButtonVariant.secondary,
      size: SmashButtonSize.medium,
      onPressed: () => showPollVotersSheet(context, poll: poll),
    );
  }
}

/// 임원의 "투표 종료하기" 단추: 위험색의 작은 알약이다.
/// 눈에 보이는 높이는 [visibleHeight](44)이고 터치 영역은 48 이상이다 (글자가 커지면 글자에 맞춰 커진다).
/// 확인 절차는 누르는 쪽이 정한다. 공용 [SmashButton]의 크기는 건드리지 않고 이 단추에만 적용한다
class PollCloseButton extends StatelessWidget {
  const PollCloseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  static const double visibleHeight = 44;

  @override
  Widget build(BuildContext context) {
    return SmashPressable(
      onPressed: onPressed,
      semanticLabel: '투표 종료하기',
      borderRadius: SmashRadius.circular(SmashRadius.full),
      builder: (context, states) {
        final pressed = states.contains(WidgetState.pressed);
        final focused = states.contains(WidgetState.focused);
        return Center(
          child: Container(
            constraints: const BoxConstraints(minHeight: visibleHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: SmashSpacing.lg,
              vertical: SmashSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: pressed
                  ? SmashColors.dangerBg.withValues(alpha: 0.7)
                  : SmashColors.dangerBg,
              borderRadius: SmashRadius.circular(SmashRadius.full),
              border: focused
                  ? Border.all(color: SmashColors.danger, width: 2)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    Icons.lock_outline,
                    size: 20,
                    color: SmashColors.danger,
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                Flexible(
                  child: SmashLabel(
                    '투표 종료하기',
                    style: SmashText.bodyStrong.copyWith(
                      color: SmashColors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
