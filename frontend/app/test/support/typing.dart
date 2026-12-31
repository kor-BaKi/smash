import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// iOS로 보고 [body]를 돌린다 (끝나면 반드시 되돌린다)
Future<void> asIOS(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

/// 입력창을 눌러 포커스를 준 뒤 [text]를 한 글자씩 쓴다. 글자마다 입력창의 State가 그대로이고(새로 만들어지지 않음),
/// 포커스와 키보드가 유지되는지 확인한다 (입력 보호가 "바뀜" 상태로 넘어가는 첫 글자에서 키보드가 내려가던 문제)
Future<void> expectTypingKeepsInput(
  WidgetTester tester,
  Finder field,
  String text,
) async {
  await tester.tap(field);
  await tester.pump();
  final editable = find.descendant(
    of: field,
    matching: find.byType(EditableText),
  );
  final before = tester.state<EditableTextState>(editable);
  final focus = before.widget.focusNode;
  expect(focus.hasFocus, isTrue, reason: '누르면 포커스가 와야 한다');
  var typed = '';
  for (final ch in text.characters) {
    typed += ch;
    await tester.enterText(field, typed);
    await tester.pump();
    expect(
      identical(tester.state<EditableTextState>(editable), before),
      isTrue,
      reason: '"$typed"를 쓴 뒤 입력창이 새로 만들어졌다',
    );
    expect(focus.hasFocus, isTrue, reason: '"$typed" 뒤 포커스를 잃었다');
    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: '"$typed" 뒤 키보드가 내려갔다',
    );
  }
}
