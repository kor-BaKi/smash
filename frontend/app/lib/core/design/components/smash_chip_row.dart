import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../colors.dart';
import '../motion.dart';
import '../motion_context.dart';
import '../spacing.dart';
import 'smash_chip.dart';

/// [SmashChipRow]의 칩 하나
class SmashChipOption<T> {
  const SmashChipOption({required this.value, required this.label, this.icon});

  final T value;
  final String label;

  /// 고르지 않았을 때 글자 앞에 보이는 아이콘 ([SmashChip.icon])
  final IconData? icon;
}

/// 여럿 중 하나를 고르는 칩을 **가로로 스크롤되는 한 줄**로 놓는다 (조 고르기처럼 수가 많고 이름이 짧은 것).
///
/// - **고른 칩이 보이는 자리로 스스로 스크롤한다**: 처음 뜰 때는 바로, 고른 것이나 목록이 바뀌면 부드럽게 (모션 줄이기면 바로).
///   이 줄만 움직이고 바깥의 세로 목록은 건드리지 않는다
/// - **옆에 더 있으면 그쪽 끝이 흐려지고 화살표가 보인다**. 끝까지 가면 사라진다
/// - 칩의 글자는 자르지 않는다. 이름이 아주 길면 칩이 줄 폭 안에서 줄바꿈되어 높아진다
/// - 스크린리더는 [semanticLabel](무엇을 고르는지)과 칩마다 선택 여부, "N개 중 M번째"를 읽는다
/// - 고른 칩을 다시 눌러도 [onChanged]는 불리지 않는다
/// - [padding]은 스크롤 내용의 여백이다. 화면 끝까지 닿는 줄이면 좌우 여백을 여기에 준다
class SmashChipRow<T> extends StatefulWidget {
  const SmashChipRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.semanticLabel,
    this.padding = EdgeInsets.zero,
  });

  final List<SmashChipOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final String semanticLabel;
  final EdgeInsets padding;

  /// 끝이 흐려지는 폭 (화살표 자리 포함)
  static const double fadeWidth = 40;

  /// 왼쪽, 오른쪽에 더 있음을 알리는 화살표의 키
  static const moreBeforeKey = ValueKey('smash-chip-row-before');
  static const moreAfterKey = ValueKey('smash-chip-row-after');

  @override
  State<SmashChipRow<T>> createState() => _SmashChipRowState<T>();
}

class _SmashChipRowState<T> extends State<SmashChipRow<T>> {
  final _controller = ScrollController();
  final _selectedKey = GlobalKey();
  bool _before = false;
  bool _after = false;

  @override
  void initState() {
    super.initState();
    _showSelected(animate: false);
  }

  @override
  void didUpdateWidget(SmashChipRow<T> old) {
    super.didUpdateWidget(old);
    final sameOptions =
        old.options.length == widget.options.length &&
        [
          for (var i = 0; i < widget.options.length; i++)
            old.options[i].value == widget.options[i].value &&
                old.options[i].label == widget.options[i].label,
        ].every((same) => same);
    if (old.selected != widget.selected || !sameOptions) _showSelected();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 고른 칩을 줄 가운데로 옮긴다 (양 끝의 칩은 끝에 붙는다)
  void _showSelected({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final box = _selectedKey.currentContext?.findRenderObject();
      if (box == null) return;
      final position = _controller.position;
      final target = RenderAbstractViewport.of(box)
          .getOffsetToReveal(box, 0.5)
          .offset
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (animate && !context.reduceMotion) {
        _controller.animateTo(
          target,
          duration: SmashMotion.base,
          curve: SmashMotion.easeOut,
        );
      } else {
        _controller.jumpTo(target);
      }
    });
  }

  bool _onMetrics(ScrollMetrics m) {
    final before = m.extentBefore > 1;
    final after = m.extentAfter > 1;
    if (before == _before && after == _after) return false;
    void apply() {
      if (!mounted) return;
      setState(() {
        _before = before;
        _after = after;
      });
    }

    // 배치하는 도중에 온 알림이면 다음 프레임에 반영한다
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
    return false;
  }

  Widget _chip(int index, double maxWidth) {
    final option = widget.options[index];
    final selected = option.value == widget.selected;
    return Padding(
      key: selected ? _selectedKey : null,
      padding: EdgeInsets.only(left: index == 0 ? 0 : SmashSpacing.sm),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: MergeSemantics(
          child: Semantics(
            inMutuallyExclusiveGroup: true,
            hint: '${widget.options.length}개 중 ${index + 1}번째',
            child: SmashChip(
              label: option.label,
              icon: option.icon,
              selected: selected,
              onPressed: () {
                if (!selected) widget.onChanged(option.value);
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 흐려지는 정도: 화살표 자리(절반)는 완전히 비우고 안쪽으로 가며 또렷해진다. 더 없는 쪽은 그대로 둔다
  Shader _fade(Rect rect) {
    final edge = (SmashChipRow.fadeWidth / rect.width).clamp(0.0, 0.5);
    const clear = Color(0x00000000);
    const solid = Color(0xFF000000);
    return LinearGradient(
      colors: [
        _before ? clear : solid,
        _before ? clear : solid,
        solid,
        solid,
        _after ? clear : solid,
        _after ? clear : solid,
      ],
      stops: [0, edge / 2, edge, 1 - edge, 1 - edge / 2, 1],
    ).createShader(rect);
  }

  Widget _arrow(IconData icon, Key key) => IgnorePointer(
    child: ExcludeSemantics(
      child: Icon(icon, key: key, size: 20, color: SmashColors.textSecondary),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 양쪽이 흐려져도 고른 칩 하나는 온전히 보이는 폭
          final maxChip = constraints.maxWidth - SmashChipRow.fadeWidth * 2;
          return Stack(
            alignment: Alignment.center,
            children: [
              ShaderMask(
                shaderCallback: _fade,
                blendMode: BlendMode.dstIn,
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (n) => _onMetrics(n.metrics),
                  child: NotificationListener<ScrollUpdateNotification>(
                    onNotification: (n) => _onMetrics(n.metrics),
                    child: SizedBox(
                      width: double.infinity,
                      child: SingleChildScrollView(
                        controller: _controller,
                        scrollDirection: Axis.horizontal,
                        padding: widget.padding,
                        child: Row(
                          children: [
                            for (var i = 0; i < widget.options.length; i++)
                              _chip(i, maxChip),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_before)
                Positioned(
                  left: 0,
                  child: _arrow(Icons.chevron_left, SmashChipRow.moreBeforeKey),
                ),
              if (_after)
                Positioned(
                  right: 0,
                  child: _arrow(Icons.chevron_right, SmashChipRow.moreAfterKey),
                ),
            ],
          );
        },
      ),
    );
  }
}
