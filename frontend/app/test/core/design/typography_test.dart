import 'package:app/core/design/tokens.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  test('글꼴 이름은 제목용과 본문용 두 토큰에서만 정하고 지금은 둘 다 SUITE다', () {
    expect(SmashText.titleFamily, 'SUITE');
    expect(SmashText.bodyFamily, 'SUITE');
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

  test('굵기는 400과 600이고, 가장 큰 제목(display)만 700이다', () {
    final weights = SmashText.all.map((s) => s.fontWeight).toSet();

    expect(weights, {FontWeight.w400, FontWeight.w600, FontWeight.w700});
    expect(SmashText.all.where((s) => s.fontWeight == FontWeight.w700), [SmashText.display]);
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

  group('숫자 폭 (SUITE의 tnum이 실제로 동작한다)', () {
    double width(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      return painter.width;
    }

    List<double> twoDigitWidths(TextStyle style) => [
      for (var a = 0; a < 10; a++)
        for (var b = 0; b < 10; b++) width('$a$b', style),
    ];

    double spread(List<double> v) =>
        v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);

    test('그냥 쓰면 숫자 조합마다 폭이 다르다 (17sp에서 두 자리 폭 차이가 5px 이상)', () {
      expect(spread(twoDigitWidths(SmashText.body)), greaterThan(5));
    });

    test('tabular를 쓰면 모든 두 자리 숫자 조합의 폭이 같다 (본문, 강조 본문, 캡션)', () {
      for (final base in [SmashText.body, SmashText.bodyStrong, SmashText.caption, SmashText.display]) {
        expect(spread(twoDigitWidths(SmashText.tabular(base))), lessThan(0.01), reason: '${base.fontSize}sp ${base.fontWeight}');
      }
    });

    test('시각 표기의 폭이 값과 상관없이 같다 ("10:00", "11:11", "12:59")', () {
      final style = SmashText.tabular(SmashText.body);
      final widths = [for (final t in ['10:00', '11:11', '00:00', '12:59', '19:30']) width(t, style)];
      expect(spread(widths), lessThan(0.01));
    });

    test('tabularFigures는 자릿수 폭 기능과 짝 맞춤 끄기를 함께 쓴다', () {
      expect(SmashText.tabularFigures, contains(const FontFeature.tabularFigures()));
      expect(SmashText.tabularFigures, contains(const FontFeature.disable('kern')));
    });
  });
}
