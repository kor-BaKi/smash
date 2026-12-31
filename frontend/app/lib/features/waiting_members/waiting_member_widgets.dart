import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'waiting_member_models.dart';

/// 가입 대기 삭제 결과 안내 문구 (서버 오류 코드별. 서버 문구를 그대로 쓰지 않는다. 화면과 갤러리가 같은 글자를 쓴다)
class WaitingDeleteMessages {
  const WaitingDeleteMessages._();

  static const notPending = '이미 가입한 부원이라 여기서 지울 수 없어요. 부원 관리에서 처리해 주세요.';
  static const alreadyDeleted = '이미 삭제된 계정이에요.';
  static const notFound = '존재하지 않는 지원자예요.';
  static const notRemoved = '지웠다고 했는데 목록에 그대로 있어요. 잠시 후 다시 확인해 주세요.';
}

/// 상태 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class WaitingStatusPill extends StatelessWidget {
  const WaitingStatusPill({super.key, required this.status});

  final WaitingStatus status;

  static IconData iconOf(WaitingStatus s) => switch (s) {
    WaitingStatus.beforeSignup => Icons.person_outline,
    WaitingStatus.rejected => Icons.close,
  };

  static SmashBadgeTone toneOf(WaitingStatus s) => switch (s) {
    WaitingStatus.beforeSignup => SmashBadgeTone.info,
    WaitingStatus.rejected => SmashBadgeTone.danger,
  };

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = SmashBadge.colorsFor(toneOf(status));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SmashRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(iconOf(status), size: 14, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: SmashLabel(
                status.label,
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

// ---------------------------------------------------------------- 확인 시트 (서버 코드로 확인한 영향)

/// 불합격 처리. 서버: 가입 전 계정의 상태만 불합격으로 바꾼다. 그러면 가입이 `NOT_ALLOWED`로 막힌다 (`AdminMemberService.reject`, `AuthService.signup`).
/// 지원서는 건드리지 않고 알림도 없다
ActivityConfirmData rejectWaitingConfirm(String name) => ActivityConfirmData(
  title: '$name님을 불합격 처리할까요?',
  effects: const [
    (Icons.block, '이 사람은 가입코드가 있어도 가입할 수 없어요.'),
    (Icons.description_outlined, '지원서의 상태는 바뀌지 않아요.'),
    (Icons.notifications_off_outlined, '알림은 가지 않아요.'),
    (Icons.undo, '불합격 탭에서 언제든 취소할 수 있어요.'),
  ],
  confirmLabel: '불합격 처리하기',
  destructive: true,
);

/// 불합격 취소. 서버: 불합격 계정을 가입 전 상태로 되돌린다 (`AdminMemberService.restore`)
ActivityConfirmData restoreWaitingConfirm(String name) => ActivityConfirmData(
  title: '$name님의 불합격을 취소할까요?',
  effects: const [
    (Icons.undo, '가입 전 상태로 돌아와요.'),
    (Icons.how_to_reg_outlined, '이 사람이 가입코드와 학번으로 가입하면 부원이 돼요.'),
    (Icons.notifications_off_outlined, '알림은 가지 않아요.'),
  ],
  confirmLabel: '불합격 취소하기',
);

/// 삭제. 서버(`WithdrawalService.eraseAccount`): 이름, 학번, 학과, 전화번호를 지우고(계정 행은 익명으로 남는다) 로그인 정보와 가능 요일 등을 삭제한다.
/// 이 학번의 지원서는 이름, 연락처, 답변, 메모를 지우고 합격 상태는 그대로 둔다. 되돌리는 기능이 없다
ActivityConfirmData deleteWaitingConfirm(String name) => ActivityConfirmData(
  title: '$name님을 삭제할까요?',
  effects: const [
    (Icons.delete_outline, '이름, 학번, 학과, 전화번호가 지워지고 가능 요일도 삭제돼요. 되돌릴 수 없어요.'),
    (
      Icons.description_outlined,
      '이 학번의 지원서도 이름과 연락처, 답변, 메모가 지워져요. 합격한 지원서는 합격으로 남아요.',
    ),
    (Icons.person_add_alt_1_outlined, '다시 받으려면 새 지원서를 합격시키거나 직접 등록해야 해요.'),
  ],
  confirmLabel: '삭제하기',
  destructive: true,
);
