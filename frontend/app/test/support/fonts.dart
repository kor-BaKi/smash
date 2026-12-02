import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 화면의 글자 폭이 실제와 같도록 앱 글꼴을 모두 불러온다 (테스트 기본 글꼴은 폭이 다르다).
///
/// 앱의 글자 토큰은 주아체(BMJUA)를 쓰고, 되돌림용 Pretendard도 함께 불러 둔다.
/// 주아체는 Regular 한 벌뿐이다.
Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final jua = FontLoader('BMJUA')
    ..addFont(rootBundle.load('assets/fonts/BMJUA_otf.otf'));
  final pretendard = FontLoader('Pretendard')
    ..addFont(rootBundle.load('assets/fonts/Pretendard-Regular.otf'))
    ..addFont(rootBundle.load('assets/fonts/Pretendard-SemiBold.otf'))
    ..addFont(rootBundle.load('assets/fonts/Pretendard-Bold.otf'));
  await Future.wait([jua.load(), pretendard.load()]);
}
