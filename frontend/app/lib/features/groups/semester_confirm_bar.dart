import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/radius.dart';
import '../../core/design/shadows.dart';
import '../../core/design/spacing.dart';

/// 새 학기 조 편성의 "N명 배정 확정하기" 바: 화면 아래에 독립적으로 떠 있는 알약형 막대.
/// 홈의 하단 내비게이션([SmashBottomNav])과 같은 느낌으로 그린다: 좌우 여백, 아래 안전 영역 위에 뜸,
/// 반투명한 흰색과 흐림, 바깥에만 그려지는 그림자, 알약형 모서리. 공용 컴포넌트는 고치지 않고 이 페이지에서만 쓴다.
///
/// [SmashScaffold]의 `bottom`에 `floatingBottom: true`로 놓는다. 본문은 막대 뒤까지 이어지므로 목록 맨 아래에
/// `MediaQuery.paddingOf(context).bottom`(= 막대 높이 + 여백 + 안전 영역)만큼 여백을 둔다.
/// 막대의 높이에는 위 여백과 아래 여백(안전 영역, 최소 [minBottomGap])이 들어 있다
class SemesterConfirmBar extends StatelessWidget {
  const SemesterConfirmBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  static const barKey = ValueKey('semester-confirm-bar');
  static const shadowKey = ValueKey('semester-confirm-bar-shadow');

  /// 위 여백 (내용과 막대 사이)
  static const double topGap = SmashSpacing.sm;

  /// 안전 영역이 없거나 작은 기기에서 화면 아래와 막대 사이의 최소 여백
  static const double minBottomGap = 12;

  /// 막대의 흰색 불투명도 (하단 내비게이션과 같다)
  static const double barOpacity = SmashBottomNav.barOpacity;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final radius = SmashRadius.circular(SmashRadius.full);
    final face = DecoratedBox(
      key: barKey,
      decoration: BoxDecoration(
        color: highContrast
            ? SmashColors.surface
            : SmashColors.surface.withValues(alpha: barOpacity),
        borderRadius: radius,
        border: Border.all(
          color: highContrast ? SmashColors.border : SmashColors.line,
        ),
      ),
      child: Padding(
        // 알약 모서리 안쪽에 버튼 모서리가 들어가도록 좌우를 넉넉히 둔다
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.md,
          vertical: SmashSpacing.sm,
        ),
        child: SmashButton(
          label: label,
          isLoading: isLoading,
          onPressed: onPressed,
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        SmashSpacing.md,
        topGap,
        SmashSpacing.md,
        math.max(safeBottom, minBottomGap),
      ),
      child: CustomPaint(
        key: shadowKey,
        painter: const SmashOuterShadowPainter(
          shadows: SmashShadows.elevation2,
          radius: SmashRadius.full,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: highContrast
              ? face
              : BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: SmashBottomNav.blurSigma,
                    sigmaY: SmashBottomNav.blurSigma,
                  ),
                  child: face,
                ),
        ),
      ),
    );
  }
}
