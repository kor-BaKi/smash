import 'package:app/core/format/person_name.dart';
import 'package:flutter_test/flutter_test.dart';

/// 구분 이름이 붙은 이름
void main() {
  test('구분 이름이 있으면 괄호 안에 붙인다', () {
    expect(personName('김민준', '키 큰'), '김민준 (키 큰)');
  });

  test('구분 이름이 없거나 비어 있으면 이름만이다', () {
    for (final none in [null, '', '  ']) {
      expect(personName('김민준', none), '김민준');
    }
  });
}
