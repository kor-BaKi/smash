import 'package:app/core/design/components/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/chip_row_checks.dart';
import '../../../support/fonts.dart';
import '../../../support/pump.dart';

/// 가로 한 줄 칩: 고른 칩으로 스스로 스크롤, 옆에 더 있다는 표시, 큰 글자, 스크린리더
void main() {
  setUpAll(loadAppFonts);

  final names = [
    for (final d in ['월', '화', '수', '목', '금'])
      for (final t in ['1-3시', '3-5시']) '$d $t',
  ];

  Future<void> show(
    WidgetTester tester,
    int selected, {
    List<String>? labels,
    ValueChanged<int>? onChanged,
    double width = 320,
    double scale = 1.0,
    ScrollController? outer,
  }) async {
    tester.view.physicalSize = Size(width, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      smashHarness(
        Scaffold(
          body: ListView(
            controller: outer,
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 300),
              SmashChipRow<int>(
                semanticLabel: '조 고르기',
                selected: selected,
                onChanged: onChanged ?? (_) {},
                options: [
                  for (final (i, l) in (labels ?? names).indexed)
                    SmashChipOption(value: i, label: l),
                ],
              ),
              const SizedBox(height: 900),
            ],
          ),
        ),
        width: width,
        textScale: scale,
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 360.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final selected in [0, 5, 9]) {
        testWidgets(
          '폭 $width, 글자 $scale배, ${selected + 1}번째: 고른 칩이 보이고 글자가 한 줄이다',
          (tester) async {
            await show(tester, selected, width: width, scale: scale);
            expect(tester.takeException(), isNull);
            expect(expectChipRowsFit(tester, width), 1);
          },
        );
      }
    }
  }

  testWidgets('가운데 조를 고르면 줄 가운데에 오고 양쪽에 더 있다는 화살표가 있다', (tester) async {
    await show(tester, 5);
    final chip = tester.getRect(find.widgetWithText(SmashChip, names[5]));
    expect(chip.center.dx, closeTo(160, 6));
    expect(find.byKey(SmashChipRow.moreBeforeKey), findsOneWidget);
    expect(find.byKey(SmashChipRow.moreAfterKey), findsOneWidget);
  });

  testWidgets('다 들어가면 화살표가 없다', (tester) async {
    await show(tester, 0, labels: names.take(2).toList());
    expect(find.byKey(SmashChipRow.moreBeforeKey), findsNothing);
    expect(find.byKey(SmashChipRow.moreAfterKey), findsNothing);
  });

  testWidgets('고른 것이 밖에서 바뀌면 그 칩으로 스크롤하고, 바깥 세로 목록은 움직이지 않는다', (tester) async {
    final outer = ScrollController();
    addTearDown(outer.dispose);
    await show(tester, 0, outer: outer);
    outer.jumpTo(120);
    await tester.pump();
    await show(tester, 9, outer: outer);
    expectChipRowsFit(tester, 320);
    expect(outer.offset, 120);
  });

  testWidgets('목록이 늦게 와도 고른 칩으로 간다', (tester) async {
    await show(tester, 9, labels: names.take(2).toList());
    await show(tester, 9);
    expectChipRowsFit(tester, 320);
  });

  testWidgets('밀어서 마지막 칩을 누르면 그 값이 나오고, 고른 칩을 다시 누르면 아무 일도 없다', (tester) async {
    final picked = <int>[];
    await show(tester, 0, onChanged: picked.add);
    await tester.tap(find.text(names[0]));
    expect(picked, isEmpty);
    await tester.drag(find.byType(SmashChip).first, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text(names[9]));
    expect(picked, [9]);
  });

  testWidgets('스크린리더: 무엇을 고르는지, 선택 여부, 몇 번째인지 읽고 화살표는 읽지 않는다', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, 1);
    expect(find.bySemanticsLabel('조 고르기'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(names[1])),
      isSemantics(
        label: names[1],
        hint: '10개 중 2번째',
        isSelected: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('아주 긴 이름은 칩이 줄 폭 안에서 줄바꿈된다', (tester) async {
    await show(tester, 0, labels: ['이름이 아주아주 길어서 한 줄에 들어가지 않는 조', '짧은 조']);
    final chip = tester.getRect(find.byType(SmashChip).first);
    expect(chip.right, lessThanOrEqualTo(320));
    expect(chip.height, greaterThan(48));
    expect(tester.takeException(), isNull);
  });
}
