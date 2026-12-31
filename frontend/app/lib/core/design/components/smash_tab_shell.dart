import 'package:flutter/material.dart';

import 'smash_app_bar.dart';
import 'smash_bottom_nav.dart';
import 'smash_scaffold.dart';

/// 하단 탭이 있는 화면의 틀. 어느 탭이 선택됐는지와 탭 바꾸기는 화면(라우터)이 정하고,
/// 이 위젯은 그리기만 한다. [body]에는 지금 탭의 내용을 넘긴다.
///
/// 탭 막대는 본문 위에 떠 있다: 본문은 막대 뒤까지 이어지고 `MediaQuery.padding.bottom`이 막대 높이다
/// ([SmashScaffold.floatingBottom]). 키보드가 올라오면 탭 막대를 숨겨서 입력 공간을 지킨다.
/// 그래도 본문의 상태는 그대로이다 ([SmashScaffold]).
class SmashTabShell extends StatelessWidget {
  const SmashTabShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.body,
    this.appBar,
    this.bodyOwnsTopInset = false,
  });

  final List<SmashNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget body;
  final SmashAppBar? appBar;

  /// [appBar] 없이 본문이 위 안전 영역을 맡는다 ([SmashLargeTitlePage])
  final bool bodyOwnsTopInset;

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return SmashScaffold(
      appBar: appBar,
      body: body,
      floatingBottom: true,
      topSafeArea: !bodyOwnsTopInset,
      bottom: keyboardOpen
          ? null
          : SmashBottomNav(
              destinations: destinations,
              selectedIndex: selectedIndex,
              onSelected: onSelected,
            ),
    );
  }
}
