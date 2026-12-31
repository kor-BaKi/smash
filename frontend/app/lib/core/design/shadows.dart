import 'package:flutter/painting.dart';

import 'colors.dart';

/// 그림자 토큰. 화면은 구분선과 배경 단차로 나누고, 그림자는 떠 있는 요소에만 쓴다.
abstract final class SmashShadows {
  /// 시트, 다이얼로그, 스낵바
  static const List<BoxShadow> elevation2 = [
    BoxShadow(
      color: SmashColors.shadow,
      offset: Offset(0, 8),
      blurRadius: 28,
    ),
  ];
}
