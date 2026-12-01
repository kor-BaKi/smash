import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../colors.dart';
import '../haptics.dart';
import '../motion.dart';
import '../motion_context.dart';
import '../radius.dart';
import '../shadows.dart';
import '../spacing.dart';
import '../typography.dart';
import 'smash_label.dart';
import 'smash_pressable.dart';

/// 하단 탭 한 칸의 내용. 라벨은 항상 보인다 (아이콘만 두지 않는다).
class SmashNavDestination {
  const SmashNavDestination({
    required this.label,
    required this.icon,
    this.selectedIcon,
    this.badgeCount = 0,
  }) : assert(badgeCount >= 0);

  final String label;
  final IconData icon;

  /// 선택됐을 때의 아이콘. 없으면 [icon]
  final IconData? selectedIcon;

  /// 0이면 숨긴다. 99를 넘으면 "99+"
  final int badgeCount;
}

/// 화면 아래에 떠 있는 반투명 하단 탭 막대 (탭 2~5개).
///
/// - **떠 있는 모양:** 좌우 여백을 두고 아래 안전 영역 위에 뜬 알약형 막대다. 뒤의 내용은 흐림 효과([blurSigma])와
///   반투명한 흰색([barOpacity])으로 비친다. 흐림은 막대 모양 안쪽에만 적용한다
/// - **대비:** 선택하지 않은 칸의 글자와 아이콘은 본문색([SmashColors.text])이다. 막대가 많이 비치므로 보조 글자색으로는
///   어두운 내용 위에서 4.5:1에 못 미친다. 본문색은 막대 뒤가 검정이어도 [barOpacity]에서 기준을 넉넉히 넘는다
/// - **시스템 고대비**(`MediaQuery.highContrast`)에서는 흐림 없이 불투명한 흰색과 조작 요소 테두리색 선으로 그린다
/// - 이 위젯의 높이에는 위 여백([topGap])과 아래 여백(안전 영역, 최소 [minBottomGap])이 들어 있다. [SmashScaffold]의
///   `floatingBottom`으로 놓으면 본문이 막대 뒤까지 이어지고, 본문의 `MediaQuery.padding.bottom`이 이 높이가 된다
/// - 선택은 색뿐 아니라 칸 전체의 알약, 굵은 글자, 스크린리더의 "선택됨"으로 구분한다
/// - **선택 애니메이션:** 탭을 누르면 알약이 이전 칸에서 새 칸으로 옮겨 가고, 아이콘과 라벨의 색과 글자 굵기가 같은 시간에 바뀌며,
///   아이콘은 가운데쯤에서 채운 모양으로 바뀐다 (아이콘 크기는 바꾸지 않아 칸 높이가 흔들리지 않는다). 길이는 모션 토큰
///   [SmashMotion.base](200ms), 곡선은 [SmashMotion.easeInOut] 하나다. 시스템에서 동작 줄이기를 켜면 바로 바뀐다.
///   끝나기 전에 다른 탭을 눌러도 지금 값에서 이어서 움직이고 알약은 항상 하나다. 칸의 위치와 크기, 터치 영역, 스크린리더 "선택됨"은
///   애니메이션과 상관없이 바로 바뀐다
/// - 라벨은 13sp(caption 토큰과 같은 크기)이고 글자 확대를 1.3배까지만 따라간다 (탭 5개가 한 줄에 들어가야 하므로). 시스템 설정은 바꾸지 않는다
/// - 이미 선택된 탭을 다시 눌러도 [onSelected]가 불린다 (맨 위로 돌아가기 등은 화면이 정한다)
class SmashBottomNav extends StatelessWidget {
  const SmashBottomNav({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  }) : assert(destinations.length >= 2 && destinations.length <= 5, '탭은 2~5개'),
       assert(selectedIndex >= 0 && selectedIndex < destinations.length);

  /// 떠 있는 막대 자체의 높이
  static const double minHeight = 64;
  static const double maxLabelScale = 1.3;

  /// 막대 안쪽 여백. 선택 알약과 칸은 이 안에 놓인다
  static const double barPadding = SmashSpacing.xs;

  /// 선택 알약(칸 전체)의 높이
  static const double pillHeight = minHeight - barPadding * 2;

  /// 막대 위 여백 (내용과 막대 사이)
  static const double topGap = SmashSpacing.sm;

  /// 아래 안전 영역이 없거나 작은 기기에서 화면 아래와 막대 사이의 최소 여백
  static const double minBottomGap = 12;

  /// 막대의 흰색 불투명도
  static const double barOpacity = 0.60;

  /// 뒤 내용에 주는 흐림의 세기
  static const double blurSigma = 12;

  /// 막대 그림자를 그리는 위젯의 키
  static const shadowKey = ValueKey('smash-bottom-nav-shadow');

  /// 막대 위젯의 키 (테스트가 떠 있는 막대의 위치를 찾는다)
  static const barKey = ValueKey('smash-bottom-nav-bar');

  /// 탭 수에 따른 좌우 여백: 탭이 적으면 막대를 좁혀 가운데에 모은다
  static double sideGap(int count) => switch (count) {
    <= 3 => 40,
    4 => SmashSpacing.md,
    _ => SmashSpacing.sm,
  };

  /// 선택 알약 위젯의 키 (테스트가 알약 위치를 찾는다)
  static const highlightKey = ValueKey('smash-bottom-nav-highlight');

  final List<SmashNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static String badgeText(int count) => count > 99 ? '99+' : '$count';

  @override
  Widget build(BuildContext context) {
    final count = destinations.length;
    final highContrast = MediaQuery.highContrastOf(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final radius = SmashRadius.circular(SmashRadius.full);

    final content = MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxLabelScale,
      child: Padding(
        padding: const EdgeInsets.all(barPadding),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = constraints.maxWidth / count;
            return Stack(
              children: [
                // 선택 알약: 선택된 칸으로 옮겨 간다 (동작 줄이기에서는 바로 옮겨 간다)
                AnimatedPositioned(
                  duration: context.moveDuration(SmashMotion.base),
                  curve: SmashMotion.easeInOut,
                  left: selectedIndex * cellWidth,
                  top: 0,
                  width: cellWidth,
                  height: pillHeight,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: highlightKey,
                      decoration: BoxDecoration(
                        color: SmashColors.brandTint,
                        borderRadius: radius,
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _NavItem(
                          destination: destinations[i],
                          selected: i == selectedIndex,
                          position: i + 1,
                          total: count,
                          onPressed: () => onSelected(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );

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
      child: content,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        sideGap(count),
        topGap,
        sideGap(count),
        safeBottom > minBottomGap ? safeBottom : minBottomGap,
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
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                  ),
                  child: face,
                ),
        ),
      ),
    );
  }
}

/// 둥근 상자의 **바깥에만** 그림자를 그린다. 상자가 반투명하면 [BoxDecoration]의 그림자는 상자 안쪽에도 비쳐
/// 아래쪽이 회색으로 보이므로, 상자 모양을 잘라 내고 그린다
class SmashOuterShadowPainter extends CustomPainter {
  const SmashOuterShadowPainter({required this.shadows, required this.radius});

  final List<BoxShadow> shadows;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).scaleRadii();
    var reach = 0.0;
    for (final s in shadows) {
      final extent = s.blurRadius * 2 + s.spreadRadius + s.offset.distance;
      if (extent > reach) reach = extent;
    }
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect((Offset.zero & size).inflate(reach)),
        Path()..addRRect(box),
      ),
    );
    for (final s in shadows) {
      canvas.drawRRect(
        box.shift(s.offset).inflate(s.spreadRadius),
        s.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SmashOuterShadowPainter oldDelegate) =>
      oldDelegate.shadows != shadows || oldDelegate.radius != radius;
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.position,
    required this.total,
    required this.onPressed,
  });

  final SmashNavDestination destination;
  final bool selected;
  final int position;
  final int total;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final count = destination.badgeCount;
    final label =
        '${destination.label}, $position/$total'
        '${count > 0 ? ', 새 항목 ${SmashBottomNav.badgeText(count)}개' : ''}';

    return Semantics(
      selected: selected,
      child: SmashPressable(
        onPressed: onPressed,
        semanticLabel: label,
        haptic: selected ? null : SmashHaptic.selection,
        borderRadius: SmashRadius.circular(SmashRadius.full),
        minSize: const Size(
          SmashSpacing.minTouchTarget,
          SmashBottomNav.pillHeight,
        ),
        builder: (context, states) {
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1.0 : 0.0),
            duration: context.moveDuration(SmashMotion.base),
            curve: SmashMotion.easeInOut,
            builder: (context, t, _) {
              final color = Color.lerp(
                SmashColors.text,
                SmashColors.brand,
                t,
              )!;
              return Container(
                constraints: const BoxConstraints(
                  minHeight: SmashBottomNav.pillHeight,
                ),
                // 알약 배경은 위에서 옮겨 다니는 하나가 그린다. 여기서는 키보드 포커스 표시만 그린다
                foregroundDecoration: states.contains(WidgetState.focused)
                    ? BoxDecoration(
                        borderRadius: SmashRadius.circular(SmashRadius.full),
                        border: Border.all(color: SmashColors.text, width: 2),
                      )
                    : null,
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 40,
                          height: 24,
                          child: Icon(
                            t >= 0.5
                                ? (destination.selectedIcon ?? destination.icon)
                                : destination.icon,
                            size: 24,
                            color: color,
                          ),
                        ),
                        if (count > 0)
                          Positioned(
                            top: -2,
                            right: -4,
                            child: _Badge(
                              text: SmashBottomNav.badgeText(count),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SmashLabel(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: SmashText.body.copyWith(
                        fontSize: 13,
                        height: 1.2,
                        color: color,
                        fontWeight: FontWeight.lerp(
                          FontWeight.w400,
                          FontWeight.w600,
                          t,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SmashColors.danger,
          borderRadius: SmashRadius.circular(SmashRadius.full),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
          child: Center(
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: SmashLabel(
                text,
                style: SmashText.caption.copyWith(
                  fontSize: 11,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  color: SmashColors.onBrand,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
