import 'package:flutter/material.dart';

import '../colors.dart';
import 'smash_system_ui.dart';

/// 모든 화면의 바탕. 배경색, 상태 표시줄 모양, 안전 영역, 키보드 처리를 한 곳에서 정한다.
///
/// - [appBar]가 있으면 위쪽 안전 영역은 앱바가 처리하고(본문 안쪽의 `MediaQuery.padding` 위쪽은 0), 없으면 본문이 피한다
/// - [bottom]에는 [SmashBottomBar]나 [SmashBottomNav]를 넣는다. 화면 폭 전체로 펼쳐지고,
///   키보드가 올라오면 키보드 위로 올라가며, 스낵바는 이 막대 위에 뜬다
///   (탭 막대를 키보드 위에 두고 싶지 않으면 [SmashTabShell]을 쓴다)
/// - 본문 아래 안전 영역은 [bottom]이 없을 때만 본문이 피한다. [bottom]이 있으면 막대가 맡으므로 본문 안쪽의 `MediaQuery.padding` 아래쪽도 0이다
///   (본문 안의 `SafeArea`나 기본 여백의 `ListView`가 같은 영역을 또 비우지 않는다)
/// - [floatingBottom]이면 [bottom]이 본문 위에 떠 있다 ([SmashBottomNav]). 본문은 화면 아래 끝까지 이어져 막대 뒤로 비치고,
///   본문의 `MediaQuery.padding.bottom`은 **막대 전체 높이**(위 여백과 아래 안전 영역 포함)다. 본문은 마지막 내용이 막대에
///   가리지 않도록 이 값을 스크롤 여백에 더하거나(`EdgeInsets.only(bottom: 여백 + MediaQuery.paddingOf(context).bottom)`)
///   `SafeArea`로 비운다. 여백을 직접 정한 `ListView`는 자동으로 비워 주지 않는다. 스낵바는 막대 위에 뜬다.
///   키보드가 올라와 있으면 떠 있게 하지 않고 일반 막대처럼 다룬다
/// - 키보드가 오르내리면 본문을 감싸는 틀이 바뀌지만 **본문의 상태는 그대로**이다. 본문이 새로 만들어지면 입력하던 칸의 포커스가
///   사라지고, 본문에서 연 시트가 본문의 `ref`를 쓰지 못해 멈춘다
class SmashScaffold extends StatefulWidget {
  const SmashScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottom,
    this.backgroundColor = SmashColors.background,
    this.floatingBottom = false,
    this.topSafeArea = true,
  });

  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottom;
  final Color backgroundColor;

  /// [bottom]을 본문 위에 띄운다
  final bool floatingBottom;

  /// [appBar]가 없을 때 본문이 위 안전 영역(상태 표시줄)을 피한다. false이면 본문이 직접 맡는다
  /// ([SmashLargeTitlePage]처럼 상태 표시줄 뒤까지 그리는 본문)
  final bool topSafeArea;

  @override
  State<SmashScaffold> createState() => _SmashScaffoldState();
}

class _SmashScaffoldState extends State<SmashScaffold> {
  final _bodyKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _bodyKey, child: widget.body);
    // Scaffold 안쪽에서는 키보드 높이(viewInsets)가 이미 빠져 있어서 안쪽 위젯은 키보드가 올라온 줄 모른다.
    // 키보드 정보가 있는 이곳에서 판단한다
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final hasBottom = widget.bottom != null;
    final floating = widget.floatingBottom && hasBottom && keyboard == 0;

    if (floating) {
      return SmashSystemUiRegion(
        child: Scaffold(
          backgroundColor: widget.backgroundColor,
          appBar: widget.appBar,
          extendBody: true,
          bottomNavigationBar: widget.bottom,
          // Scaffold 안쪽의 MediaQuery를 그대로 쓴다: padding.bottom이 막대 높이다 (바깥 것으로 다시 만들면 사라진다).
          // 앱바가 있으면 Scaffold가 위쪽 안전 영역을 이미 지운다
          body: widget.appBar != null || !widget.topSafeArea
              ? content
              : SafeArea(bottom: false, child: content),
        ),
      );
    }

    return SmashSystemUiRegion(
      child: Scaffold(
        backgroundColor: widget.backgroundColor,
        appBar: widget.appBar,
        // 막대 쪽에 키보드 높이를 padding으로 얹어서 막대와 본문이 함께 키보드 위로 올라가게 한다.
        // (Scaffold.bottomNavigationBar 자리라서 스낵바도 막대 위에 뜬다. 본문은 Scaffold가
        // max(키보드 높이, 막대 높이)만큼만 줄이므로, 막대가 키보드 높이를 가진 경우에도 이중으로 줄지 않는다)
        bottomNavigationBar: hasBottom
            ? Padding(
                padding: EdgeInsets.only(bottom: keyboard),
                child: MediaQuery.removePadding(
                  context: context,
                  // 키보드가 올라와 있으면 홈 인디케이터 영역은 키보드가 덮고 있으므로 여백을 또 남기지 않는다
                  removeBottom: keyboard > 0,
                  child: widget.bottom!,
                ),
              )
            : null,
        body: MediaQuery.removeViewInsets(
          context: context,
          // 막대가 키보드 높이를 이미 반영했으므로 본문은 같은 높이를 또 빼지 않는다
          removeBottom: hasBottom,
          child: SafeArea(
            top: widget.appBar == null && widget.topSafeArea,
            bottom: !hasBottom,
            // 위쪽은 앱바가, 아래쪽은 막대가 안전 영역을 이미 맡고 있으므로 본문은 그 값을 받지 않는다.
            // (위의 removeViewInsets가 바깥 MediaQuery로 다시 만들기 때문에, Scaffold가 지워 둔 값이 되살아나 있다.)
            // 받으면 본문 안의 SafeArea나 ListView의 기본 여백이 같은 영역을 또 비운다
            child: (widget.appBar != null || hasBottom)
                ? Builder(
                    builder: (inner) => MediaQuery.removePadding(
                      context: inner,
                      removeTop: widget.appBar != null,
                      removeBottom: hasBottom,
                      child: content,
                    ),
                  )
                : content,
          ),
        ),
      ),
    );
  }
}
