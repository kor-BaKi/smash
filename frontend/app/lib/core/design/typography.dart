import 'package:flutter/painting.dart';

import 'colors.dart';

/// SMASH 글자 스타일 토큰. 글꼴은 SUITE, 굵기는 400과 600이고 가장 큰 제목([display])만 700이다.
///
/// - **앱 코드가 쓰는 굵기는 pubspec에 선언한 굵기(SUITE: 400, 500, 600, 700)뿐이다.** 선언하지 않은 굵기(800 등)를
///   지정하면 글꼴이 없는 굵기를 흉내 내거나 다른 굵기로 바뀐다. `font_guard_test`가 앱 코드 전체에서 검사한다.
/// - 글꼴 이름은 [titleFamily](제목용)와 [bodyFamily](본문용) 두 곳에서만 정한다. 본문만 다른 글꼴로 바꾸려면
///   [bodyFamily]를 바꾼다 (되돌림용으로 Pretendard 파일과 pubspec 선언을 남겨 두었다).
///   다른 곳에는 글꼴 이름을 적지 않는다 (`font_guard_test`).
///
/// - 본문은 17sp, 가장 작은 글자(caption)도 13sp 이상이다.
/// - 행간은 한글 가독성을 위해 본문 1.5배 이상으로 둔다.
/// - 시스템 글자 크기 확대를 막지 않는다. 줄 높이와 레이아웃이 확대에 맞춰 늘어나야 한다.
/// - **자간(`letterSpacing`)은 모든 토큰에 명시한다.** 명시하지 않으면 Flutter가 테마의 기본 글자 스타일
///   (Material 3: `bodyMedium` 0.25, `bodyLarge` 0.5, `labelLarge` 0.1 등)의 자간을 섞어서, 같은 토큰이 놓인 자리마다
///   다른 자간으로 그려지고 `TextPainter`로 잰 폭과도 어긋난다. 본문, 강조 본문, 캡션은 0이고, 제목 토큰은 글자 크기에
///   비례해 조인다 (heading −0.2, title −0.3, display −0.5).
/// - 새 글자 스타일을 만들 때는 토큰에서 파생하거나(`SmashText.body.copyWith(fontSize: …)`는 자간을 물려받는다) 자간을
///   직접 명시한다. 자간 없이 `TextStyle(...)`을 새로 만들면 주변 글자 스타일(위젯마다 다르다)의 자간이 섞일 수 있다.
///   그려진 모든 글자의 자간이 토큰 값인지는 `letter_spacing_guard_test`가 카탈로그 전체와 오버레이에서 검사한다.
abstract final class SmashText {
  /// 제목용 글꼴 이름 ([display], [title], [heading])
  static const String titleFamily = 'SUITE';

  /// 본문용 글꼴 이름 ([body], [bodyStrong], [caption])
  static const String bodyFamily = 'SUITE';

  /// 화면의 큰 제목 (홈의 인사말처럼 가장 크게 보여주는 글자)
  static const TextStyle display = TextStyle(
    fontFamily: titleFamily,
    fontSize: 34,
    height: 42 / 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: SmashColors.text,
  );

  /// 화면 제목
  static const TextStyle title = TextStyle(
    fontFamily: titleFamily,
    fontSize: 22,
    height: 30 / 22,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: SmashColors.text,
  );

  /// 섹션 제목
  static const TextStyle heading = TextStyle(
    fontFamily: titleFamily,
    fontSize: 20,
    height: 28 / 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    color: SmashColors.text,
  );

  static const TextStyle body = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 17,
    height: 26 / 17,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: SmashColors.text,
  );

  /// 강조 본문, 버튼 글자
  static const TextStyle bodyStrong = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 17,
    height: 26 / 17,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    color: SmashColors.text,
  );

  /// 보조 설명, 배지
  static const TextStyle caption = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: SmashColors.textSecondary,
  );

  /// 금액, 인원, 시각처럼 숫자를 비교하는 곳에서 자릿수 폭을 같게 맞춘다 (SUITE는 이 기능(tnum)을 지원한다).
  ///
  ///
  /// 자릿수 폭 기능(tnum)에 더해 **짝 맞춤(kern)을 끈다**: SUITE는 `11` 같은 짝에 간격을 조금 더해서(100sp 기준 4)
  /// tnum만으로는 "11:11"이 "10:00"보다 1~2px 넓다. 끄면 모든 숫자 조합의 폭이 같다 (`typography_test`가 잰다).
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
    FontFeature.disable('kern'),
  ];

  static TextStyle tabular(TextStyle style) =>
      style.copyWith(fontFeatures: tabularFigures);

  /// 토큰에 정의된 모든 스타일 (테스트와 테마 구성용)
  static const List<TextStyle> all = [display, title, heading, body, bodyStrong, caption];
}
