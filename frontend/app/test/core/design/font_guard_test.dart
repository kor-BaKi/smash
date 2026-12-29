import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/migrated_screens.dart';

/// 글꼴(SUITE) 지킴이.
///
/// 1. **굵기**: 앱 코드(`lib` 전체, 옛 화면 포함)가 쓰는 굵기는 pubspec에 선언된 SUITE 굵기(400, 500, 600, 700)뿐이다.
///    선언하지 않은 굵기(800 등)를 지정하면 글꼴이 없는 굵기를 흉내 내거나 다른 굵기로 바뀐다.
///    (`FontWeight.bold`는 700이다. `FontWeight.lerp`는 두 끝이 선언된 굵기이면 사이값도 모두 선언된 값이다)
/// 2. **글꼴 이름**: 글꼴 이름은 `typography.dart`의 `titleFamily`, `bodyFamily`에서만 정한다 (`lib` 전체).
///    예외는 라이선스 화면 코드(`font_licenses.dart`)뿐이다. 글꼴 이름은 라이선스에 적힌 이름을 써야 하기 때문이다.
/// 3. **SUITE가 그리지 못하는 기호**: 아래 [missingGlyphs]는 SUITE에 글자 모양이 없다 (다른 글꼴로 대체되거나 빈칸).
///    새 디자인 코드(`lib/core/design`과 [migratedScreens])의 문구에 쓰지 않는다.
///    SUITE가 그리는 `·`, `→`, `✓`, `…`, `●`, `○`, `※`, `▶`, `▲`, `₩` 등은 써도 된다.
void main() {
  /// SUITE(SUITE-*.ttf)에 글자 모양이 없거나 그려 보면 빈칸인 문자. 큰 글씨로 그려 보고 확인했다.
  /// (– — • ～ ✔ ✕ › ‹ ▾ 와 이모지. 이모지는 [_isEmoji]로 따로 본다)
  const missingGlyphs = '–—•～✔✕›‹▾';

  List<File> dartFiles(String dir) => [
    for (final e in Directory(dir).listSync(recursive: true))
      if (e is File && e.path.endsWith('.dart')) e,
  ];

  List<File> newDesignScope() => [
    ...dartFiles('lib/core/design'),
    for (final path in migratedScreens) File(path),
  ];

  /// 한 줄 주석(`//`, `///`)을 지운 소스.
  String code(File f) => f
      .readAsStringSync()
      .split('\n')
      .map((l) => l.replaceFirst(RegExp(r'(?<!:)//.*'), ''))
      .join('\n');

  /// pubspec에서 SUITE 굵기 선언을 읽는다.
  Set<int> declaredWeights() {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final block = RegExp(
      r'- family: SUITE\n\s+fonts:\n((?:\s+- asset: .*\n\s+weight: \d+\n?)+)',
    ).firstMatch(pubspec)!.group(1)!;
    return {
      for (final m in RegExp(r'weight: (\d+)').allMatches(block))
        int.parse(m.group(1)!),
    };
  }

  /// 소스에서 쓰는 굵기 이름을 숫자로. 알 수 없는 이름은 null(= 위반).
  List<(String, int?)> usedWeights(String source) => [
    for (final m in RegExp(r'FontWeight\.(\w+)').allMatches(source))
      (
        m.group(0)!,
        switch (m.group(1)!) {
          final n when RegExp(r'^w[1-9]00$').hasMatch(n) => int.parse(n.substring(1)),
          'normal' => 400,
          'bold' => 700,
          'lerp' => 0, // 인자의 굵기를 따로 본다
          _ => null,
        },
      ),
  ];

  List<String> badWeights(String source, Set<int> declared) => [
    for (final (text, weight) in usedWeights(source))
      if (weight != 0 && (weight == null || !declared.contains(weight))) text,
  ];

  List<String> familyLiterals(String source) => RegExp(
    r'''['"](SUITE|BMJUA|Pretendard)['"]''',
  ).allMatches(source).map((m) => m.group(0)!).toList();

  bool isEmoji(int rune) => rune >= 0x1F000;

  List<String> blanks(String source) => [
    for (final rune in source.runes)
      if (missingGlyphs.runes.contains(rune) || isEmoji(rune))
        String.fromCharCode(rune),
  ];

  group('스캐너 점검 (가짜 소스)', () {
    const declared = {400, 500, 600, 700};

    test('선언되지 않은 굵기를 찾는다', () {
      expect(badWeights('FontWeight.w400, FontWeight.w700', declared), isEmpty);
      expect(badWeights('FontWeight.bold, FontWeight.normal', declared), isEmpty);
      expect(badWeights('FontWeight.w800', declared), ['FontWeight.w800']);
      expect(badWeights('FontWeight.w900', declared), ['FontWeight.w900']);
      expect(badWeights('FontWeight.w300', declared), ['FontWeight.w300']);
      expect(badWeights('FontWeight.w4000', declared), ['FontWeight.w4000']);
      expect(badWeights('FontWeight.lerp(FontWeight.w400, FontWeight.w600, t)', declared), isEmpty);
      expect(
        badWeights('FontWeight.lerp(FontWeight.w400, FontWeight.w800, t)', declared),
        ['FontWeight.w800'],
      );
    });

    test('글꼴 이름 직접 쓰기를 찾는다', () {
      expect(familyLiterals("fontFamily: 'SUITE',"), ["'SUITE'"]);
      expect(familyLiterals("fontFamily: 'BMJUA',"), ["'BMJUA'"]);
      expect(familyLiterals('fontFamily: "Pretendard",'), ['"Pretendard"']);
      expect(familyLiterals('fontFamily: SmashText.bodyFamily,'), isEmpty);
    });

    test('그리지 못하는 기호와 이모지를 찾는다 (그리는 기호는 허용)', () {
      expect(blanks("'13:00~15:00 · 3/4회 → 확인 ✓ … ● ○ ※ ▶ ▲ ₩'"), isEmpty);
      expect(blanks("'13:00–15:00'"), ['–']);
      expect(blanks("'안내 • 확인'"), ['•']);
      expect(blanks("'닫기 ✕'"), ['✕']);
      expect(blanks("'📝 메모'"), ['📝']);
    });
  });

  test('pubspec의 SUITE 굵기는 400, 500, 600, 700이고 파일이 모두 있다', () {
    expect(declaredWeights(), {400, 500, 600, 700});
    for (final name in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      expect(File('assets/fonts/SUITE-$name.ttf').existsSync(), isTrue, reason: name);
    }
  });

  test('앱 코드 전체(lib)가 쓰는 굵기는 모두 선언된 굵기다 (옛 화면 포함, 가짜 볼드 방지)', () {
    final declared = declaredWeights();
    final files = dartFiles('lib');
    expect(files.length, greaterThan(100));
    for (final f in files) {
      expect(badWeights(code(f), declared), isEmpty, reason: f.path);
    }
  });

  test('글꼴 이름은 typography.dart의 두 토큰에서만 정한다 (lib 전체, 라이선스 화면 코드 제외)', () {
    for (final f in dartFiles('lib')) {
      if (f.path.endsWith('core/design/typography.dart')) continue;
      if (f.path.endsWith('core/licenses/font_licenses.dart')) continue;
      expect(familyLiterals(code(f)), isEmpty, reason: f.path);
    }
    final typography = code(File('lib/core/design/typography.dart'));
    expect(familyLiterals(typography), hasLength(2), reason: '제목용과 본문용 두 곳');
  });

  test('검사 범위가 비어 있지 않고 모든 파일이 있다', () {
    final files = newDesignScope();
    expect(files.length, greaterThan(40));
    for (final f in files) {
      expect(f.existsSync(), isTrue, reason: f.path);
    }
  });

  test('새 디자인 문구에는 SUITE가 그리지 못하는 기호와 이모지가 없다', () {
    for (final f in newDesignScope()) {
      expect(blanks(code(f)), isEmpty, reason: f.path);
    }
  });

  group('글꼴 파일', () {
    bool hasFeature(String path, String tag) =>
        String.fromCharCodes(File(path).readAsBytesSync()).contains(tag);

    test('주아체는 쓰이지 않아 파일과 선언이 없다', () {
      expect(File('assets/fonts/BMJUA_otf.otf').existsSync(), isFalse);
      expect(File('pubspec.yaml').readAsStringSync(), isNot(contains('BMJUA')));
    });

    test('Pretendard도 쓰이지 않아 파일과 선언이 없고, 대체 글꼴을 지정한 곳이 없다', () {
      expect(File('pubspec.yaml').readAsStringSync(), isNot(contains('Pretendard')));
      final names = [
        for (final e in Directory('assets').listSync(recursive: true)) e.path,
      ];
      expect(names.where((n) => n.contains('Pretendard')), isEmpty);
      for (final f in dartFiles('lib')) {
        expect(code(f), isNot(contains('fontFamilyFallback')), reason: f.path);
      }
    });

    test('SUITE에는 자릿수 폭을 같게 하는 기능(tnum)이 있다 (SmashText.tabular가 실제로 동작한다)', () {
      for (final name in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        expect(hasFeature('assets/fonts/SUITE-$name.ttf', 'tnum'), isTrue, reason: name);
      }
    });
  });
}
