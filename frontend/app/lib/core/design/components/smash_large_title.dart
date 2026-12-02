import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../colors.dart';
import '../motion.dart';
import '../motion_context.dart';
import '../spacing.dart';
import '../typography.dart';
import 'smash_label.dart';

/// 큰 제목. 화면의 제목(heading)으로 읽히고, 길면 줄 수 제한 없이 줄바꿈한다.
class SmashLargeTitle extends StatelessWidget {
  const SmashLargeTitle(this.title, {super.key});

  final String title;

  /// 위 여백이 작은 것은 상단 바 자리(44)가 이미 제목 위를 비우기 때문이다
  static const EdgeInsets padding = EdgeInsets.fromLTRB(
    SmashSpacing.md,
    SmashSpacing.xs,
    SmashSpacing.md,
    SmashSpacing.sm,
  );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: SmashLabel(title, style: SmashText.display),
      ),
    );
  }
}

/// 큰 제목이 있는 최상위 화면(하단 탭의 첫 화면)의 틀. 위에는 낮은 상단 바 자리([barHeight])가 항상 있고, 아래로 스크롤해
/// 큰 제목이 사라지면 그 자리에 작은 제목이 나타난다.
/// 뒤로 가기가 없는 화면에만 쓴다 (쌓이는 화면은 [SmashAppBar]).
///
/// **위쪽 안전 영역(상태 표시줄)은 이 위젯이 맡는다.** 그래서 [SmashTabShell]에는 `appBar`를 주지 않고
/// `bodyOwnsTopInset: true`로 둔다. 내용이 받는 `MediaQuery.padding.top`은 0이다.
///
/// 두 가지 방식이 있다.
/// - [SmashLargeTitlePage.scrolling]: 큰 제목이 **내용과 함께 스크롤된다**. [builder]가 받은 `header`를 스크롤 내용의 첫 항목으로 넣는다.
///   제목이 다 올라가면 상단 바에 작은 제목이 나타난다. 당겨서 새로고침은 [builder] 안에서 그대로 쓴다.
///   내용이 짧아 스크롤할 수 없으면 큰 제목이 계속 보인다
/// - [SmashLargeTitlePage.collapsing]: 안쪽 내용에 제목을 넣을 수 없는 화면(옛 화면)을 위한 방식. 큰 제목은 내용 **위에** 있고,
///   안쪽의 세로 스크롤이 내려가면 큰 제목이 접히고 상단 바에 작은 제목이 나타난다. 맨 위로 돌아오면 다시 커진다.
///   접어서 생기는 높이 때문에 스크롤이 없어져 접었다 펴기가 반복되지 않도록, 접은 뒤에도 스크롤이 남을 때만 접는다
class SmashLargeTitlePage extends StatefulWidget {
  const SmashLargeTitlePage.scrolling({
    super.key,
    required this.title,
    required Widget Function(BuildContext context, Widget header) this.builder,
    this.header,
  }) : child = null,
       pinned = null,
       resetToken = null;

  const SmashLargeTitlePage.collapsing({
    super.key,
    required this.title,
    required Widget this.child,
    this.pinned,
    this.resetToken,
  }) : builder = null,
       header = null;

  /// 작은 상단 바의 제목. [header]가 없으면 큰 제목도 이것이다
  final String title;

  /// 큰 제목 대신 보일 머리말 (홈의 인사말처럼). 스스로 제목(heading) 의미를 가져야 한다
  final Widget? header;

  final Widget Function(BuildContext context, Widget header)? builder;
  final Widget? child;

  /// 제목 아래에 항상 남는 영역 (보기 전환 등)
  final Widget? pinned;

  /// 값이 바뀌면(보기 전환 등) 제목을 다시 크게 편다
  final Object? resetToken;

  /// 상단 바의 높이 (위 안전 영역 제외). iOS 기본 내비게이션 막대와 같은 44
  static const double barHeight = 44;

  /// 접는 방식에서 이만큼 내려가면 접는다
  static const double collapseDistance = 24;

  /// 접는 방식에서 큰 제목을 펼쳐 둘 최소 높이 (글자 배율을 곱한다). 키보드가 올라온 작은 화면처럼 이보다 낮으면
  /// 큰 제목을 접어 둔다 (제목과 전환만으로 화면이 차서 내용 자리가 없어지는 것을 막는다)
  static const double minExpandedHeight = 200;

  /// 작은 제목의 글자 확대 상한 (막대 높이가 정해져 있다)
  static const double maxBarTextScale = 1.3;

  /// 상단 바(위 안전 영역 포함)의 키
  static const barKey = ValueKey('smash-large-title-bar');

  @override
  State<SmashLargeTitlePage> createState() => _SmashLargeTitlePageState();
}

class _SmashLargeTitlePageState extends State<SmashLargeTitlePage> {
  final _headerKey = GlobalKey();
  bool _collapsed = false;
  double _headerHeight = 0;

  bool get _scrolling => widget.builder != null;

  @override
  void didUpdateWidget(SmashLargeTitlePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetToken != widget.resetToken) _collapsed = false;
  }

  bool _onMetrics(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    // 큰 제목이 화면에 있을 때의 높이를 기억한다 (접히면 위젯이 없거나 목록 밖이다)
    final box = _headerKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) _headerHeight = box.size.height;

    final bool next;
    if (_scrolling) {
      // 제목 글자가 거의 다 올라가면 접는다. 끝에서 튕기는 동작(넘어선 위치)은 세지 않는다
      final offset = metrics.pixels < metrics.maxScrollExtent
          ? metrics.pixels
          : metrics.maxScrollExtent;
      final threshold = _headerHeight > 0
          ? _headerHeight - SmashLargeTitle.padding.bottom
          : SmashLargeTitlePage.barHeight;
      next = offset >= threshold;
    } else if (_collapsed) {
      next = metrics.pixels > 0;
    } else {
      next =
          metrics.pixels > SmashLargeTitlePage.collapseDistance &&
          metrics.maxScrollExtent >
              _headerHeight + SmashLargeTitlePage.collapseDistance;
    }
    if (next != _collapsed) _setCollapsed(next);
    return false;
  }

  void _setCollapsed(bool value) {
    void apply() {
      if (mounted && _collapsed != value) setState(() => _collapsed = value);
    }

    // 배치하는 도중에 온 알림이면 다음 프레임에 반영한다
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  Widget _listen(Widget child) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onMetrics(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _onMetrics(n.metrics, n.depth),
        child: child,
      ),
    );
  }

  Widget _header() => KeyedSubtree(
    key: _headerKey,
    child: widget.header ?? SmashLargeTitle(widget.title),
  );

  @override
  Widget build(BuildContext context) {
    if (_scrolling) return _page(context, collapsed: _collapsed);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final cramped =
            constraints.maxHeight <
            SmashLargeTitlePage.minExpandedHeight * scale;
        return _page(context, collapsed: _collapsed || cramped);
      },
    );
  }

  Widget _page(BuildContext context, {required bool collapsed}) {
    final top = MediaQuery.paddingOf(context).top;

    return Column(
      children: [
        _TopBar(topInset: top, title: widget.title, collapsed: collapsed),
        // 접는 방식: 큰 제목이 내용 위에 있고 접히면 높이가 0이 된다
        if (!_scrolling)
          AnimatedSize(
            duration: context.moveDuration(SmashMotion.fast),
            curve: SmashMotion.easeInOut,
            alignment: Alignment.topCenter,
            child: collapsed
                ? const SizedBox(width: double.infinity)
                : Align(alignment: Alignment.centerLeft, child: _header()),
          ),
        ?widget.pinned,
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: _scrolling
                ? Builder(
                    builder: (inner) =>
                        _listen(widget.builder!(inner, _header())),
                  )
                : _listen(widget.child!),
          ),
        ),
      ],
    );
  }
}

/// 위 안전 영역과 작은 상단 바. **자리는 항상 차지한다** (내용 위에 겹치지 않아서, 항목을 화면에 맞춰 스크롤해도
/// 바 뒤에 숨지 않는다). 펼친 상태에서는 화면 바탕색이고 비어 있으며, 접히면 흰 바탕과 아래 선, 가운데 작은 제목이 보인다.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.topInset,
    required this.title,
    required this.collapsed,
  });

  final double topInset;
  final String title;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      key: SmashLargeTitlePage.barKey,
      duration: context.moveDuration(SmashMotion.fast),
      height: topInset + SmashLargeTitlePage.barHeight,
      width: double.infinity,
      padding: EdgeInsets.only(top: topInset),
      decoration: BoxDecoration(
        color: collapsed ? SmashColors.surface : SmashColors.background,
        border: Border(
          bottom: BorderSide(
            color: collapsed ? SmashColors.line : SmashColors.background,
          ),
        ),
      ),
      // 펼친 상태의 작은 제목은 완전히 투명해서 보이지 않고 읽히지도 않는다 (큰 제목이 제목이다)
      child: AnimatedOpacity(
        opacity: collapsed ? 1 : 0,
        duration: context.moveDuration(SmashMotion.fast),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: SmashLargeTitlePage.maxBarTextScale,
              child: Semantics(
                header: true,
                child: SmashLabel(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SmashText.bodyStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
