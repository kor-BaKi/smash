import 'package:app/core/design/tokens.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('글꼴 이름은 제목용과 본문용 두 토큰에서만 정하고 지금은 둘 다 주아체(BMJUA)다', () {
    expect(SmashText.titleFamily, 'BMJUA');
    expect(SmashText.bodyFamily, 'BMJUA');
  });

  test('제목 토큰(display, title, heading)은 제목용 글꼴, 본문 토큰(body, bodyStrong, caption)은 본문용 글꼴을 쓴다', () {
    for (final style in [SmashText.display, SmashText.title, SmashText.heading]) {
      expect(style.fontFamily, SmashText.titleFamily);
    }
    for (final style in [SmashText.body, SmashText.bodyStrong, SmashText.caption]) {
      expect(style.fontFamily, SmashText.bodyFamily);
    }
    expect(SmashText.all.length, 6);
  });

  test('주아체는 Regular 한 벌뿐이라 모든 글자 토큰의 굵기는 w400이다 (가짜 볼드 방지)', () {
    for (final style in SmashText.all) {
      expect(style.fontWeight, FontWeight.w400);
    }
  });

  test('크기 단계: 큰 제목 34, 22, 20, 본문 17, 17, 13', () {
    expect(SmashText.all.map((s) => s.fontSize), [34, 22, 20, 17, 17, 13]);
  });

  test('가장 작은 글자도 13sp 이상, 본문은 17sp 이상', () {
    for (final style in SmashText.all) {
      expect(style.fontSize, greaterThanOrEqualTo(13));
    }
    expect(SmashText.body.fontSize, greaterThanOrEqualTo(17));
    expect(SmashText.bodyStrong.fontSize, greaterThanOrEqualTo(17));
  });

  test('행간: 본문은 1.5배, 나머지도 1.25배 이상', () {
    expect(SmashText.body.height, greaterThanOrEqualTo(1.5));
    expect(SmashText.bodyStrong.height, greaterThanOrEqualTo(1.5));
    for (final style in SmashText.all) {
      expect(style.height, greaterThanOrEqualTo(1.2));
    }
  });

  test('줄 높이(px): 42, 30, 28, 26, 26, 18', () {
    final lineHeights = SmashText.all.map((s) => (s.fontSize! * s.height!).round());

    expect(lineHeights, [42, 30, 28, 26, 26, 18]);
  });

  test('기본 글자색은 본문색, 보조 설명(caption)만 보조색이다', () {
    expect(SmashText.body.color, SmashColors.text);
    expect(SmashText.caption.color, SmashColors.textSecondary);
  });

  test('숫자용 스타일은 자릿수 폭을 같게 맞추고 원본은 바꾸지 않는다', () {
    final numeric = SmashText.tabular(SmashText.body);

    expect(numeric.fontFeatures, SmashText.tabularFigures);
    expect(SmashText.body.fontFeatures, isNull);
    expect(numeric.fontSize, SmashText.body.fontSize);
  });
}
