import 'package:app/core/design/components/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 키보드가 오르내려도 [SmashScaffold]의 본문은 새로 만들어지지 않는다
void main() {
  for (final floating in [true, false]) {
    for (final bar in [true, false]) {
      for (final appBar in [true, false]) {
        testWidgets('막대 $bar, 떠 있음 $floating, 앱바 $appBar', (tester) async {
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              home: SmashScaffold(
                appBar: appBar ? const SmashAppBar(title: '제목') : null,
                floatingBottom: floating,
                bottom: bar ? const SizedBox(height: 60) : null,
                body: const TextField(autofocus: true),
              ),
            ),
          );
          await tester.pump();
          await tester.enterText(find.byType(TextField), '입력');
          final input = tester.state<EditableTextState>(
            find.byType(EditableText),
          );
          for (final height in [900.0, 0.0, 900.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: height);
            await tester.pumpAndSettle();
            expect(tester.state(find.byType(EditableText)), same(input));
            expect(input.widget.focusNode.hasFocus, isTrue);
            expect(find.text('입력'), findsOneWidget);
          }
        });
      }
    }
  }
}
