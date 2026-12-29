import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 화면의 글자 폭이 실제와 같도록 앱 글꼴을 모두 불러온다 (테스트 기본 글꼴은 폭이 다르다).
///
/// 앱의 글자 토큰은 SUITE(400, 500, 600, 700)를 쓴다.
Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final suite = FontLoader('SUITE');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    suite.addFont(rootBundle.load('assets/fonts/SUITE-$weight.ttf'));
  }
  await suite.load();
}
