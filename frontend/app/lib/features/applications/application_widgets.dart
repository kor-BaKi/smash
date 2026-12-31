import 'package:flutter/material.dart';

import '../../core/error/error_messages.dart';
import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'application_models.dart';
import 'applications_provider.dart' show FormToggleResult;
import 'form_accept_status.dart' show FormAvailability;

/// 상태 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class ApplicationStatusPill extends StatelessWidget {
  const ApplicationStatusPill({super.key, required this.status});

  final ApplicationStatus status;

  static IconData iconOf(ApplicationStatus s) => switch (s) {
    ApplicationStatus.pending => Icons.hourglass_empty,
    ApplicationStatus.accepted => Icons.check,
    ApplicationStatus.rejected => Icons.close,
  };

  static SmashBadgeTone toneOf(ApplicationStatus s) => switch (s) {
    ApplicationStatus.pending => SmashBadgeTone.warning,
    ApplicationStatus.accepted => SmashBadgeTone.info,
    ApplicationStatus.rejected => SmashBadgeTone.danger,
  };

  @override
  Widget build(BuildContext context) =>
      _Pill(icon: iconOf(status), label: status.label, tone: toneOf(status));
}

/// 같은 학번의 계정이 이미 있다는 표시 (처리 대기 지원서에 붙는다)
class AlreadyMemberPill extends StatelessWidget {
  const AlreadyMemberPill({super.key});

  static const label = '이미 부원이에요';

  @override
  Widget build(BuildContext context) => const _Pill(
    icon: Icons.how_to_reg_outlined,
    label: label,
    tone: SmashBadgeTone.neutral,
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.tone});

  final IconData icon;
  final String label;
  final SmashBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = SmashBadge.colorsFor(tone);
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
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
            Flexible(
              child: SmashLabel(
                label,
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

/// 전체 합격. [willAccept]와 [willSkip]은 서버 목록으로 미리 센 값이다 (처리 대기 지원서 중 이미 부원이 아닌 것과 이미 부원인 것).
/// 서버: 처리 대기 지원서를 잠그고 읽어 이미 부원인 지원서(같은 학번의 계정이 있음)는 건너뛰고(상태 그대로),
/// 나머지는 합격으로 바꾸고 부원 계정(가입 전)과 가능 요일을 만든다 (`ApplicationService.acceptAll`)
ActivityConfirmData acceptAllConfirm({
  required int willAccept,
  required int willSkip,
}) => ActivityConfirmData(
  title: '전체 합격을 할까요?',
  effects: [
    (
      Icons.groups_outlined,
      willSkip > 0
          ? '$willAccept명이 합격하고, $willSkip명은 이미 부원이라 건너뛰어요. 건너뛴 지원서는 처리 대기에 남아요.'
          : '$willAccept명이 합격해요.',
    ),
    (
      Icons.person_add_alt_1_outlined,
      '합격한 지원자마다 부원 계정이 만들어져요. 지원자가 앱에서 가입하면 부원이 돼요.',
    ),
    (Icons.notifications_off_outlined, '지원자에게 알림은 가지 않아요.'),
    (Icons.block, '전체 합격은 되돌릴 수 없어요. 한 번에 취소하는 기능이 없어요.'),
  ],
  confirmLabel: '전체 합격하기',
  destructive: true,
);

/// 개별 합격 (서버: 지원서를 합격으로 바꾸고 부원 계정(가입 전)과 희망 조의 가능 요일을 만든다. 알림 없음. `ApplicationService.accept`)
ActivityConfirmData acceptConfirm(String name) => ActivityConfirmData(
  title: '$name님을 합격 처리할까요?',
  effects: const [
    (Icons.person_add_alt_1_outlined, '부원 계정이 만들어져요. 지원자가 앱에서 가입하면 부원이 돼요.'),
    (Icons.calendar_month_outlined, '지원서의 희망 활동 시간이 가능 요일로 함께 등록돼요.'),
    (Icons.notifications_off_outlined, '지원자에게 알림은 가지 않아요.'),
    (Icons.block, '합격을 되돌리는 버튼은 없어요. 잘못 합격시켰다면 가입 대기 관리에서 계정을 지워야 해요.'),
  ],
  confirmLabel: '합격 처리하기',
);

/// 불합격 (서버: 지원서 상태만 불합격으로 바꾼다. 계정은 만들지 않는다. 알림 없음. `ApplicationService.reject`)
ActivityConfirmData rejectConfirm(String name) => ActivityConfirmData(
  title: '$name님을 불합격 처리할까요?',
  effects: const [
    (Icons.close, '지원서가 불합격으로 바뀌어요. 부원 계정은 만들어지지 않아요.'),
    (Icons.notifications_off_outlined, '지원자에게 알림은 가지 않아요.'),
    (Icons.undo, '불합격 탭에서 언제든 취소할 수 있어요. 취소하면 처리 대기로 돌아와요.'),
  ],
  confirmLabel: '불합격 처리하기',
  destructive: true,
);

/// 불합격 취소 (서버: 지원서 상태를 처리 대기로 되돌린다. `ApplicationService.cancelReject`)
ActivityConfirmData cancelRejectConfirm(String name) => ActivityConfirmData(
  title: '$name님의 불합격을 취소할까요?',
  effects: const [
    (Icons.undo, '지원서가 처리 대기로 돌아와요.'),
    (Icons.person_off_outlined, '부원 계정은 만들어지지 않아요. 합격은 따로 처리해야 해요.'),
  ],
  confirmLabel: '불합격 취소하기',
);

/// 메모 삭제 (서버: 메모 행을 지운다. 누가 썼는지와 상관없이 지워진다. `ApplicationService.deleteMemo`)
ActivityConfirmData deleteMemoConfirm() => const ActivityConfirmData(
  title: '메모를 지울까요?',
  effects: [(Icons.delete_outline, '지운 메모는 되돌릴 수 없어요.')],
  confirmLabel: '메모 지우기',
  destructive: true,
);

/// 탈퇴한 지원자의 지원서를 합격시키려 할 때의 안내 (서버 409 APPLICATION_ANONYMIZED. 서버 문구를 그대로 쓰지 않는다)
const anonymizedAcceptMessage = '탈퇴한 지원자의 지원서는 합격 처리할 수 없어요.';

/// 지원 접수 끄기 확인 (서버: 접수 상태 값만 바꾼다. 지원서 제출은 이 값이 켜져 있고 기간 안일 때만 받는다. `ApplicationService.submit`).
/// 켜져 있는 두 상태에서만 부른다: 접수 중(OPEN)은 "접수를 멈출까요?", 접수 예정(NOT_STARTED)은 "접수 예정을 끌까요?".
/// 저장된 기간이 있으면 "다시 켜기 전까지는 접수 기간이 되어도 받지 않아요."를 알린다 (끈 접수는 기간이 되어도 자동으로 켜지지 않는다)
ActivityConfirmData closeFormConfirm({
  FormAvailability availability = FormAvailability.open,
  bool hasPeriod = false,
}) {
  final scheduled = availability == FormAvailability.notStarted;
  return ActivityConfirmData(
    title: scheduled ? '접수 예정을 끌까요?' : '접수를 멈출까요?',
    effects: [
      if (!scheduled) ...[
        (Icons.lock_outline, '지금부터 새 지원서를 받지 않아요.'),
        (Icons.description_outlined, '이미 낸 지원서는 그대로예요.'),
      ],
      if (scheduled || hasPeriod)
        (Icons.schedule, '다시 켜기 전까지는 접수 기간이 되어도 받지 않아요.'),
      (Icons.undo, '언제든 다시 켤 수 있어요.'),
    ],
    confirmLabel: scheduled ? '접수 예정 끄기' : '접수 멈추기',
    destructive: true,
  );
}

/// 지원 접수 열기와 닫기 결과 안내. 지원서 관리와 지원서 양식 관리가 같은 문구를 쓴다. 안내가 없으면 null
({String text, bool error})? formToggleMessage(
  FormToggleResult result,
  bool open, {
  Object? error,
}) {
  switch (result) {
    case FormToggleResult.done:
      return (text: open ? '지원을 다시 받아요.' : '접수를 멈췄어요.', error: false);
    case FormToggleResult.failedRechecked:
      return (
        text: ErrorMessages.concurrentOr(
          error,
          '바꾸지 못했어요. 서버의 접수 상태를 다시 확인했어요. 잠시 후 다시 시도해 주세요.',
        ),
        error: true,
      );
    case FormToggleResult.failedUnverified:
      return (text: '바꾸지 못했고 접수 상태도 확인하지 못했어요. 당겨서 새로고침해 주세요.', error: true);
    case FormToggleResult.ignored:
      return null;
  }
}

ActivityConfirmData openFormConfirm() => const ActivityConfirmData(
  title: '지원을 다시 받을까요?',
  effects: [
    (Icons.lock_open_outlined, '지원자가 지원서를 낼 수 있어요.'),
    (Icons.undo, '언제든 다시 마감할 수 있어요.'),
  ],
  confirmLabel: '지원 받기',
);
