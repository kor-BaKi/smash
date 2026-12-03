import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_shell_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 운영 탭(D5)의 갤러리 상태를 기기 폭 320/360/390 × 글자 1.0/1.3/2.0 으로 검증한다 (키보드 없음).
///
/// 칸마다: 오류(넘침) 없음, 타일은 좌우 여백(16) 안이고 높이 48 이상이며 서로 겹치지 않음, 글자는 폭 안,
/// 배치 규칙(칸 폭 150 이상이고 글자 1.3배 미만이면 2열, 남는 타일은 가로 타일, 아니면 1열 가로 타일),
/// 모든 타일이 스크롤로 닿아 하단 막대 위에서 끝남, 큰 제목은 올리면 작은 상단 바 "운영"이 됨, 하단 막대는 운영 탭 선택.
void main() {
  setUpAll(loadPretendard);

  final states = adminTabScreenEntry.states;

  test('행렬이 검증하는 상태가 계획한 4가지다', () {
    expect(states.map((s) => s.label), [
      '기본 (묶음 5개, 기능 10개)',
      '묶음마다 타일 1, 2, 3, 4개 (남는 타일은 가로 타일)',
      '묶음 하나에 타일 5개 (마지막 줄이 홀수)',
      '긴 이름과 긴 설명 (큰 글자에서 줄바꿈)',
    ]);
  });

  for (final state in states) {
    for (final width in ScreenConditions.widths) {
      for (final scale in ScreenConditions.textScales) {
        final c = ScreenConditions(width: width, textScale: scale);
        testWidgets('${state.label} | $c', (tester) async {
          await pumpScreen(tester, adminTabScreenEntry, state, conditions: c);

          expect(tabTitle(tester), '운영');
          final tiles = find.byType(SmashMenuTile);
          expect(tiles, findsWidgets);

          // 배치 규칙: 칸 폭은 (폭 - 좌우 여백 32 - 간격 8) / 2
          final cell = (width - 32 - AdminMenuPage.tileGap) / 2;
          final twoColumns =
              scale < AdminMenuPage.singleColumnTextScale &&
              cell >= AdminMenuPage.twoColumnMinTileWidth;

          final nav = find.byType(SmashBottomNav);
          final scrollable = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );

          // 끝까지 스크롤하면 마지막 타일이 하단 막대 위에서 끝나고, 큰 제목은 작은 상단 바 "운영"이 된다
          // (내용이 화면보다 짧으면 스크롤되지 않고 큰 제목이 그대로다)
          final position = scrollable.position;
          final titleHeight = tester
              .getSize(find.byType(SmashLargeTitle))
              .height;
          // 목록은 필요할 때 만들어져서 끝 위치가 스크롤하면서 늘어난다: 더 늘지 않을 때까지 끝으로 간다
          for (var i = 0; i < 6; i++) {
            position.jumpTo(position.maxScrollExtent);
            await tester.pumpAndSettle();
          }
          final lastTile = tiles.evaluate().last.widget as SmashMenuTile;
          final lastRect = tester.getRect(find.byWidget(lastTile));
          expect(
            lastRect.bottom,
            lessThanOrEqualTo(tester.getRect(nav).top + 0.5),
            reason: '마지막 타일 ${lastTile.title}',
          );
          if (position.maxScrollExtent > 0) {
            expect(
              lastRect.bottom,
              greaterThan(tester.getRect(nav).top - 40),
              reason: '끝까지 닿았다',
            );
          }
          final bar = find.byKey(SmashLargeTitlePage.barKey);
          final small = tester.widget<AnimatedOpacity>(
            find.descendant(of: bar, matching: find.byType(AnimatedOpacity)),
          );
          // 큰 제목은 올라간 만큼이 제목 높이에서 아래 여백(8)을 뺀 값 이상일 때만 접힌다 (조금만 스크롤되면 그대로다)
          final threshold = titleHeight - SmashLargeTitle.padding.bottom;
          expect(
            small.opacity,
            position.pixels >= threshold ? 1 : 0,
            reason: '올라간 ${position.pixels}, 제목 높이 $titleHeight',
          );
          position.jumpTo(0);
          await tester.pumpAndSettle();

          // 배치는 타일이 모두 만들어지도록 화면을 아주 길게 늘려서 본다
          tester.view.physicalSize = Size(width, 6000);
          await tester.pumpAndSettle();
          final all = [
            for (final e in tiles.evaluate()) e.widget as SmashMenuTile,
          ];
          final rects = [for (final t in all) tester.getRect(find.byWidget(t))];
          for (var i = 0; i < all.length; i++) {
            final t = all[i];
            final rect = rects[i];
            expect(rect.height, greaterThanOrEqualTo(48), reason: t.title);
            expect(rect.left, greaterThanOrEqualTo(15.5), reason: t.title);
            expect(
              rect.right,
              lessThanOrEqualTo(width - 15.5),
              reason: t.title,
            );
            if (!twoColumns) {
              expect(
                t.layout,
                SmashMenuTileLayout.wide,
                reason: '${t.title}: 1열',
              );
              expect(rect.width, closeTo(width - 32, 0.5), reason: t.title);
            } else if (t.layout == SmashMenuTileLayout.wide) {
              expect(
                rect.width,
                closeTo(width - 32, 0.5),
                reason: '${t.title}: 가로 타일은 한 줄을 다 쓴다',
              );
            } else {
              final mates = [
                for (var j = 0; j < all.length; j++)
                  if (j != i && (rects[j].top - rect.top).abs() < 0.5) rects[j],
              ];
              expect(mates.length, 1, reason: '${t.title}: 같은 줄에 짝이 하나');
              expect(
                (mates.first.height - rect.height).abs(),
                lessThan(0.5),
                reason: '${t.title}: 같은 높이',
              );
            }
            for (var j = i + 1; j < all.length; j++) {
              expect(
                rect.overlaps(rects[j]),
                isFalse,
                reason: '${t.title}와 ${all[j].title}가 겹친다',
              );
            }
          }

          // 새 디자인 글자는 폭 안에 있다
          for (final element in find.byType(SmashLabel).evaluate()) {
            final box = element.renderObject;
            if (box is! RenderParagraph) continue;
            final left = box.localToGlobal(Offset.zero).dx;
            expect(
              left,
              greaterThanOrEqualTo(-0.5),
              reason: box.text.toPlainText(),
            );
            expect(
              left + box.size.width,
              lessThanOrEqualTo(width + 0.5),
              reason: box.text.toPlainText(),
            );
          }

          // 하단 막대: 운영 탭이 선택되어 있고 선택 알약은 연한 주색(남보라)이다
          final pill = tester.widget<DecoratedBox>(
            find.byKey(SmashBottomNav.highlightKey),
          );
          expect(
            (pill.decoration as BoxDecoration).color,
            SmashColors.brandTint,
          );
          expect(tester.widget<SmashBottomNav>(nav).selectedIndex, 2);

          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
