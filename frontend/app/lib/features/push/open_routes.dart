import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 지금 쌓여 있는 화면, 시트, 확인 창을 지켜본다. 알림으로 이동하면 이것들이 닫히므로,
/// 닫으면 사용자가 하던 일이 사라질 수 있는지 미리 알아보는 데 쓴다
class OpenRoutes extends NavigatorObserver {
  final List<Route<dynamic>> _routes = [];

  /// 지금 이동하면 하던 일이 사라질 수 있는가:
  /// - 시트나 확인 창이 열려 있다
  /// - 나가기 전에 확인을 받는 화면이다 (`SmashLeaveGuard`: 작성 중이거나 처리 중)
  /// - 글자가 든 입력칸을 쓰고 있다
  ///
  /// 맨 아래 화면(홈)은 닫히지 않으므로 보지 않는다
  bool get hasUnfinishedWork =>
      _routes.any(
        (route) =>
            !route.isFirst &&
            (route is PopupRoute ||
                route.popDisposition == RoutePopDisposition.doNotPop),
      ) ||
      _isTyping;

  static bool get _isTyping {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    return field != null && field.textEditingValue.text.isNotEmpty;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes.remove(oldRoute);
    if (newRoute != null) _routes.add(newRoute);
  }
}

/// 라우터에 붙이는 것 하나 (`app.dart`)
final openRoutesProvider = Provider<OpenRoutes>((ref) => OpenRoutes());
