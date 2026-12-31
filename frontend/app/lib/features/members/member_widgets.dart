import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';

/// 목록과 상세가 같이 쓰는 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class MemberPill extends StatelessWidget {
  const MemberPill({
    super.key,
    required this.icon,
    required this.label,
    this.tone = SmashBadgeTone.neutral,
  });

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

/// 임원 표시
class MemberAdminPill extends StatelessWidget {
  const MemberAdminPill({super.key});

  @override
  Widget build(BuildContext context) => const MemberPill(
    icon: Icons.admin_panel_settings_outlined,
    label: '임원',
    tone: SmashBadgeTone.info,
  );
}

/// 권한 알약: 임원은 주색 계열, 부원은 중립 회색 계열이다 (아이콘과 글자를 함께 써서 색만으로 구분하지 않는다)
class MemberRolePill extends StatelessWidget {
  const MemberRolePill({super.key, required this.isAdmin});

  final bool isAdmin;

  @override
  Widget build(BuildContext context) => isAdmin
      ? const MemberAdminPill()
      : const MemberPill(icon: Icons.person_outline, label: '부원');
}

/// 조 칩. 조가 없으면(groupId가 null) "미배정"을 노랑(warning)으로 눈에 띄게 보인다
class MemberGroupPill extends StatelessWidget {
  const MemberGroupPill({super.key, required this.label});

  /// null이면 미배정
  final String? label;

  @override
  Widget build(BuildContext context) => label == null
      ? const MemberPill(
          icon: Icons.warning_amber_outlined,
          label: '미배정',
          tone: SmashBadgeTone.warning,
        )
      : MemberPill(icon: Icons.groups_outlined, label: label!);
}

// ---------------------------------------------------------------- 확인 시트 문구

/// 권한 바꾸기 확인. 서버: `/admin/**`은 임원만 부를 수 있다 (`SecurityConfig`). 마지막 임원은 부원으로 바꿀 수 없다 (`LAST_ADMIN`)
ActivityConfirmData roleChangeConfirm(String name, {required bool toAdmin}) =>
    toAdmin
    ? ActivityConfirmData(
        title: '$name님을 임원으로 지정할까요?',
        effects: const [
          (Icons.admin_panel_settings_outlined, '운영 메뉴의 기능을 모두 쓸 수 있게 돼요.'),
          (Icons.undo, '언제든 부원으로 바꿀 수 있어요. 마지막 임원만은 바꿀 수 없어요.'),
        ],
        confirmLabel: '임원으로 지정하기',
      )
    : ActivityConfirmData(
        title: '$name님을 부원으로 바꿀까요?',
        effects: const [
          (Icons.lock_outline, '운영 메뉴의 기능을 쓸 수 없게 돼요.'),
          (Icons.undo, '언제든 다시 임원으로 지정할 수 있어요.'),
        ],
        confirmLabel: '부원으로 바꾸기',
      );

/// 메모 삭제 확인
ActivityConfirmData deleteNoteConfirm() => const ActivityConfirmData(
  title: '메모를 지울까요?',
  effects: [(Icons.delete_outline, '지운 메모는 되돌릴 수 없어요.')],
  confirmLabel: '메모 지우기',
  destructive: true,
);

/// 부원 삭제에서 알리는 영향. 서버(`WithdrawalService.eraseAccount`)가 하는 일만 적는다:
/// 이름과 학번을 익명으로 바꾸고 학과와 전화번호를 지우며, 가능 요일과 이 부원에 대한 메모를 지우고, 조장과 부조장 자리를 비운다.
/// 삭제한 뒤 참석과 회비 기록이 화면에 어떻게 보이는지는 확인하지 못했으므로 적지 않는다
const List<(IconData, String)> deleteMemberEffects = [
  (Icons.delete_outline, '이름과 학번이 익명으로 바뀌고, 학과와 전화번호가 지워져요. 되돌릴 수 없어요.'),
  (Icons.event_busy_outlined, '가능 요일과 이 부원에 대한 메모가 지워져요.'),
  (Icons.groups_outlined, '조장이나 부조장이면 그 자리가 비어요.'),
  (Icons.person_off_outlined, '이 부원은 더 이상 이 계정으로 로그인할 수 없어요.'),
];

const String deleteMemberAckLabel = '되돌릴 수 없다는 것을 확인했어요';
