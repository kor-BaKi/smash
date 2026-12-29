import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android 설정 파일이 앱 기능에 필요한 것만 갖고 있는지 (화면 시험으로는 드러나지 않는다)
void main() {
  const main = 'android/app/src/main';
  final manifest = File('$main/AndroidManifest.xml').readAsStringSync();

  /// 태그 하나의 글자 (여는 꺾쇠부터 닫는 꺾쇠까지)
  String tag(String start) {
    final i = manifest.indexOf(start);
    expect(i, isNonNegative, reason: start);
    return manifest.substring(i, manifest.indexOf('>', i) + 1);
  }

  test('권한은 인터넷과 옛 Android의 사진 저장 두 가지뿐이다', () {
    final names = [
      for (final m in RegExp(
        r'<uses-permission[^>]*android:name="([^"]+)"',
      ).allMatches(manifest))
        m.group(1),
    ];
    expect(names, [
      'android.permission.INTERNET',
      'android.permission.WRITE_EXTERNAL_STORAGE',
    ]);
  });

  test('Android 10까지는 사진을 앨범에 저장할 수 있다 (gal 설명서의 두 설정)', () {
    final permission = manifest.substring(
      manifest.indexOf('android.permission.WRITE_EXTERNAL_STORAGE'),
    );
    expect(
      permission.substring(0, permission.indexOf('/>')),
      contains('android:maxSdkVersion="29"'),
    );
    expect(
      tag('<application'),
      contains('android:requestLegacyExternalStorage="true"'),
    );
  });

  test('토스와 전화 앱이 있는지 물어볼 수 있다 (Android 11부터는 적어 두지 않으면 늘 없다고 나온다)', () {
    final queries = manifest.substring(
      manifest.indexOf('<queries>'),
      manifest.indexOf('</queries>'),
    );
    for (final scheme in ['supertoss', 'tel']) {
      expect(
        RegExp(
          '<intent>\\s*<action android:name="android.intent.action.VIEW"/>\\s*'
          '<data android:scheme="$scheme"/>\\s*</intent>',
        ).hasMatch(queries),
        isTrue,
        reason: scheme,
      );
    }
  });

  test('개발용 설정과 백업이 켜져 있지 않다', () {
    final app = tag('<application');
    expect(app, contains('android:allowBackup="false"'));
    expect(app, isNot(contains('debuggable')));
    expect(app, isNot(contains('usesCleartextTraffic')));
    expect(app, isNot(contains('networkSecurityConfig')));
  });

  test('기기가 어두운 화면이어도 시작 화면은 밝다 (어두운 화면용 테마가 없다)', () {
    final night = [
      for (final e in Directory('$main/res').listSync(recursive: true))
        if (e is File && e.parent.path.split('/').last.contains('night'))
          e.path,
    ];
    expect(night, isEmpty);
    final styles = File('$main/res/values/styles.xml').readAsStringSync();
    expect(
      RegExp(
        'parent="@android:style/Theme.Light.NoTitleBar"',
      ).allMatches(styles).length,
      2,
    );
    expect(styles, isNot(contains('Theme.Black')));
  });
}
