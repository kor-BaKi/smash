import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/radius.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/activity_model.dart';
import '../page/carryover_sheet.dart' show carryoverDateLabel;

/// 홈의 활동 카드 한 장 (오늘 활동 하나).
///
/// 상태는 서버가 준 값으로만 정한다. **앱 시계로 마감을 판단하지 않는다**: 마감 상태는 [TodayActivity.voteClosed]가 true일 때만이다.
/// 버튼이 사라져 빈 카드가 되는 일이 없도록, 어떤 상태에서도 카드는 무엇이 일어났는지 문구와 아이콘으로 말한다.
///
/// | 상태 | 보이는 것 |
/// |---|---|
/// | 응답 전, 마감 전 | 서버가 준 응답 버튼(참여, 불참, 이월, 타조참) |
/// | 응답함, 마감 전 | "참여로 응답했어요" 등(응답 종류마다 아이콘과 문구가 다르다) + 다시 선택. 응답 종류에 따라 이동 방법 줄. 이월이면 어느 날을 이월했는지 |
/// | 마감, 응답함 | 응답 결과만 (다시 선택 없음) |
/// | 마감, 응답 안 함 | "응답 시간이 지났어요" |
///
/// 내 조 활동에는 "내 조" 배지가 붙는다. 활동이 여럿이어도 접지 않고 모두 보인다 (순서는 화면이 정한다).
/// 취소된 활동은 서버가 오늘 목록에 주지 않으므로 카드 상태가 없다.
///
/// 카드는 서버와 통신하지 않는다. 눌림은 모두 콜백으로 나가고, 처리 중 여부([busy])는 부르는 쪽이 정한다.
class HomeActivityCard extends StatelessWidget {
  const HomeActivityCard({
    super.key,
    required this.activity,
    required this.onAction,
    required this.onCancel,
    required this.onChangeTravel,
    required this.onShowParticipants,
    this.busy = false,
    this.canCarryover = true,
    this.transport,
  });

  final TodayActivity activity;

  /// 눌린 응답 버튼. `Future`를 돌려주면 끝날 때까지 그 버튼이 처리 중으로 보인다
  final FutureOr<void> Function(SmashParticipationAction action) onAction;

  /// "다시 선택"
  final VoidCallback onCancel;

  /// 이동 방법 "정하기/바꾸기"
  final VoidCallback onChangeTravel;

  /// "참여 현황 보기"
  final VoidCallback onShowParticipants;

  /// 이 활동의 응답, 취소, 이동 방법 변경이 진행 중이다 (버튼이 눌러지지 않는다)
  final bool busy;

  /// 이월 버튼을 보일 수 있는가. 조가 없는 부원은 이월할 곳이 없어서 서버가 버튼을 줘도 항상 실패하므로 숨긴다 (앱에서만 숨긴다)
  final bool canCarryover;

  /// 이동 방법 줄 아래에 붙는 호차 영역 (`HomeTransportGroup`)
  final Widget? transport;

  bool get _isFree => activity.activityType == 'FREE';

  /// 참여한 활동만 이동 방법을 정한다 (불참은 정하지 않는다). 서버 규칙: 응답한 뒤에만 정할 수 있다
  bool get _needsTravel {
    final type = activity.myParticipation?.type;
    return type == 'REGULAR' || type == 'OTHER_GROUP' || type == 'CARRYOVER';
  }

  /// 응답 종류 → 카드에 보이는 응답 문구 ("참여로 응답했어요"). 응답 종류마다 문구가 다르다
  static String responseSentence(String type) => switch (type) {
    'FREE_ATTEND' => '자유활동 참여로 응답했어요',
    _ => switch (responseWord(type)) {
      final word? => '${withRo(word)} 응답했어요',
      null => '응답했어요',
    },
  };

  /// 응답 종류 → 아이콘 (문구와 함께 보인다: 색만으로 구분하지 않는다)
  static IconData responseIcon(String type) => switch (type) {
    'ABSENT' => Icons.remove_circle_outline,
    'CARRYOVER' => Icons.event_repeat_outlined,
    'OTHER_GROUP' => Icons.groups_outlined,
    _ => Icons.check_circle,
  };

  /// 서버의 응답 종류 → 사용자 말
  static String? responseWord(String type) => switch (type) {
    'REGULAR' || 'FREE_ATTEND' || 'ATTEND' => '참여',
    'ABSENT' => '불참',
    'CARRYOVER' => '이월',
    'OTHER_GROUP' => '타조참',
    _ => null,
  };

  /// "참여로", "불참으로": 받침이 있으면(ㄹ 제외) "으로", 없거나 ㄹ이면 "로"
  static String withRo(String word) {
    final last = word.codeUnitAt(word.length - 1);
    final isHangul = last >= 0xAC00 && last <= 0xD7A3;
    final jong = isHangul ? (last - 0xAC00) % 28 : 0;
    return (jong == 0 || jong == 8) ? '$word로' : '$word으로';
  }

  /// 서버의 버튼 종류 → 디자인 시스템의 행동. 모르는 종류는 버린다 (서버가 새 버튼을 줘도 앱이 깨지지 않는다)
  static SmashParticipationAction? actionFor(String button) => switch (button) {
    'ATTEND' || 'REGULAR' || 'FREE_ATTEND' => SmashParticipationAction.attend,
    'ABSENT' => SmashParticipationAction.absent,
    'CARRYOVER' => SmashParticipationAction.carryover,
    'OTHER_GROUP' => SmashParticipationAction.otherGroup,
    _ => null,
  };

  /// 눌린 행동 → 서버에 보내는 응답 종류 (자유활동의 참여는 FREE_ATTEND, 정규활동은 REGULAR)
  static String serverTypeFor(
    TodayActivity activity,
    SmashParticipationAction action,
  ) => switch (action) {
    SmashParticipationAction.attend =>
      activity.activityType == 'FREE' ? 'FREE_ATTEND' : 'REGULAR',
    SmashParticipationAction.absent => 'ABSENT',
    SmashParticipationAction.carryover => 'CARRYOVER',
    SmashParticipationAction.otherGroup => 'OTHER_GROUP',
  };

  String get _title => '${activity.groupLabel} ${_isFree ? '자유활동' : '정규활동'}';

  @override
  Widget build(BuildContext context) {
    final response = activity.myParticipation;
    final closed = activity.voteClosed;

    return SmashPanel(
      padding: const EdgeInsets.all(SmashSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            children: [
              if (activity.isMyGroup)
                const SmashBadge(
                  label: '내 조',
                  tone: SmashBadgeTone.info,
                  showIcon: false,
                ),
              if (_isFree)
                const SmashBadge(
                  label: '자유활동',
                  tone: SmashBadgeTone.neutral,
                  showIcon: false,
                ),
              SmashBadge(
                label: closed ? '마감됐어요' : '마감 전',
                tone: closed ? SmashBadgeTone.warning : SmashBadgeTone.neutral,
                showIcon: closed,
              ),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashLabel(
            _title,
            style: SmashText.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: SmashSpacing.md),
          if (response != null)
            _ResponseSummary(
              type: response.type,
              targetDate: response.targetDate,
              canChange: !closed,
              busy: busy,
              onCancel: onCancel,
            )
          else if (closed)
            const SmashInlineNotice(
              tone: SmashNoticeTone.warning,
              message: '응답 시간이 지났어요',
            )
          else
            _Buttons(card: this),
          if (response != null && _needsTravel) ...[
            const SizedBox(height: SmashSpacing.md),
            _TravelRow(
              travelType: response.travelType,
              busy: busy,
              onChange: onChangeTravel,
            ),
            if (transport != null) ...[
              const SizedBox(height: SmashSpacing.sm),
              transport!,
            ],
          ],
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '참여 현황 보기',
            variant: SmashButtonVariant.text,
            size: SmashButtonSize.medium,
            expanded: false,
            onPressed: onShowParticipants,
          ),
        ],
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.card});

  final HomeActivityCard card;

  @override
  Widget build(BuildContext context) {
    final activity = card.activity;
    final actions = <SmashParticipationAction>[];
    for (final button in activity.availableButtons) {
      final action = HomeActivityCard.actionFor(button);
      if (action == null || actions.contains(action)) continue;
      // 자유활동은 이월과 타조참의 대상이 아니다 (서버도 주지 않는다. 앱에서도 만들지 않는다)
      final free = activity.activityType == 'FREE';
      if (free &&
          (action == SmashParticipationAction.carryover ||
              action == SmashParticipationAction.otherGroup)) {
        continue;
      }
      // 조가 없는 부원은 이월할 곳이 없다
      if (action == SmashParticipationAction.carryover && !card.canCarryover) {
        continue;
      }
      actions.add(action);
    }
    // 서버가 준 버튼이 하나도 없으면(모르는 종류뿐) 버튼 줄을 그리지 않는다
    if (actions.isEmpty) return const SizedBox.shrink();

    // 내 조 정규활동인데 이월/타조참만 있는 날: 다른 날로 이월해서 쓴 날이다
    final carryoverOut =
        activity.isMyGroup &&
        activity.activityType != 'FREE' &&
        activity.availableButtons.contains('CARRYOVER');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (carryoverOut) ...[
          const SmashLabel(
            '이 날은 다른 날로 이월해서 쓴 날이에요. 이월하거나 타조참으로 응답해 주세요.',
            style: SmashText.caption,
          ),
          const SizedBox(height: SmashSpacing.sm),
        ],
        SmashParticipationButtons(
          actions: actions,
          enabled: !card.busy,
          onAction: card.onAction,
        ),
      ],
    );
  }
}

class _ResponseSummary extends StatelessWidget {
  const _ResponseSummary({
    required this.type,
    required this.targetDate,
    required this.canChange,
    required this.busy,
    required this.onCancel,
  });

  final String type;

  /// 이월이면 대신하는 날짜 (yyyy-MM-dd)
  final String? targetDate;
  final bool canChange;
  final bool busy;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    // 불참은 중립 회색, 그 밖의 응답(참여, 이월, 타조참)은 연한 주색. 색뿐 아니라 아이콘과 문구도 다르다
    final absent = type == 'ABSENT';
    final background = absent
        ? SmashColors.fillDisabled
        : SmashColors.brandTint;
    final foreground = absent ? SmashColors.text : SmashColors.brandDeep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: SmashRadius.circular(SmashRadius.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SmashSpacing.md,
              vertical: SmashSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: ExcludeSemantics(
                    child: Icon(
                      HomeActivityCard.responseIcon(type),
                      size: 20,
                      color: foreground,
                    ),
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SmashLabel(
                        HomeActivityCard.responseSentence(type),
                        style: SmashText.bodyStrong.copyWith(color: foreground),
                      ),
                      if (type == 'CARRYOVER' && targetDate != null)
                        SmashLabel(
                          '${carryoverDateLabel(targetDate!)} 활동을 이월했어요',
                          style: SmashText.caption.copyWith(color: foreground),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (canChange)
          SmashButton(
            label: '다시 선택',
            variant: SmashButtonVariant.text,
            size: SmashButtonSize.medium,
            expanded: false,
            isLoading: busy,
            onPressed: busy ? null : onCancel,
          ),
      ],
    );
  }
}

class _TravelRow extends StatelessWidget {
  const _TravelRow({
    required this.travelType,
    required this.busy,
    required this.onChange,
  });

  final String? travelType;
  final bool busy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final chosen = travelType != null;
    final value = switch (travelType) {
      'TOGETHER' => '같이 가요',
      'ALONE' => '따로 가요',
      _ => '아직 정하지 않았어요',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SmashLabel('이동 방법', style: SmashText.caption),
        Row(
          children: [
            Expanded(
              child: SmashLabel(
                value,
                style: SmashText.body.copyWith(
                  color: chosen ? SmashColors.text : SmashColors.warning,
                ),
              ),
            ),
            SmashButton(
              label: chosen ? '바꾸기' : '정하기',
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              expanded: false,
              onPressed: busy ? null : onChange,
            ),
          ],
        ),
      ],
    );
  }
}
