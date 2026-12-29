import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/screen_pump.dart';

/// 갤러리에 있는 모든 시트의 내용이 제목과 같은 선(좌우 16)에 있는지 본다.
/// 줄 전체가 눌리는 목록([SmashListRow])만 시트의 양 끝까지 닿고, 그 안의 글자는 같은 선에 있다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  const width = 390.0;
  const line = (16.0, width - 16.0);
  var sheets = 0;

  for (final entry in screenGalleryEntries) {
    testWidgets('${entry.name}: 시트의 내용이 제목과 같은 선에 있다', (tester) async {
      for (final state in entry.states) {
        await pumpScreen(
          tester,
          entry,
          state,
          settle: false,
          conditions: const ScreenConditions(width: width),
        );
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        for (final frame in find.byType(SmashSheetFrame).evaluate()) {
          if (ModalRoute.of(frame)?.isCurrent == false) continue;
          sheets++;
          final inside = find.descendant(
            of: find.byWidget(frame.widget),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text ||
                  // 글자 폭만큼만 차지하는 단추(다시 시도 등)는 가운데나 안내 안에 놓인다
                  w is SmashButton && w.expanded ||
                  w is SmashTextField ||
                  w is SmashInlineNotice ||
                  w is SmashPanel ||
                  w is SmashListRow,
            ),
          );
          var first = true;
          for (final element in inside.evaluate()) {
            // 옆으로 미는 칩 줄은 화면 밖까지 이어진다
            if (element.findAncestorWidgetOfExactType<SmashChipRow<int>>() !=
                null) {
              continue;
            }
            final box = element.renderObject! as RenderBox;
            final left = box.localToGlobal(Offset.zero).dx;
            final edges = (left, left + box.size.width);
            final why = '${state.label}: ${element.widget}';
            switch (element.widget) {
              case Text():
                if (first) expect(left, line.$1, reason: '제목 $why');
                first = false;
                expect(left, greaterThanOrEqualTo(line.$1), reason: why);
              case SmashListRow():
                expect(edges, (0.0, width), reason: why);
              default:
                expect(edges, line, reason: why);
            }
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      tester.takeException();
    });
  }

  tearDownAll(() => expect(sheets, greaterThan(150), reason: '시트를 실제로 보았다'));
}
