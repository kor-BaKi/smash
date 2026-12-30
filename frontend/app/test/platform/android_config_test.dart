import 'dart:io';
import 'dart:ui';

import 'package:app/core/design/colors.dart';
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

  group('알림의 모양과 채널', () {
    String meta(String name) =>
        tag('android:name="com.google.firebase.messaging.$name"');

    test('작은 아이콘, 강조색, 기본 채널이 매니페스트에 있다', () {
      expect(
        meta('default_notification_icon'),
        contains('@drawable/ic_notification'),
      );
      expect(
        meta('default_notification_color'),
        contains('@color/notification'),
      );
      expect(
        meta('default_notification_channel_id'),
        contains('@string/notification_channel_id'),
      );
      expect(tag('<application'), contains('android:name=".SmashApplication"'));
    });

    test('채널 이름은 "SMASH 알림"이고, 앱이 시작될 때 높은 중요도로 만든다', () {
      final strings = File('$main/res/values/strings.xml').readAsStringSync();
      expect(strings, contains('>SMASH 알림</string>'));
      final code = File(
        '$main/kotlin/com/example/app/SmashApplication.kt',
      ).readAsStringSync();
      expect(code, contains('R.string.notification_channel_id'));
      expect(code, contains('R.string.notification_channel_name'));
      expect(code, contains('NotificationManager.IMPORTANCE_HIGH'));
    });

    test('강조색은 앱 주색이다', () {
      final hex = SmashColors.brand.toARGB32().toRadixString(16).substring(2);
      expect(
        File('$main/res/values/colors.xml').readAsStringSync().toLowerCase(),
        contains('<color name="notification">#$hex</color>'),
      );
    });

    for (final (density, size) in [
      ('mdpi', 24),
      ('hdpi', 36),
      ('xhdpi', 48),
      ('xxhdpi', 72),
      ('xxxhdpi', 96),
    ]) {
      test('$density 아이콘: $size칸, 배경은 투명하고 보이는 곳은 모두 흰색이다', () async {
        final bytes = File(
          '$main/res/drawable-$density/ic_notification.png',
        ).readAsBytesSync();
        final codec = await instantiateImageCodec(bytes);
        final image = (await codec.getNextFrame()).image;
        expect((image.width, image.height), (size, size));
        final data = (await image.toByteData(
          format: ImageByteFormat.rawStraightRgba,
        ))!;
        var clear = 0, solid = 0;
        for (var i = 0; i < data.lengthInBytes; i += 4) {
          final alpha = data.getUint8(i + 3);
          if (alpha == 0) clear++;
          if (alpha > 200) solid++;
          if (alpha < 32) continue; // 거의 투명한 칸은 반올림으로 색이 어긋난다
          for (var c = 0; c < 3; c++) {
            expect(data.getUint8(i + c), greaterThan(245));
          }
        }
        expect(clear, greaterThan(size * size ~/ 4), reason: '네모로 꽉 차지 않는다');
        expect(solid, greaterThan(size * size ~/ 20));
      });
    }
  });

  test('사진을 JPG로 바꾸는 기능: 앱이 켜질 때 연결하고, 채널 이름이 Dart 쪽과 같다', () {
    const kotlin = '$main/kotlin/com/example/app';
    expect(
      File('$kotlin/MainActivity.kt').readAsStringSync(),
      contains('PhotoConverter.listen('),
    );
    for (final (file, name) in [
      ('$kotlin/PhotoConverter.kt', '"smash/photo_converter"'),
      (
        'lib/features/activity_admin/photo_converter.dart',
        "'smash/photo_converter'",
      ),
    ]) {
      expect(File(file).readAsStringSync(), contains(name));
    }
  });
}
