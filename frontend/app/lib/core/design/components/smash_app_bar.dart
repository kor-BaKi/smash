import 'package:flutter/material.dart';

import '../colors.dart';
import '../no_char_break.dart';
import '../spacing.dart';
import '../typography.dart';
import 'smash_icon_button.dart';
import 'smash_label.dart';
import 'smash_system_ui.dart';

/// 화면 위쪽 막대. 높이 56 (상태 표시줄 영역은 따로 더해진다), 그림자 없이 아래 선 하나.
/// 큰 글자에서 제목이 두 줄이 되면 그만큼만 높아진다
///
/// - [onBack]을 주면 왼쪽에 뒤로 가기 버튼이 생긴다. 어디로 돌아갈지는 화면이 정한다
///   (이 위젯은 내비게이션을 모른다). 첫 화면에는 주지 않는다
/// - 제목은 한 줄이다. 글자를 키운 기기에서 한 줄에 들어가지 않으면 두 줄까지 보이고, 그래도 넘치면 두 줄에 들어갈 때까지
///   글자를 줄인다 (기본 크기보다 작아지지는 않고, 기본 크기로도 넘치면 줄을 더 쓴다). 그래서 잘리지 않는다.
///   글자를 키우지 않은 기기에서는 길면 말줄임이다. 스크린리더는 제목(heading)으로 읽는다
/// - [actions]의 각 위젯은 48dp 터치 영역을 스스로 지킨다 (SmashIconButton 권장)
class SmashAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SmashAppBar({
    super.key,
    required this.title,
    this.onBack,
    this.backLabel = '뒤로',
    this.leading,
    this.actions = const [],
    this.showDivider = true,
  });

  static const double height = 56;

  /// 막대가 높아질 수 있는 한도. 실제 높이는 제목이 정한다 (Scaffold는 앱바의 실제 높이만큼만 자리를 준다)
  static const double maxHeight = 400;

  final String title;
  final VoidCallback? onBack;
  final String backLabel;

  /// 지정하면 뒤로 가기 버튼 대신 쓴다
  final Widget? leading;
  final List<Widget> actions;
  final bool showDivider;

  @override
  Size get preferredSize => const Size.fromHeight(maxHeight);

  @override
  Widget build(BuildContext context) {
    final start =
        leading ??
        (onBack == null
            ? null
            : SmashIconButton(
                icon: Icons.arrow_back,
                semanticLabel: backLabel,
                onPressed: onBack,
              ));

    return SmashSystemUiRegion(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SmashColors.surface,
          border: showDivider
              ? const Border(bottom: BorderSide(color: SmashColors.line))
              : null,
        ),
        child: SafeArea(
          bottom: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: height),
            child: Row(
              children: [
                if (start != null)
                  Padding(
                    padding: const EdgeInsets.only(left: SmashSpacing.xs),
                    child: _side(start),
                  )
                else
                  const SizedBox(width: SmashSpacing.md),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SmashSpacing.sm,
                    ),
                    child: Semantics(header: true, child: _Title(title)),
                  ),
                ),
                for (final action in actions) _side(action),
                const SizedBox(width: SmashSpacing.xs),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 제목 옆의 단추는 막대가 높아져도 기본 높이를 넘지 않는다
  Widget _side(Widget child) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: height),
    child: child,
  );
}

class _Title extends StatelessWidget {
  const _Title(this.title);

  final String title;

  static const TextStyle _style = SmashText.heading;

  @override
  Widget build(BuildContext context) {
    final base = _style.fontSize!;
    final scale = MediaQuery.textScalerOf(context).scale(base) / base;
    if (scale <= 1) {
      return SmashLabel(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _style,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final fit = _fit(context, constraints.maxWidth, scale);
        return Padding(
          padding: EdgeInsets.symmetric(
            vertical: fit.height > SmashAppBar.height ? SmashSpacing.sm : 0,
          ),
          child: SmashLabel(
            title,
            textScaler: TextScaler.linear(fit.scale),
            style: _style,
          ),
        );
      },
    );
  }

  /// 낱말이 끊기지 않고 두 줄에 들어가는 가장 큰 글자 배율. 없으면 기본 크기(1배)
  ({double scale, double height}) _fit(
    BuildContext context,
    double width,
    double scale,
  ) {
    var style = DefaultTextStyle.of(context).style.merge(_style);
    if (MediaQuery.boldTextOf(context)) {
      style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final painter = TextPainter(textDirection: Directionality.of(context));
    double widthOf(String word, double s) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..textScaler = TextScaler.linear(s)
        ..layout();
      return painter.width;
    }

    final words = title.split(' ');
    try {
      for (var s = scale; ; s = s - 0.1 > 1 ? s - 0.1 : 1) {
        final wordsFit = words.every((word) => widthOf(word, s) <= width);
        painter
          ..text = TextSpan(text: noCharBreak(title), style: style)
          ..textScaler = TextScaler.linear(s)
          ..layout(maxWidth: width);
        final fits = wordsFit && painter.computeLineMetrics().length <= 2;
        if (fits || s == 1) return (scale: s, height: painter.height);
      }
    } finally {
      painter.dispose();
    }
  }
}
