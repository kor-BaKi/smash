import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/members_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/screen_pump.dart';

/// 스크린리더: 글자 옆의 단추가 글자와 한 덩어리로 합쳐져 사라지지 않는다. 누르는 카드는 이름 없는 단추가 되지 않는다
void main() {
  setUpAll(loadPretendard);

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Semantics(
          container: true,
          child: Column(children: [const Text('옆 글자'), child]),
        ),
      ),
    ),
  );

  for (final (name, widget, label) in [
    ('단추', SmashButton(label: '복사', onPressed: () {}), '복사'),
    (
      '작은 단추',
      SmashButton(
        label: '복사',
        size: SmashButtonSize.medium,
        expanded: false,
        onPressed: () {},
      ),
      '복사',
    ),
    ('꺼진 단추', const SmashButton(label: '복사', onPressed: null), '복사'),
    (
      '아이콘 단추',
      SmashIconButton(
        icon: Icons.copy,
        semanticLabel: '계좌번호 복사',
        onPressed: () {},
      ),
      '계좌번호 복사',
    ),
    (
      '칩',
      SmashChip(label: '월 1-3시', selected: true, onPressed: () {}),
      '월 1-3시',
    ),
  ]) {
    testWidgets('$name: 옆 글자와 따로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await show(tester, widget);
      expect(find.bySemanticsLabel('옆 글자'), findsOneWidget);
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node.label, label);
      expect(node.flagsCollection.isButton, isTrue);
      handle.dispose();
    });
  }

  testWidgets('누르는 카드: 안의 글자가 따로 묶여 있어도 단추 하나로 읽힌다', (tester) async {
    final handle = tester.ensureSemantics();
    await show(
      tester,
      SmashPanel(
        onTap: () {},
        child: Semantics(container: true, child: const Text('강하준')),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('강하준')),
      isSemantics(label: '강하준', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('부원 관리의 검색 안내 글자는 폭 320, 글자 2.0배에서도 잘리지 않는다', (tester) async {
    await pumpScreen(
      tester,
      membersScreenEntry,
      membersScreenEntry.states.first,
      conditions: const ScreenConditions(width: 320, textScale: 2.0),
    );
    final hint = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('예: 김서연, 2026'),
        matching: find.byType(RichText),
      ),
    );
    expect(hint.didExceedMaxLines, isFalse);
  });
}
