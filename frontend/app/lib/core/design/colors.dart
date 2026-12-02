import 'package:flutter/painting.dart';

/// SMASH 색상 토큰 (라이트 전용).
///
/// 활동(브랜드)은 남보라, 투표는 청록이다 (이름은 역할을 따르고 값만 정한다). 눌림 색은 [brand]에서 계산하고,
/// 연한 배경과 진한 글자색은 정한 값을 쓴다
/// (색을 바꾸면 [brandTint], [brandTintSoft], [brandDeep]도 함께 정한다. 대비는 test/core/design/colors_test.dart가 검사).
///
/// 상태(성공, 경고, 오류)는 색만으로 전달하지 않는다: 항상 아이콘과 문구를 함께 쓴다.
/// 특히 청록([poll])과 성공 초록([success])은 비슷해서(CIEDE2000 색차 20 미만) 색으로 구분하지 않는다
/// (투표 배지와 성공 배지는 아이콘과 문구가 다르다).
abstract final class SmashColors {
  // ---- 브랜드 (활동) ----
  static const Color brand = Color(0xFF4B3FC4);

  /// 눌림. 브랜드보다 어둡게
  static final Color brandPressed = _shade(brand, lightness: -0.08);

  /// 연한 브랜드 배경 위의 글자와 아이콘 (보조 버튼, 선택한 항목)
  static const Color brandDeep = Color(0xFF352B96);

  /// 선택됨 배경, 안내 배경 (진한 쪽)
  static const Color brandTint = Color(0xFFE0DDFB);

  /// 선택됨 배경, 안내 배경 (연한 쪽)
  static const Color brandTintSoft = Color(0xFFF1EFFD);

  /// 브랜드 색 위의 글자와 아이콘
  static const Color onBrand = Color(0xFFFFFFFF);

  // ---- 투표 ----
  /// 투표를 나타내는 색. 활동(브랜드)과 구분한다
  static const Color poll = Color(0xFF0B6E69);

  /// 투표 항목의 연한 배경 (결과 막대, 고른 항목)
  static const Color pollTint = Color(0xFFDCF1EF);

  /// 투표 결과 막대: 내가 고른 항목 (화면 바탕 회색 위에서 보이도록 [pollTint]보다 조금 진하다)
  static const Color pollBar = Color(0xFFC4E8E4);

  /// 투표 색 위의 글자와 아이콘
  static const Color onPoll = Color(0xFFFFFFFF);

  // ---- 중립 ----
  /// 화면 바탕 (카드가 올라가는 회색)
  static const Color background = Color(0xFFF2F2F7);
  static const Color surface = Color(0xFFFFFFFF);

  /// 눌린 카드 (화면 바탕 회색 위에서도 카드가 사라지지 않게 흰색보다 조금만 어둡다)
  static const Color surfacePressed = Color(0xFFEDEDF2);

  /// 구분선 등 장식용 선. 입력창, 칩 같은 조작 요소의 테두리에는 쓰지 않는다 ([border] 사용)
  static const Color line = Color(0xFFE3E3E8);

  /// 조작 요소의 테두리 (표면과 화면 바탕 위에서 비텍스트 대비 3:1 이상)
  static const Color border = Color(0xFF80808A);

  /// 본문 글자 (시안의 순검정. 시안의 중립 회색 계열과 색조를 맞춘다)
  static const Color text = Color(0xFF000000);

  /// 보조 글자 (시안의 #5C5C63)
  static const Color textSecondary = Color(0xFF5C5C63);

  /// 비활성 글자 (비활성 요소는 대비 기준에서 제외되지만 구분은 되어야 한다)
  static const Color textDisabled = Color(0xFF9A9AA2);

  /// 결과 막대: 내가 고르지 않은 항목 (화면 바탕 회색 위에서 보이도록 [fillDisabled]보다 조금 진하다)
  static const Color fillBar = Color(0xFFDEDEE5);

  /// 비활성, 중립 채움 (화면 바탕과 표면 위에서 모두 보여야 한다)
  static const Color fillDisabled = Color(0xFFE9E9EE);

  // ---- 상태 ----
  static const Color success = Color(0xFF137A39);
  static const Color successBg = Color(0xFFE8F5EC);
  static const Color warning = Color(0xFFA15C07);
  static const Color warningBg = Color(0xFFFFF4E0);
  static const Color danger = Color(0xFFC62828);
  static const Color dangerBg = Color(0xFFFDECEC);

  // ---- 투표 띠 팔레트 ----
  /// 달력에서 투표 기간을 구분하는 띠 색. 투표마다 [pollBand]로 번호를 넘겨 쓴다.
  ///
  /// 띠 안에 흰 글자(투표 제목)를 쓰므로 모두 어둡다: 흰 글자 대비 4.5:1, 흰 배경과 연한 브랜드 배경([brandTintSoft])
  /// 위에서도 3:1 이상이다. 색각 이상(적색맹, 녹색맹, 청황색맹) 시뮬레이션 후에도 서로 CIEDE2000 색차 15 이상으로
  /// 구분되고, 브랜드 색(선택한 날의 원), 행사 점 색([warning])과도 정상 시각에서 20 이상 떨어져 있다.
  /// 색은 추가 단서일 뿐이다 (띠의 모양과 읽는 말이 정보를 전한다).
  /// 값을 바꿀 때는 test/core/design/poll_band_palette_test.dart의 기준을 다시 통과해야 한다.
  /// 번호가 이어지는 색끼리(0-1, 1-2 ... 5-0)가 가장 멀도록 순서를 정했다.
  static const List<Color> pollBandColors = [
    Color(0xFF581030), // 와인
    Color(0xFFD03070), // 분홍
    Color(0xFF005000), // 초록
    Color(0xFFC808E8), // 자홍 보라 (주색 남보라와 색차 20 이상이 되도록 정했다)
    Color(0xFF000064), // 짙은 남색 (주색 남보라와 색차 20 이상이 되도록 정했다)
    Color(0xFF508010), // 올리브
  ];

  /// [index]번째 투표 띠 색. 팔레트 크기를 넘으면 처음부터 다시 쓴다 (음수도 안전하다)
  static Color pollBand(int index) => pollBandColors[index % pollBandColors.length];

  // ---- 기타 ----
  /// 시트, 다이얼로그 뒤의 어두운 막 (약 48%)
  static const Color scrim = Color(0x7A000000);

  /// 떠 있는 표면의 그림자 (검정 12%)
  static const Color shadow = Color(0x1F000000);

  /// 사진 위 설명 글자 뒤의 막 (약 70%)
  static const Color photoCaptionScrim = Color(0xB3000000);

  // 같은 색조에서 밝기만 바꾼다
  static Color _shade(Color base, {required double lightness}) {
    final hsl = HSLColor.fromColor(base);
    return hsl
        .withLightness((hsl.lightness + lightness).clamp(0.0, 1.0))
        .toColor();
  }
}
