import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fonts.dart';

/// 입력 보호가 입력창을 새로 만들지 않는다: 첫 글자를 쓰면 "입력이 바뀜" 상태로 바뀌는데(iOS는 가장자리 밀기 영역이 붙는다),
/// 그때 입력창의 State가 그대로이고 포커스와 키보드가 유지되어야 한다 (iOS 실기기에서 첫 글자에 키보드가 내려가던 문제)
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('$platform: 한 글자씩 입력해도 입력창 State와 포커스, 키보드가 그대로이다', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: SmashTheme.light().copyWith(platform: platform),
          home: SmashLeaveGuard(
            isDirty: () => controller.text.isNotEmpty,
            changes: controller,
            child: Scaffold(body: TextField(controller: controller)),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      final before = tester.state<EditableTextState>(find.byType(EditableText));
      final focus = before.widget.focusNode;
      expect(focus.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      var text = '';
      for (final ch in '질문입력'.characters) {
        text += ch;
        await tester.enterText(find.byType(TextField), text);
        await tester.pump();
        final now = tester.state<EditableTextState>(find.byType(EditableText));
        expect(
          identical(now, before),
          isTrue,
          reason: '"$text"를 쓴 뒤 입력창이 새로 만들어졌다',
        );
        expect(focus.hasFocus, isTrue, reason: '"$text" 뒤 포커스를 잃었다');
        expect(tester.testTextInput.isVisible, isTrue);
      }

      // 지우면 다시 "바뀌지 않음"으로 돌아간다. 이때도 그대로여야 한다
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(
        identical(
          tester.state<EditableTextState>(find.byType(EditableText)),
          before,
        ),
        isTrue,
      );
      expect(focus.hasFocus, isTrue);
    });
  }
}
