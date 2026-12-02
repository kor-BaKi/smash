import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/migrated_screens.dart';

/// 글꼴(주아체) 지킴이.
///
/// 새 디자인 코드(`lib/core/design`과 새 디자인으로 옮긴 화면 [migratedScreens])에서 다음을 막는다.
/// 1. **w400이 아닌 굵기**: 주아체는 Regular 한 벌뿐이라 다른 굵기는 글꼴이 없는 굵기를 흉내 낸 가짜 볼드가 된다.
///    위계는 크기와 색으로 구분한다. (토큰 자체가 모두 w400인 것은 `typography_test`가 검사한다)
/// 2. **글꼴 이름을 직접 쓰기**: 글꼴 이름은 `typography.dart`의 `titleFamily`, `bodyFamily`에서만 정한다.
/// 3. **주아체가 그리지 못하는 기호**: 아래 [blankGlyphs]는 주아체에 글자 모양이 없어서 빈칸으로 그려지거나
///    네모(두부)로 보인다. 앱 문구에 쓰지 않는다 (구분자는 `/`, `~`, `,`, 줄바꿈 등을 쓴다).
///
/// 옛 화면(아직 옮기지 않은 화면)은 검사하지 않는다. 옛 화면을 새로 만들 때 이 범위에 들어온다.
void main() {
  /// 주아체(BMJUA_otf.otf)로 큰 글씨로 그려 보고 확인한 "빈칸 또는 네모로 그려지는" 문자.
  /// (– — · • ● → ～ ※ ○ ▶ ▲ ₩ 는 빈칸, ✓ ✔ ✕ 와 이모지는 글꼴에 없어서 다른 글꼴로 대체된다)
  const blankGlyphs = '–—·•●→～※○▶▲₩✓✔✕◀▼►◆■□★☆';

  List<File> scope() {
    final files = <File>[];
    for (final e in Directory('lib/core/design').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) files.add(e);
    }
    for (final path in migratedScreens) {
      files.add(File(path));
    }
    return files;
  }

  /// 한 줄 주석(`//`, `///`)을 지운 소스. 문자열 안의 `//`(주소 등)는 쓰지 않는 코드라 단순하게 처리한다.
  String code(File f) => f
      .readAsStringSync()
      .split('\n')
      .map((l) => l.replaceFirst(RegExp(r'(?<!:)//.*'), ''))
      .join('\n');

  List<String> badWeights(String source) => RegExp(
    r'FontWeight\.(?!w400\b)\w+',
  ).allMatches(source).map((m) => m.group(0)!).toList();

  List<String> familyLiterals(String source) => RegExp(
    r'''['"](BMJUA|Pretendard)['"]''',
  ).allMatches(source).map((m) => m.group(0)!).toList();

  List<String> blanks(String source) => [
    for (final rune in source.runes)
      if (blankGlyphs.runes.contains(rune) || rune >= 0x1F000)
        String.fromCharCode(rune),
  ];

  group('스캐너 점검 (가짜 소스)', () {
    test('w400 외 굵기를 찾는다', () {
      expect(badWeights('fontWeight: FontWeight.w400,'), isEmpty);
      expect(badWeights('fontWeight: FontWeight.w600,'), ['FontWeight.w600']);
      expect(badWeights('fontWeight: FontWeight.bold,'), ['FontWeight.bold']);
      expect(badWeights('FontWeight.w4000'), ['FontWeight.w4000']);
      expect(
        badWeights('FontWeight.lerp(FontWeight.w400, FontWeight.w600, t)'),
        ['FontWeight.lerp', 'FontWeight.w600'],
      );
    });

    test('글꼴 이름 직접 쓰기를 찾는다', () {
      expect(familyLiterals("fontFamily: 'BMJUA',"), ["'BMJUA'"]);
      expect(familyLiterals('fontFamily: "Pretendard",'), ['"Pretendard"']);
      expect(familyLiterals('fontFamily: SmashText.bodyFamily,'), isEmpty);
    });

    test('빈칸으로 그려지는 기호와 이모지를 찾는다', () {
      expect(blanks("'13:00 ~ 15:00 / 3회'"), isEmpty);
      expect(blanks("'13:00–15:00 · 참여'"), ['–', '·']);
      expect(blanks("'확인 ✓'"), ['✓']);
      expect(blanks("'📝 메모'"), ['📝']);
    });
  });

  test('검사 범위가 비어 있지 않고 모든 파일이 있다', () {
    final files = scope();
    expect(files.length, greaterThan(40));
    for (final f in files) {
      expect(f.existsSync(), isTrue, reason: f.path);
    }
  });

  test('새 디자인 코드에는 w400 외 굵기가 없다 (가짜 볼드 방지)', () {
    for (final f in scope()) {
      expect(badWeights(code(f)), isEmpty, reason: f.path);
    }
  });

  test('글꼴 이름은 typography.dart의 두 토큰에서만 정한다', () {
    for (final f in scope()) {
      if (f.path.endsWith('core/design/typography.dart')) continue;
      expect(familyLiterals(code(f)), isEmpty, reason: f.path);
    }
    final typography = code(File('lib/core/design/typography.dart'));
    expect(familyLiterals(typography), hasLength(2), reason: '제목용과 본문용 두 곳');
  });

  test('새 디자인 문구에는 주아체가 그리지 못하는 기호와 이모지가 없다', () {
    for (final f in scope()) {
      expect(blanks(code(f)), isEmpty, reason: f.path);
    }
  });

  group('글꼴 파일', () {
    bool hasFeature(String path, String tag) => String.fromCharCodes(
      File(path).readAsBytesSync(),
    ).contains(tag);

    test('주아체는 한 벌(Regular)이고 굵기 선언은 400뿐이다', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final jua = RegExp(
        r'- family: BMJUA\n\s+fonts:\n((?:\s+- asset: .*\n\s+weight: \d+\n?)+)',
      ).firstMatch(pubspec)!;
      expect(RegExp(r'asset: ').allMatches(jua.group(1)!).length, 1);
      expect(RegExp(r'weight: (\d+)').allMatches(jua.group(1)!).map((m) => m.group(1)).toList(), ['400']);
    });

    test('되돌림용 Pretendard 파일과 선언이 남아 있다', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- family: Pretendard\n'));
      for (final name in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
        expect(File('assets/fonts/Pretendard-$name.otf').existsSync(), isTrue, reason: name);
      }
    });

    test('주아체에는 자릿수 폭을 같게 하는 기능(tnum)이 없고 Pretendard에는 있다 (SmashText.tabular는 주아체에서 효과가 없다)', () {
      expect(hasFeature('assets/fonts/BMJUA_otf.otf', 'tnum'), isFalse);
      expect(hasFeature('assets/fonts/Pretendard-Regular.otf', 'tnum'), isTrue);
    });
  });
}
