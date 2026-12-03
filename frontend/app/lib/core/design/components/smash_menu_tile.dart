import 'package:flutter/material.dart';

import '../colors.dart';
import '../radius.dart';
import '../spacing.dart';
import '../typography.dart';
import 'smash_label.dart';
import 'smash_pressable.dart';

/// 메뉴 타일의 배치.
enum SmashMenuTileLayout {
  /// 세로로 쌓는다: 위에 아이콘과 이동 표시, 아래에 이름과 설명. 2열 격자의 한 칸에 쓴다
  compact,

  /// 가로로 놓는다: 왼쪽에 아이콘, 가운데 이름과 설명, 오른쪽에 이동 표시. 한 줄을 다 쓰는 타일에 쓴다
  wide,
}

/// 눌러서 다른 화면으로 가는 메뉴 한 칸 (운영 탭의 기능 하나). 흰 카드(모서리 26, 테두리 없음) 위에
/// 연한 주색 면 위의 진한 주색 아이콘, 이름, 한 줄 설명이 놓인다.
///
/// - **이동한다는 표시는 글자(›)가 아니라 아이콘**(오른쪽의 chevron)이다. 아이콘은 장식이라 스크린리더가 읽지 않는다
/// - 스크린리더는 "이름, 설명"을 한 번에 읽는 버튼으로 읽는다. 색에만 의존하지 않도록 이름 글자는 항상 있다
/// - 눌린 면은 [SmashColors.surfacePressed]이고 터치 영역은 카드 전체다 (높이는 48 이상)
/// - 이름과 설명은 줄바꿈된다 (글자가 커져도 잘리지 않는다). 폭이 좁거나 글자가 클 때 2열을 1열로 바꾸는 것은 놓는 쪽의 몫이다
///
/// 같은 높이로 나란히 놓을 때는 `IntrinsicHeight`로 감싼다 (타일은 주어진 높이를 채운다. 정렬 방식과 상관없이 그렇다).
class SmashMenuTile extends StatelessWidget {
  const SmashMenuTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.description,
    this.layout = SmashMenuTileLayout.compact,
  });

  final IconData icon;
  final String title;
  final String? description;
  final VoidCallback onTap;
  final SmashMenuTileLayout layout;

  /// 아이콘 면의 한 변
  static const double iconBoxSize = 40;

  Widget _iconBox() => DecoratedBox(
    decoration: BoxDecoration(
      color: SmashColors.brandTint,
      borderRadius: SmashRadius.circular(SmashRadius.md),
    ),
    child: SizedBox.square(
      dimension: iconBoxSize,
      child: ExcludeSemantics(
        child: Icon(icon, size: 24, color: SmashColors.brandDeep),
      ),
    ),
  );

  Widget get _chevron => const ExcludeSemantics(
    child: Icon(
      Icons.chevron_right,
      size: 24,
      color: SmashColors.textSecondary,
    ),
  );

  Widget get _texts => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      SmashLabel(title, style: SmashText.bodyStrong),
      if (description != null) ...[
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(description!, style: SmashText.caption),
      ],
    ],
  );

  Widget _content() => switch (layout) {
    SmashMenuTileLayout.compact => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [_iconBox(), const Spacer(), _chevron],
        ),
        const SizedBox(height: SmashSpacing.md - 4),
        _texts,
      ],
    ),
    SmashMenuTileLayout.wide => Row(
      children: [
        _iconBox(),
        const SizedBox(width: SmashSpacing.md),
        Expanded(child: _texts),
        const SizedBox(width: SmashSpacing.sm),
        _chevron,
      ],
    ),
  };

  @override
  Widget build(BuildContext context) {
    final radius = SmashRadius.circular(SmashRadius.lg);
    return SmashPressable(
      onPressed: onTap,
      borderRadius: radius,
      semanticLabel: description == null ? title : '$title, $description',
      builder: (context, states) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: states.contains(WidgetState.focused)
              ? Border.all(color: SmashColors.text, width: 2)
              : null,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: states.contains(WidgetState.pressed)
                ? SmashColors.surfacePressed
                : SmashColors.surface,
            borderRadius: radius,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.all(SmashSpacing.md),
              child: _content(),
            ),
          ),
        ),
      ),
    );
  }
}
