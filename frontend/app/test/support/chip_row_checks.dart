import 'package:app/core/design/components/components.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 옆으로 미는 칩 줄([SmashChipRow]) 안의 것인가: 화면 밖으로 이어지는 것이 정상이라 화면 폭 검사에서 뺀다
bool inChipRow(Element element) {
  var found = false;
  element.visitAncestorElements((e) {
    found = e.widget is SmashChipRow;
    return !found;
  });
  return found;
}

/// 화면에 있는 칩 줄마다: 줄이 화면 폭 안이고, 짧은 칩 글자가 한 줄이며 잘리지 않고, 고른 칩이 줄 안에 온전히 보이고,
/// 더 있는 쪽에만 화살표가 있다. 검사한 줄 수를 돌려준다
int expectChipRowsFit(WidgetTester tester, double width) {
  final rows = find.byWidgetPredicate((w) => w is SmashChipRow);
  for (final element in rows.evaluate()) {
    final row = find.byWidget(element.widget);
    final rect = tester.getRect(row);
    expect(rect.left, greaterThanOrEqualTo(-0.5));
    expect(rect.right, lessThanOrEqualTo(width + 0.5));

    Finder inRow(Finder f) => find.descendant(of: row, matching: f);
    for (final e in inRow(find.byType(RichText)).evaluate()) {
      final box = e.renderObject! as RenderParagraph;
      // 아이콘 글리프는 뺀다
      if (box.text.toPlainText().trim().length < 2) continue;
      final text = box.text.toPlainText().replaceAll('\u2060', '');
      // "금 1-3시"처럼 짧은 이름은 한 줄이고, 긴 이름은 낱말 사이에서만 줄바꿈된다
      expect(
        text.length <= 6
            ? box.getMaxIntrinsicWidth(double.infinity)
            : box.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(box.size.width + 0.5),
        reason: '칩 글자가 두 줄이 되거나 잘린다: $text',
      );
      expect(box.didExceedMaxLines, isFalse);
    }

    final selected = inRow(
      find.byWidgetPredicate((w) => w is SmashChip && w.selected),
    );
    expect(selected, findsOneWidget);
    final chip = tester.getRect(selected);
    expect(chip.left, greaterThanOrEqualTo(rect.left - 0.5));
    expect(chip.right, lessThanOrEqualTo(rect.right + 0.5));

    final position = tester
        .state<ScrollableState>(inRow(find.byType(Scrollable)))
        .position;
    expect(
      inRow(find.byKey(SmashChipRow.moreBeforeKey)),
      position.extentBefore > 1 ? findsOneWidget : findsNothing,
    );
    expect(
      inRow(find.byKey(SmashChipRow.moreAfterKey)),
      position.extentAfter > 1 ? findsOneWidget : findsNothing,
    );
  }
  return rows.evaluate().length;
}
