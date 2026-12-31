import 'package:flutter/material.dart';

import 'smash_app_bar.dart';
import 'smash_bottom_nav.dart';
import 'smash_scaffold.dart';

/// 하단 탭이 있는 화면의 틀. 어느 탭이 선택됐는지와 탭 바꾸기는 화면(라우터)이 정하고,
/// 이 위젯은 그리기만 한다. [body]에는 지금 탭의 내용을 넘긴다.
///
/// 탭 막대는 본문 위에 떠 있다: 본문은 막대 뒤까지 이어지고 `MediaQuery.padding.bottom`이 막대 높이다
/// ([SmashScaffold.floatingBottom]). 키보드가 올라오면 탭 막대를 숨겨서 입력 공간을 지킨다.
/// 그때 본문을 감싸는 틀이 바뀌어도 본문의 상태는 그대로이다 (키보드는 본문 위에 연 시트에서도 올라온다).
class SmashTabShell extends StatefulWidget {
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
  State<SmashTabShell> createState() => _SmashTabShellState();
}

class _SmashTabShellState extends State<SmashTabShell> {
  final _bodyKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return SmashScaffold(
      appBar: widget.appBar,
      body: KeyedSubtree(key: _bodyKey, child: widget.body),
      floatingBottom: true,
      topSafeArea: !widget.bodyOwnsTopInset,
      bottom: keyboardOpen
          ? null
          : SmashBottomNav(
              destinations: widget.destinations,
              selectedIndex: widget.selectedIndex,
              onSelected: widget.onSelected,
            ),
    );
  }
}
