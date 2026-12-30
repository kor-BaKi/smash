import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/motion_context.dart';
import '../../core/design/tokens.dart';
import 'push_controller.dart';
import 'push_state.dart';

/// 앱을 보는 중에 온 알림을 화면 위에 잠깐 보여 주는 자리. 앱의 모든 화면, 시트, 확인 창 위에 있다 (`app.dart`의 `builder`).
///
/// - **화면을 바꾸지 않는다**: 내비게이터 바깥에 그려서 입력 중인 칸의 포커스와 키보드, 열린 시트가 그대로이다
/// - [shownFor]가 지나면 사라진다. 스크린리더를 쓰면 더 오래 둔다 ([shownForReader]). 위로 밀거나 닫기를 눌러도 사라진다
/// - 연달아 오면 **새 알림이 바로 대신하고** 시간을 다시 센다 (쌓거나 줄 세우지 않는다)
/// - 누르면 알림을 눌렀을 때와 같은 곳으로 간다. 하던 일이 사라질 수 있으면 배너 안에서 먼저 묻고, 답할 때까지 사라지지 않는다
class PushBannerHost extends ConsumerStatefulWidget {
  const PushBannerHost({super.key, required this.child});

  final Widget child;

  static const shownFor = Duration(seconds: 6);
  static const shownForReader = Duration(seconds: 20);

  @override
  ConsumerState<PushBannerHost> createState() => _PushBannerHostState();
}

class _PushBannerHostState extends ConsumerState<PushBannerHost> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ref.listenManual<PushBanner?>(pushBannerProvider, (previous, next) {
      _timer?.cancel();
      if (next == null || next.asking) return;
      final reader = MediaQuery.maybeOf(context)?.accessibleNavigation ?? false;
      _timer = Timer(
        reader ? PushBannerHost.shownForReader : PushBannerHost.shownFor,
        () => _close(next),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 그사이 새 알림으로 바뀌었으면 건드리지 않는다
  bool _isCurrent(PushBanner banner) =>
      ref.read(pushBannerProvider)?.seq == banner.seq;

  void _close(PushBanner banner) {
    if (mounted && _isCurrent(banner)) {
      ref.read(pushBannerProvider.notifier).state = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final banner = ref.watch(pushBannerProvider);
    final controller = ref.read(pushControllerProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedSwitcher(
            duration: context.moveDuration(SmashMotion.slow),
            reverseDuration: context.moveDuration(SmashMotion.exit),
            switchInCurve: SmashMotion.easeOut,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) => SlideTransition(
              position: Tween(
                begin: const Offset(0, -1),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
            child: banner == null
                ? const SizedBox.shrink()
                : PushBannerCard(
                    key: ValueKey(banner.seq),
                    banner: banner,
                    onOpen: () {
                      if (_isCurrent(banner)) controller.tapBanner();
                    },
                    onConfirm: () {
                      if (_isCurrent(banner)) controller.openBanner();
                    },
                    onClose: () => _close(banner),
                  ),
          ),
        ),
      ],
    );
  }
}

/// 배너 하나의 모양
class PushBannerCard extends StatelessWidget {
  const PushBannerCard({
    super.key,
    required this.banner,
    required this.onOpen,
    required this.onConfirm,
    required this.onClose,
  });

  final PushBanner banner;

  /// 배너를 눌렀다
  final VoidCallback onOpen;

  /// 하던 일을 닫고 이동하겠다고 답했다
  final VoidCallback onConfirm;
  final VoidCallback onClose;

  /// 태블릿이나 가로 화면에서도 읽기 좋은 폭
  static const double maxWidth = 560;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 큰 글자나 낮은 화면에서도 화면 밖으로 나가지 않는다 (넘치면 배너 안에서 스크롤된다)
    final maxHeight = math.max(
      SmashSpacing.minTouchTarget,
      media.size.height -
          media.padding.top -
          math.max(media.padding.bottom, media.viewInsets.bottom) -
          SmashSpacing.md,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        media.padding.left + SmashSpacing.sm,
        media.padding.top + SmashSpacing.sm,
        media.padding.right + SmashSpacing.sm,
        SmashSpacing.xl, // 그림자까지 화면 밖으로 밀려 나가게
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          // 입력칸의 "바깥 누르기"로 보지 않게 해서, 배너를 눌러도 키보드가 내려가지 않는다
          child: TextFieldTapRegion(
            child: GestureDetector(
              onVerticalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) < 0) onClose();
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: SmashColors.surface,
                  borderRadius: SmashRadius.circular(SmashRadius.lg),
                  border: Border.all(color: SmashColors.line),
                  boxShadow: SmashShadows.elevation2,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  // 넘칠 때만 배너 안에서 스크롤된다 (넘치지 않으면 위로 미는 동작은 닫기다)
                  child: SingleChildScrollView(
                    child: banner.asking ? _question() : _message(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(BuildContext context) {
    // 글자를 크게 쓰면 그림보다 글자에 폭을 준다
    final showIcon = MediaQuery.textScalerOf(context).scale(1) < 1.5;
    final title = banner.title;
    final body = banner.body;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true, // 나타나면 스크린리더가 바로 읽는다
            container: true,
            child: SmashPressable(
              onPressed: onOpen,
              semanticLabel: [
                PushMessages.bannerSpoken,
                if (title.isNotEmpty) title,
                if (body.isNotEmpty) body,
              ].join(', '),
              borderRadius: SmashRadius.circular(SmashRadius.lg),
              builder: (context, states) => Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  SmashSpacing.md,
                  0,
                  SmashSpacing.md,
                ),
                child: Row(
                  children: [
                    if (showIcon) ...[
                      const Icon(
                        Icons.notifications_outlined,
                        size: 24,
                        color: SmashColors.brand,
                      ),
                      const SizedBox(width: SmashSpacing.md),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (title.isNotEmpty)
                            SmashLabel(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: SmashText.bodyStrong,
                            ),
                          if (body.isNotEmpty)
                            SmashLabel(
                              body,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: SmashText.body,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SmashIconButton(
          icon: Icons.close,
          semanticLabel: PushMessages.bannerClose,
          onPressed: onClose,
        ),
        const SizedBox(width: SmashSpacing.xs),
      ],
    );
  }

  Widget _question() => Padding(
    padding: const EdgeInsets.all(SmashSpacing.md),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmashLabel(PushMessages.askTitle, style: SmashText.bodyStrong),
              SizedBox(height: SmashSpacing.xs),
              SmashLabel(PushMessages.askMessage, style: SmashText.body),
            ],
          ),
        ),
        const SizedBox(height: SmashSpacing.md),
        SmashAdaptiveRow(
          children: [
            SmashButton(
              label: PushMessages.askStay,
              variant: SmashButtonVariant.secondary,
              size: SmashButtonSize.medium,
              horizontalPadding: SmashSpacing.md,
              onPressed: onClose,
            ),
            SmashButton(
              label: PushMessages.askGo,
              variant: SmashButtonVariant.danger,
              size: SmashButtonSize.medium,
              horizontalPadding: SmashSpacing.md,
              onPressed: onConfirm,
            ),
          ],
        ),
      ],
    ),
  );
}
