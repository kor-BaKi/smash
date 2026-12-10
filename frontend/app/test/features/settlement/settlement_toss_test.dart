import 'dart:io';

import 'package:app/features/settlement/settlement_toss.dart';
import 'package:flutter_test/flutter_test.dart';

/// 토스 주소 만들기. 한글은 %로 인코딩되고 계좌의 하이픈은 빠지며 금액은 서버가 준 값 그대로이다
void main() {
  group('주소 만들기', () {
    test('supertoss://send 에 bank, accountNo, amount를 쿼리로 담는다', () {
      final uri = SettlementToss.uri(
        bank: '국민은행',
        accountNumber: '123456-01-234567',
        amount: 3000,
      );
      expect(uri.scheme, 'supertoss');
      expect(uri.host, 'send');
      expect(uri.path, isEmpty);
      expect(uri.queryParameters, {
        'bank': '국민은행',
        'accountNo': '12345601234567',
        'amount': '3000',
      });
    });

    test('한글 은행 이름은 %로 인코딩된다 (글자 그대로 들어가지 않는다)', () {
      final text = SettlementToss.uri(
        bank: '카카오뱅크',
        accountNumber: '3333-01-1234567',
        amount: 5000,
      ).toString();
      expect(text, startsWith('supertoss://send?bank=%'));
      expect(RegExp(r'[가-힣]').hasMatch(text), isFalse);
      expect(
        Uri.parse(text).queryParameters['bank'],
        '카카오뱅크',
        reason: '디코딩하면 원래 이름',
      );
    });

    test('공백이 든 직접 입력 은행은 +가 아니라 %20이다', () {
      final text = SettlementToss.uri(
        bank: ' 새마을 금고 ',
        accountNumber: '9003-1234-5678',
        amount: 1,
      ).toString();
      expect(
        text,
        contains('bank=%EC%83%88%EB%A7%88%EC%9D%84%20%EA%B8%88%EA%B3%A0'),
      );
      expect(text, isNot(contains('+')));
      expect(Uri.parse(text).queryParameters['bank'], '새마을 금고');
    });

    test('직접 입력한 은행 이름에 &, =, #, +가 있어도 값이 깨지지 않는다', () {
      const bank = 'A&B=은행#1+2';
      final uri = SettlementToss.uri(
        bank: bank,
        accountNumber: '123-456',
        amount: 10,
      );
      expect(uri.queryParameters, {
        'bank': bank,
        'accountNo': '123456',
        'amount': '10',
      });
    });

    test('하이픈이 여러 개여도 모두 빠지고 숫자만 남는다', () {
      expect(
        SettlementToss.uri(
          bank: '신한은행',
          accountNumber: '110-123-456789-0',
          amount: 100,
        ).queryParameters['accountNo'],
        '1101234567890',
      );
    });

    test('금액은 받은 정수를 그대로 쓴다 (다시 계산하지 않는다)', () {
      for (final amount in [1, 3000, 3333, 1000000]) {
        expect(
          SettlementToss.uri(
            bank: '국민은행',
            accountNumber: '123-456',
            amount: amount,
          ).queryParameters['amount'],
          '$amount',
        );
      }
    });

    test('안내 문구에 주소나 계좌 글자가 없다', () {
      expect(SettlementToss.unavailableMessage, isNot(contains('supertoss')));
      expect(SettlementToss.unavailableMessage, isNot(contains('://')));
    });
  });

  group('주소를 남기지 않는다 (소스 확인)', () {
    final files = Directory(
      'lib/features/settlement',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));

    test('정산 화면 코드 어디에도 로그 출력이 없다', () {
      for (final f in files) {
        final source = f.readAsStringSync();
        for (final banned in [
          'print(',
          'debugPrint(',
          'log(',
          'dart:developer',
        ]) {
          expect(
            source.contains(banned),
            isFalse,
            reason: '${f.path}: $banned',
          );
        }
      }
    });

    test('주소는 열기 호출에만 넘기고 글자로 바꿔 쓰지 않는다 (toString, 문자열 보간 없음)', () {
      final page = File(
        'lib/features/settlement/settlement_page.dart',
      ).readAsStringSync();
      final toss = File(
        'lib/features/settlement/settlement_toss.dart',
      ).readAsStringSync();
      expect(page.contains('uri.toString'), isFalse);
      expect(RegExp(r'\$\{?uri').hasMatch(page), isFalse);
      expect(RegExp(r'\$\{?uri').hasMatch(toss), isFalse);
      expect(toss.contains('toString'), isFalse);
    });

    test('기존 url_launcher 설정은 그대로 있다 (의존성, iOS, Android)', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('url_launcher:'),
      );
      if (File('ios/Runner/Info.plist').existsSync()) {
        expect(
          File('ios/Runner/Info.plist').readAsStringSync(),
          contains('<string>supertoss</string>'),
        );
      }
      if (File('android/app/src/main/AndroidManifest.xml').existsSync()) {
        expect(
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
          contains('android:scheme="supertoss"'),
        );
      }
    });
  });
}
