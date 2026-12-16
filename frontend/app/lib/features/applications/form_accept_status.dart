import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';

/// 지원 접수의 세 가지 상태. 서버가 준 두 값만으로 정한다 (앱은 자기 시계로 기간을 판단하지 않는다):
/// - `isActive`: 임원이 켠 접수 스위치
/// - `accepting`: 서버가 계산한 실제 접수 여부 (스위치가 켜져 있고, 시작 시각 이상이고, 마감 시각 미만)
///
/// 서버가 이전 버전이라 `accepting`이 없으면 `isActive` 값으로 대신한다 (호환)
enum FormAcceptStatus {
  /// 받는 중 (accepting이 true)
  accepting,

  /// 임원이 접수를 꺼 둠 (isActive가 false)
  off,

  /// 스위치는 켜져 있지만 지금은 지원 기간이 아니라서 받지 않음 (isActive가 true이고 accepting이 false)
  outOfPeriod;

  static FormAcceptStatus of({
    required bool isActive,
    required bool accepting,
  }) {
    if (accepting) return FormAcceptStatus.accepting;
    return isActive ? FormAcceptStatus.outOfPeriod : FormAcceptStatus.off;
  }

  /// 서버 응답에서 읽는다. `accepting`이 없거나 불리언이 아니면 `isActive`를 쓴다
  static ({bool isActive, bool accepting}) parse(Map<String, dynamic> json) {
    final active = json['isActive'] is bool ? json['isActive'] as bool : false;
    final accepting = json['accepting'] is bool
        ? json['accepting'] as bool
        : active;
    return (isActive: active, accepting: accepting);
  }

  /// 상태 알약과 스위치 옆에 보이는 이름 (색만으로 구분하지 않도록 아이콘과 함께 쓴다)
  String get label => switch (this) {
    accepting => '접수 중',
    off => '접수 꺼짐',
    outOfPeriod => '기간 때문에 받지 않음',
  };

  IconData get icon => switch (this) {
    accepting => Icons.lock_open_outlined,
    off => Icons.lock_outline,
    outOfPeriod => Icons.schedule,
  };

  /// "지원 접수" 스위치 아래 설명
  String get switchDescription => switch (this) {
    accepting => '지금 지원서를 받고 있어요.',
    off => '지금은 접수를 꺼 뒀어요.',
    outOfPeriod => '접수는 켜져 있지만 지금은 받지 않아요.',
  };
}

/// 기간 때문에 받지 않을 때의 안내 (두 화면과 스위치를 켠 직후의 알림이 같은 문구를 쓴다)
const outOfPeriodNotice =
    '접수는 켜져 있지만 지금은 지원 기간이 아니라서 받지 않아요. 기간을 바꾸거나 정하지 않음으로 해 주세요.';

/// 기간이 접수에 주는 영향 (기간 안내 줄과 기간 시트가 같은 문구를 쓴다)
const periodHelp =
    '마감 시각이 되면 자동으로 접수가 닫혀요. 시작 시각을 정하면 그 시각부터 받아요. 기간을 정하지 않으면 접수 스위치로만 열고 닫아요.';

/// 접수 상태 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class FormAcceptPill extends StatelessWidget {
  const FormAcceptPill({super.key, required this.status});

  final FormAcceptStatus status;

  static SmashBadgeTone toneOf(FormAcceptStatus s) => switch (s) {
    FormAcceptStatus.accepting => SmashBadgeTone.info,
    FormAcceptStatus.off => SmashBadgeTone.neutral,
    FormAcceptStatus.outOfPeriod => SmashBadgeTone.warning,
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
            ExcludeSemantics(
              child: Icon(status.icon, size: 14, color: foreground),
            ),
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
