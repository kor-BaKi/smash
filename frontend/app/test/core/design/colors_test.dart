import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/color_vision.dart';
import '../../support/contrast.dart';

String hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

double hueGap(Color a, Color b) {
  final d = (HSLColor.fromColor(a).hue - HSLColor.fromColor(b).hue).abs();
  return d > 180 ? 360 - d : d;
}

void main() {
  group('확정한 색 값', () {
    final pinned = <String, (Color, int)>{
      '활동(브랜드) 남보라': (SmashColors.brand, 0xFF4B3FC4),
      '연한 남보라': (SmashColors.brandTint, 0xFFE0DDFB),
      '더 연한 남보라': (SmashColors.brandTintSoft, 0xFFF1EFFD),
      '진한 남보라': (SmashColors.brandDeep, 0xFF352B96),
      '주색 위 글자': (SmashColors.onBrand, 0xFFFFFFFF),
      '투표 청록': (SmashColors.poll, 0xFF0B6E69),
      '연한 청록': (SmashColors.pollTint, 0xFFDCF1EF),
      '투표 색 위 글자': (SmashColors.onPoll, 0xFFFFFFFF),
      '화면 바탕 회색': (SmashColors.background, 0xFFF2F2F7),
      '표면': (SmashColors.surface, 0xFFFFFFFF),
      '눌린 표면': (SmashColors.surfacePressed, 0xFFEDEDF2),
      '내 선택 결과 막대': (SmashColors.pollBar, 0xFFC4E8E4),
      '본문 글자': (SmashColors.text, 0xFF000000),
      '보조 글자': (SmashColors.textSecondary, 0xFF5C5C63),
      '비활성 글자': (SmashColors.textDisabled, 0xFF9A9AA2),
      '구분선': (SmashColors.line, 0xFFE3E3E8),
      '조작 요소 테두리': (SmashColors.border, 0xFF80808A),
      '비활성 채움': (SmashColors.fillDisabled, 0xFFE9E9EE),
      '결과 막대 중립': (SmashColors.fillBar, 0xFFDEDEE5),
      '화면 가림 막': (SmashColors.scrim, 0x7A000000),
      '그림자': (SmashColors.shadow, 0x1F000000),
      '사진 설명 막': (SmashColors.photoCaptionScrim, 0xB3000000),
    };
    pinned.forEach((name, pair) {
      test(name, () => expect(pair.$1, Color(pair.$2)));
    });
  });

  group('색 사이의 관계', () {
    test('눌림 색은 브랜드보다 어둡고 같은 색조다', () {
      final base = HSLColor.fromColor(SmashColors.brand);
      final pressed = HSLColor.fromColor(SmashColors.brandPressed);

      expect(pressed.lightness, lessThan(base.lightness));
      expect(hueGap(SmashColors.brandPressed, SmashColors.brand), lessThan(2));
    });

    test('연한 배경과 진한 글자색은 브랜드와 같은 색조다', () {
      for (final c in [
        SmashColors.brandTint,
        SmashColors.brandTintSoft,
        SmashColors.brandDeep,
      ]) {
        expect(hueGap(c, SmashColors.brand), lessThan(5), reason: hex(c));
      }
    });

    test('밝기 순서: 진한 남보라 < 남보라 < 연한 남보라 < 더 연한 남보라 < 흰색', () {
      double l(Color c) => HSLColor.fromColor(c).lightness;
      expect(l(SmashColors.brandDeep), lessThan(l(SmashColors.brand)));
      expect(l(SmashColors.brand), lessThan(l(SmashColors.brandTint)));
      expect(l(SmashColors.brandTint), lessThan(l(SmashColors.brandTintSoft)));
      expect(l(SmashColors.brandTintSoft), lessThan(1.0));
    });

    test('연한 청록은 투표 청록과 같은 색조이고 더 밝다', () {
      expect(hueGap(SmashColors.pollTint, SmashColors.poll), lessThan(8));
      expect(
        HSLColor.fromColor(SmashColors.pollTint).lightness,
        greaterThan(HSLColor.fromColor(SmashColors.poll).lightness),
      );
    });

    test('활동(남보라)과 투표(청록)는 정상 시각에서 색차 20 이상이다', () {
      expect(
        visionDelta(SmashColors.brand, SmashColors.poll, ColorVision.normal),
        greaterThanOrEqualTo(20.0),
      );
    });

    test('투표 결과의 내 막대(연한 청록)와 다른 막대(중립)는 구분된다', () {
      expect(
        visionDelta(
          SmashColors.pollTint,
          SmashColors.fillDisabled,
          ColorVision.normal,
        ),
        greaterThanOrEqualTo(5.0),
      );
    });

    test('중립 채움(비활성, 배지)은 화면 바탕과 표면 위에서 보인다', () {
      for (final bg in [SmashColors.background, SmashColors.surface]) {
        expect(
          contrastRatio(SmashColors.fillDisabled, bg),
          greaterThanOrEqualTo(1.08),
          reason: hex(bg),
        );
      }
    });
  });

  test('중립 회색은 색조가 거의 없다 (세 채널 차이 12 이하): 글자, 선, 면이 시안의 중립 회색 계열이다', () {
    for (final c in [
      SmashColors.text,
      SmashColors.textSecondary,
      SmashColors.textDisabled,
      SmashColors.line,
      SmashColors.border,
      SmashColors.fillDisabled,
      SmashColors.fillBar,
      SmashColors.surfacePressed,
      SmashColors.background,
    ]) {
      final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
      final spread = [r, g, b].reduce((a, b) => a > b ? a : b) - [r, g, b].reduce((a, b) => a < b ? a : b);
      expect(spread, lessThanOrEqualTo(12), reason: hex(c));
    }
  });

  test('사진 위 설명 막은 색 토큰을 쓴다 (컴포넌트에 색 값을 직접 적지 않는다)', () {
    expect(SmashPhotoTile.captionScrim, SmashColors.photoCaptionScrim);
  });

  group('투표 청록과 성공 초록은 비슷하다: 색만으로 구분하지 않는다', () {
    test('색차가 20 미만이라 아이콘과 문구로 구분해야 한다', () {
      expect(
        visionDelta(SmashColors.poll, SmashColors.success, ColorVision.normal),
        lessThan(20.0),
        reason: '색차가 커지면 이 규칙의 근거를 다시 본다',
      );
    });

    test('주색(남보라)은 성공 초록과 충분히 달라서 이 규칙이 필요 없다 (색차 20 이상)', () {
      expect(
        visionDelta(SmashColors.brand, SmashColors.success, ColorVision.normal),
        greaterThanOrEqualTo(20.0),
      );
    });

    test('투표 배지와 성공 배지는 아이콘이 서로 다르고 둘 다 있다 (색이 비슷해도 구분된다)', () {
      final poll = SmashBadge.iconFor(SmashBadgeTone.poll);
      final success = SmashBadge.iconFor(SmashBadgeTone.success);
      expect(poll, isNotNull);
      expect(success, isNotNull);
      expect(poll, isNot(success));
      for (final tone in SmashBadgeTone.values.where((t) => t != SmashBadgeTone.poll)) {
        expect(SmashBadge.iconFor(tone), isNot(poll), reason: '$tone');
      }
    });

    test('투표 안내와 성공 안내 줄도 아이콘이 서로 다르다', () {
      expect(
        SmashInlineNotice.iconFor(SmashNoticeTone.success),
        isNot(SmashInlineNotice.iconFor(SmashNoticeTone.info)),
      );
    });

    test('성공을 알리는 배지와 안내 줄에는 아이콘이 있고 주색 안내와 모양이 다르다', () {
      expect(SmashBadge.iconFor(SmashBadgeTone.success), isNotNull);
      expect(
        SmashBadge.iconFor(SmashBadgeTone.success),
        isNot(SmashBadge.iconFor(SmashBadgeTone.info)),
      );
      expect(
        SmashInlineNotice.iconFor(SmashNoticeTone.success),
        isNot(SmashInlineNotice.iconFor(SmashNoticeTone.info)),
      );
    });
  });

  group('글자 대비 (WCAG AA 4.5:1)', () {
    void expectText(String name, Color fg, Color bg) {
      test(name, () {
        expect(
          contrastRatio(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason:
              '${hex(fg)} on ${hex(bg)} = ${contrastRatio(fg, bg).toStringAsFixed(2)}',
        );
      });
    }

    final backgrounds = <String, Color>{
      '화면 배경': SmashColors.background,
      '표면': SmashColors.surface,
      '브랜드 연한 배경(진)': SmashColors.brandTint,
      '브랜드 연한 배경(연)': SmashColors.brandTintSoft,
    };
    backgrounds.forEach((name, bg) {
      expectText('본문 글자 / $name', SmashColors.text, bg);
      expectText('브랜드 글자 / $name', SmashColors.brand, bg);
      expectText('진한 남보라 글자 / $name', SmashColors.brandDeep, bg);
      expectText('보조 글자 / $name', SmashColors.textSecondary, bg);
    });
    expectText('보조 글자 / 비활성 배경', SmashColors.textSecondary, SmashColors.fillDisabled);
    expectText('보조 글자 / 결과 막대(내 선택)', SmashColors.textSecondary, SmashColors.pollBar);
    expectText('보조 글자 / 결과 막대(중립)', SmashColors.textSecondary, SmashColors.fillBar);
    expectText('본문 글자 / 결과 막대(내 선택)', SmashColors.text, SmashColors.pollBar);
    expectText('투표 색 글자 / 결과 막대(내 선택)', SmashColors.poll, SmashColors.pollBar);
    expectText('보조 버튼 글자(진한 남보라) / 눌린 보조 버튼', SmashColors.brandDeep,
        Color.lerp(SmashColors.brandTint, SmashColors.brand, 0.12)!);
    expectText('보조 글자 / 연한 청록', SmashColors.textSecondary, SmashColors.pollTint);
    expectText('본문 글자 / 연한 청록', SmashColors.text, SmashColors.pollTint);

    expectText('브랜드 위 글자', SmashColors.onBrand, SmashColors.brand);
    expectText('눌린 브랜드 위 글자', SmashColors.onBrand, SmashColors.brandPressed);
    expectText('진한 남보라 위 흰 글자', SmashColors.onBrand, SmashColors.brandDeep);

    expectText('투표 색 위 글자', SmashColors.onPoll, SmashColors.poll);
    expectText('투표 색 글자 / 표면', SmashColors.poll, SmashColors.surface);
    expectText('투표 색 글자 / 화면 배경', SmashColors.poll, SmashColors.background);
    expectText('투표 색 글자 / 연한 청록', SmashColors.poll, SmashColors.pollTint);

    expectText('성공 글자 / 표면', SmashColors.success, SmashColors.surface);
    expectText('성공 글자 / 성공 배경', SmashColors.success, SmashColors.successBg);
    expectText('경고 글자 / 표면', SmashColors.warning, SmashColors.surface);
    expectText('경고 글자 / 경고 배경', SmashColors.warning, SmashColors.warningBg);
    expectText('오류 글자 / 표면', SmashColors.danger, SmashColors.surface);
    expectText('오류 글자 / 오류 배경', SmashColors.danger, SmashColors.dangerBg);
    expectText('성공 글자 / 화면 배경', SmashColors.success, SmashColors.background);
    expectText('경고 글자 / 화면 배경', SmashColors.warning, SmashColors.background);
    expectText('오류 글자 / 화면 배경', SmashColors.danger, SmashColors.background);

    expectText('상태색 채움 위 글자 / 성공', SmashColors.onBrand, SmashColors.success);
    expectText('상태색 채움 위 글자 / 경고', SmashColors.onBrand, SmashColors.warning);
    expectText('상태색 채움 위 글자 / 오류', SmashColors.onBrand, SmashColors.danger);
  });

  group('비텍스트 대비 (조작 요소 3:1)', () {
    test('입력창, 칩 테두리는 표면과 화면 배경 위에서 3:1 이상', () {
      expect(contrastRatio(SmashColors.border, SmashColors.surface), greaterThanOrEqualTo(3.0));
      expect(contrastRatio(SmashColors.border, SmashColors.background), greaterThanOrEqualTo(3.0));
    });

    test('포커스, 선택 표시(브랜드와 투표 색)는 표면과 화면 배경 위에서 3:1 이상', () {
      for (final c in [SmashColors.brand, SmashColors.poll]) {
        expect(contrastRatio(c, SmashColors.surface), greaterThanOrEqualTo(3.0));
        expect(contrastRatio(c, SmashColors.background), greaterThanOrEqualTo(3.0));
      }
    });

    test('결과 막대는 회색 화면 바탕 줄 위에서 보인다 (1.15 이상, 숫자도 함께 전한다)', () {
      for (final bar in [SmashColors.pollBar, SmashColors.fillBar]) {
        expect(contrastRatio(bar, SmashColors.background), greaterThanOrEqualTo(1.15), reason: hex(bar));
      }
    });

    test('눌린 카드는 화면 바탕 회색과 구분된다 (흰색보다 어둡고 바탕보다 어둡다)', () {
      expect(contrastRatio(SmashColors.surfacePressed, SmashColors.surface), greaterThanOrEqualTo(1.1));
      expect(
        contrastRatio(SmashColors.surfacePressed, SmashColors.background),
        greaterThanOrEqualTo(1.04),
      );
    });

    test('빈 선택 표시(보조 글자색 동그라미)는 줄의 모든 면 위에서 3:1 이상이다', () {
      for (final bg in [
        SmashColors.background,
        SmashColors.fillDisabled,
        SmashColors.pollBar,
        SmashColors.fillBar,
        SmashColors.pollTint,
      ]) {
        expect(contrastRatio(SmashColors.textSecondary, bg), greaterThanOrEqualTo(3.0), reason: hex(bg));
      }
    });

    test('장식용 구분선(line)은 조작 요소 테두리가 아니므로 테두리보다 연하다', () {
      expect(contrastRatio(SmashColors.line, SmashColors.surface),
          lessThan(contrastRatio(SmashColors.border, SmashColors.surface)));
    });
  });

  group('비활성', () {
    test('비활성 글자는 보조 글자보다 흐리지만 배경과는 구분된다', () {
      final disabled = contrastRatio(SmashColors.textDisabled, SmashColors.surface);
      final secondary = contrastRatio(SmashColors.textSecondary, SmashColors.surface);

      expect(disabled, lessThan(secondary));
      expect(disabled, greaterThan(2.0));
    });
  });
}
