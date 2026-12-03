import 'dart:io';

import 'package:app/core/licenses/font_licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<LicenseEntry>> _entries(String package) async {
  final all = await LicenseRegistry.licenses.toList();
  return all.where((e) => e.packages.contains(package)).toList();
}

Future<List<LicenseEntry>> _pretendardEntries() => _entries('Pretendard');
Future<List<LicenseEntry>> _suiteEntries() => _entries('SUITE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LicenseRegistry.reset();
    resetFontLicensesForTest();
  });

  group('글꼴 라이선스 등록', () {
    test('등록하면 Pretendard 라이선스 전문이 라이선스 화면 목록에 나온다', () async {
      registerFontLicenses();

      final entries = await _pretendardEntries();

      expect(entries, hasLength(1));
      final text = entries.single.paragraphs.map((p) => p.text).join('\n');
      expect(text, contains('SIL Open Font License, Version 1.1'));
      expect(text, contains("Reserved Font Name 'Pretendard'"));
    });

    test('등록하면 SUITE 라이선스 전문(저작권 표기 포함)이 라이선스 화면 목록에 나온다', () async {
      registerFontLicenses();

      final entries = await _suiteEntries();

      expect(entries, hasLength(1));
      final text = entries.single.paragraphs.map((p) => p.text).join('\n');
      expect(text, contains('Copyright (c) 2023, SUNN (http://sun.fo/suite)'));
      expect(text, contains('with Reserved Font Name SUITE.'));
      expect(text, contains('SIL Open Font License, Version 1.1'));
      // 화면이 읽는 자산이 실제 파일의 원문과 같다 (고쳐 쓰지 않는다)
      final file = File('assets/licenses/SUIT_OFL.txt').readAsStringSync();
      expect(text.replaceAll(RegExp(r'\s+'), ''), file.replaceAll(RegExp(r'\s+'), ''));
    });

    test('여러 번 호출해도 한 번만 등록한다', () async {
      registerFontLicenses();
      registerFontLicenses();
      registerFontLicenses();

      expect(await _pretendardEntries(), hasLength(1));
      expect(await _suiteEntries(), hasLength(1));
    });

    test('라이선스 자산이 pubspec에 등록되어 있다', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- $pretendardLicenseAsset'));
      expect(pubspec, contains('- $suiteLicenseAsset'));
    });

    test('등록하지 않으면 목록에 없다 (등록 코드가 실제로 필요함을 확인)', () async {
      expect(await _pretendardEntries(), isEmpty);
      expect(await _suiteEntries(), isEmpty);
    });
  });

  group('번들 글꼴 무결성 (Pretendard, 되돌림용: OFL 수정본은 Pretendard 이름을 쓸 수 없음)', () {
    // 공식 저장소 packages/pretendard/dist/public/static 의 원본 파일 크기 (v1.3.9)
    // 서브셋이나 변환을 하면 크기가 달라지므로 실수로 수정한 파일이 들어오는 것을 막는 안전장치.
    // 글꼴을 교체하거나 정리하면 이 목록도 함께 바꾼다.
    const officialSizes = <String, int>{
      'Pretendard-Regular.otf': 1574352,
      'Pretendard-Medium.otf': 1584068,
      'Pretendard-SemiBold.otf': 1583704,
      'Pretendard-Bold.otf': 1576660,
      'Pretendard-ExtraBold.otf': 1568512,
    };

    officialSizes.forEach((name, size) {
      test('$name 은 공식 원본과 크기가 같다', () {
        final file = File('assets/fonts/$name');

        expect(file.existsSync(), isTrue, reason: '$name 파일이 없음');
        expect(file.lengthSync(), size);
      });
    });
  });

  group('번들 글꼴 무결성 (SUITE: OFL 예약 이름이라 수정본은 SUITE 이름을 쓸 수 없음)', () {
    // 레포에 넣은 SUITE 파일의 크기 (2026-12-03 확인). 서브셋이나 변환으로 달라진 파일이 들어오는 것을 막는 안전장치.
    // 글꼴을 교체하거나 정리하면 이 목록도 함께 바꾼다.
    const sizes = <String, int>{
      'SUITE-Regular.ttf': 572312,
      'SUITE-Medium.ttf': 570236,
      'SUITE-SemiBold.ttf': 569440,
      'SUITE-Bold.ttf': 568888,
    };

    sizes.forEach((name, size) {
      test('$name 은 넣은 파일과 크기가 같다', () {
        final file = File('assets/fonts/$name');

        expect(file.existsSync(), isTrue, reason: '$name 파일이 없음');
        expect(file.lengthSync(), size);
      });
    });
  });
}
