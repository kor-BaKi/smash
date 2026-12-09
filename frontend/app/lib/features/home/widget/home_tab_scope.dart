import 'package:flutter/widgets.dart';

/// 홈 탭 안쪽 화면이 "지금 사용자에게 보이는 탭인가"를 아는 통로.
///
/// 일정 탭은 다른 탭으로 갔다 와도 상태를 유지하려고 계속 살려 둔다(보이지 않을 뿐). 그래서 탭이 다시 보일 때
/// 데이터를 서버 값으로 맞춰야 하는 화면(달력, 투표 목록)이 이 값이 false에서 true로 바뀌는 순간을 알아챈다.
/// 이 범위 밖(갤러리, 테스트가 화면만 띄운 경우)에서는 항상 보이는 탭으로 본다.
class HomeTabScope extends InheritedWidget {
  const HomeTabScope({super.key, required this.active, required super.child});

  final bool active;

  /// [context] 위의 탭이 보이는가 (범위가 없으면 true). 값이 바뀌면 호출한 위젯이 다시 만들어진다
  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeTabScope>()?.active ??
      true;

  @override
  bool updateShouldNotify(HomeTabScope oldWidget) => active != oldWidget.active;
}
