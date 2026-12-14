import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';

/// 확인 시트에 보이는 내용: 제목과 영향 목록 (아이콘과 글자), 확인 단추
class ActivityConfirmData {
  const ActivityConfirmData({
    required this.title,
    required this.effects,
    required this.confirmLabel,
    this.destructive = false,
    this.cancelLabel = '돌아가기',
  });

  final String title;

  /// 영향 한 줄씩 (아이콘과 글자). 되돌릴 수 있는지도 한 줄로 적는다
  final List<(IconData, String)> effects;
  final String confirmLabel;

  /// 되돌리기 어려운 동작이면 확인 단추가 빨간색이다 (색만이 아니라 글자로도 알 수 있다)
  final bool destructive;
  final String cancelLabel;
}

/// 활동 취소, 활동 유형 전환, 사진 삭제처럼 부원과 기록에 영향을 주는 동작의 확인 시트.
/// 영향(되돌릴 수 있는지 포함)을 알려 주고 확인을 받는다. 확인하면 true, 돌아가기와 닫기는 false.
/// 시트는 서버 호출을 하지 않는다 (확인한 뒤에 부르는 쪽이 호출한다)
Future<bool> showActivityConfirmSheet(
  BuildContext context,
  ActivityConfirmData data,
) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: data.title,
    builder: (sheetContext) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.lg,
        SmashSpacing.sm,
        SmashSpacing.lg,
        SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, text) in data.effects)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      icon,
                      size: 20,
                      color: SmashColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: SmashSpacing.sm),
                  Expanded(child: SmashLabel(text, style: SmashText.body)),
                ],
              ),
            ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: data.confirmLabel,
            variant: data.destructive
                ? SmashButtonVariant.danger
                : SmashButtonVariant.primary,
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: data.cancelLabel,
            variant: SmashButtonVariant.secondary,
            autofocus: data.destructive,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

/// 활동 취소 확인 (서버 코드로 확인한 영향: 정규 활동 수와 충족, 타조참 기록에서 빠지고, 부원 홈에서 사라지고 응답할 수 없으며,
/// 이미 한 응답은 남고, 알림은 가지 않고, 복구하면 되돌아온다)
ActivityConfirmData cancelActivityConfirm(String activityTitle) =>
    ActivityConfirmData(
      title: '$activityTitle을 취소할까요?',
      effects: const [
        (
          Icons.event_busy_outlined,
          '이번 달 정규 활동 수에서 빠져요. 부원의 충족 횟수와 타조참 기록에서도 빠져요.',
        ),
        (Icons.visibility_off_outlined, '부원 홈에서 사라지고, 부원은 더 이상 응답할 수 없어요.'),
        (Icons.how_to_reg_outlined, '이미 한 응답은 지워지지 않고 그대로 남아요.'),
        (Icons.notifications_off_outlined, '부원에게 알림은 가지 않아요.'),
        (Icons.undo, '언제든 복구할 수 있어요. 복구하면 모두 다시 돌아와요.'),
      ],
      confirmLabel: '활동 취소하기',
      destructive: true,
    );

/// 활동 복구 확인 (가벼운 확인: 취소의 반대 효과)
ActivityConfirmData restoreActivityConfirm(String activityTitle) =>
    ActivityConfirmData(
      title: '$activityTitle을 복구할까요?',
      effects: const [
        (
          Icons.event_available_outlined,
          '이번 달 정규 활동 수에 다시 들어가요. 부원의 충족 횟수와 타조참 기록에도 다시 세요.',
        ),
        (Icons.visibility_outlined, '부원 홈에 다시 보이고 응답할 수 있어요.'),
        (Icons.notifications_off_outlined, '부원에게 알림은 가지 않아요.'),
      ],
      confirmLabel: '활동 복구하기',
    );

/// 정규 → 자유 (서버 코드로 확인한 영향: 정규 활동 수에서 빠지고, 이미 한 응답과 충족 횟수는 그대로이고, 응답 선택지가 바뀐다)
ActivityConfirmData toFreeConfirm(String activityTitle) => ActivityConfirmData(
  title: '$activityTitle을 자유 활동으로 바꿀까요?',
  effects: const [
    (Icons.event_busy_outlined, '이번 달 정규 활동 수에서 빠져서 부원의 보장 횟수가 줄어요.'),
    (Icons.how_to_reg_outlined, '이미 한 응답과 충족 횟수는 바뀌지 않아요.'),
    (Icons.touch_app_outlined, '앞으로 응답할 때는 자유 참석과 불참 중에서 골라요.'),
    (Icons.notifications_off_outlined, '부원에게 알림은 가지 않아요.'),
    (Icons.undo, '언제든 정규 활동으로 다시 바꿀 수 있어요.'),
  ],
  confirmLabel: '자유 활동으로 바꾸기',
);

/// 자유 → 정규
ActivityConfirmData toRegularConfirm(String activityTitle) =>
    ActivityConfirmData(
      title: '$activityTitle을 정규 활동으로 바꿀까요?',
      effects: const [
        (Icons.event_available_outlined, '이번 달 정규 활동 수에 더해져서 부원의 보장 횟수가 늘어요.'),
        (Icons.how_to_reg_outlined, '이미 한 자유 참석 응답은 충족 횟수에 세지 않아요.'),
        (Icons.touch_app_outlined, '앞으로 응답할 때는 정규 활동의 선택지로 골라요.'),
        (Icons.notifications_off_outlined, '부원에게 알림은 가지 않아요.'),
        (Icons.undo, '언제든 자유 활동으로 다시 바꿀 수 있어요.'),
      ],
      confirmLabel: '정규 활동으로 바꾸기',
    );

/// 사진 삭제 확인 (되돌릴 수 없다)
ActivityConfirmData deletePhotoConfirm() => const ActivityConfirmData(
  title: '이 사진을 지울까요?',
  effects: [
    (Icons.delete_outline, '지운 사진은 되돌릴 수 없어요.'),
    (Icons.lock_outline, '사진은 임원만 볼 수 있어요.'),
  ],
  confirmLabel: '사진 지우기',
  destructive: true,
);
