import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/radius.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/contrast.dart';
import '../../../support/pump.dart';
import '../../../support/screen_pump.dart';

void main() {
  setUpAll(loadPretendard);

  Widget tile({
    SmashMenuTileLayout layout = SmashMenuTileLayout.compact,
    VoidCallback? onTap,
    String? description = '부원의 조를 바꾸고 배정해요',
    String title = '부원 관리',
  }) => SmashMenuTile(
    icon: Icons.manage_accounts_outlined,
    title: title,
    description: description,
    layout: layout,
    onTap: onTap ?? () {},
  );

  BoxDecoration face(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(SmashMenuTile),
          matching: find.byType(DecoratedBox),
        ),
      )
      .where((d) => d.position == DecorationPosition.background)
      .map((d) => d.decoration as BoxDecoration)
      .where(
        (d) =>
            d.color == SmashColors.surface ||
            d.color == SmashColors.surfacePressed,
      )
      .first;

  testWidgets('흰 카드(모서리 26, 테두리 없음)이고 아이콘은 연한 주색 면 위 진한 주색이다', (tester) async {
    await tester.pumpWidget(smashHarness(tile(), width: 200));
    final card = face(tester);
    expect(card.color, SmashColors.surface);
    expect(card.border, isNull);
    expect(card.borderRadius, BorderRadius.circular(SmashRadius.lg));
    final icon = tester.widget<Icon>(
      find.byIcon(Icons.manage_accounts_outlined),
    );
    expect(icon.color, SmashColors.brandDeep);
    final box = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.byIcon(Icons.manage_accounts_outlined),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((box.decoration as BoxDecoration).color, SmashColors.brandTint);
    expect(
      contrastRatio(SmashColors.brandDeep, SmashColors.brandTint),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('이동 표시는 글자가 아니라 아이콘이고 이름과 설명 글자에 ›가 없다', (tester) async {
    await tester.pumpWidget(smashHarness(tile(), width: 200));
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.textContaining('›'), findsNothing);
  });

  for (final layout in SmashMenuTileLayout.values) {
    testWidgets('${layout.name}: 이름과 설명이 보이고 누르면 onTap이 불린다', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        smashHarness(tile(layout: layout, onTap: () => taps++), width: 320),
      );
      expect(find.text('부원 관리'), findsOneWidget);
      expect(find.text('부원의 조를 바꾸고 배정해요'), findsOneWidget);
      await tester.tap(find.byType(SmashMenuTile));
      expect(taps, 1);
    });
  }

  testWidgets('눌린 면은 #EDEDF2(surfacePressed)이고 평소에는 흰색이다', (tester) async {
    await tester.pumpWidget(smashHarness(tile(), width: 200));
    expect(face(tester).color, SmashColors.surface);
    await tester.pumpWidget(
      smashHarness(SmashForcePressed(child: tile()), width: 200),
    );
    expect(face(tester).color, SmashColors.surfacePressed);
    expect(SmashColors.surfacePressed, const Color(0xFFEDEDF2));
  });

  testWidgets('스크린리더: "이름, 설명"을 읽는 버튼이고 아이콘은 읽지 않는다', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(smashHarness(tile(), width: 200));
    final data = tester
        .getSemantics(find.bySemanticsLabel('부원 관리, 부원의 조를 바꾸고 배정해요'))
        .getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(find.bySemanticsLabel('부원 관리, 부원의 조를 바꾸고 배정해요'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('설명이 없으면 이름만 읽는다', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(smashHarness(tile(description: null), width: 200));
    expect(find.bySemanticsLabel('부원 관리'), findsOneWidget);
    handle.dispose();
  });

  for (final width in [140.0, 164.0, 320.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final layout in SmashMenuTileLayout.values) {
        testWidgets(
          '폭 $width, 글자 $scale배, ${layout.name}, 긴 글: 넘치지 않고 높이 48 이상이다',
          (tester) async {
            tester.view.physicalSize = Size(width + 40, 1600);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              smashHarness(
                SingleChildScrollView(
                  child: tile(
                    layout: layout,
                    title: '날짜별 활동과 사진을 한꺼번에 관리하는 기능',
                    description: '날짜를 골라 활동을 바꾸고 사진을 올리고 지울 수 있어요',
                  ),
                ),
                width: width,
                textScale: scale,
              ),
            );
            expect(tester.takeException(), isNull);
            final rect = tester.getRect(find.byType(SmashMenuTile));
            expect(rect.height, greaterThanOrEqualTo(48));
            expect(rect.width, closeTo(width, 0.5));
          },
        );
      }
    }
  }

  testWidgets('같은 높이로 나란히 놓으면(IntrinsicHeight, stretch) 짧은 타일도 긴 타일의 높이를 채운다', (
    tester,
  ) async {
    await tester.pumpWidget(
      smashHarness(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: tile(title: '짧음', description: '짧아요'),
              ),
              Expanded(
                child: tile(
                  title: '아주 긴 이름의 기능이 줄바꿈되어요',
                  description: '설명도 길어서 여러 줄이 돼요 정말로요',
                ),
              ),
            ],
          ),
        ),
        width: 320,
      ),
    );
    final tiles = find.byType(SmashMenuTile);
    expect(
      tester.getSize(tiles.at(0)).height,
      closeTo(tester.getSize(tiles.at(1)).height, 0.5),
    );
  });
}
