import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iPhone 전용 앱이다: iPad용 화면 방향 설정이 남아 있지 않고 iPhone 설정은 그대로다
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  test('iPad용 화면 방향이 없고 iPhone 화면 방향은 그대로다', () {
    expect(plist, isNot(contains('~ipad')));
    final start = plist.indexOf('<key>UISupportedInterfaceOrientations</key>');
    expect(start, isNonNegative);
    final list = plist.substring(start, plist.indexOf('</array>', start));
    expect(
      [for (final m in RegExp('<string>(.*?)</string>').allMatches(list)) m[1]],
      [
        'UIInterfaceOrientationPortrait',
        'UIInterfaceOrientationLandscapeLeft',
        'UIInterfaceOrientationLandscapeRight',
      ],
    );
  });
}
