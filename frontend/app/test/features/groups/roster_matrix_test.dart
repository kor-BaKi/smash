import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/roster_states.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 조 편성표 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0 × 아래 안전 영역 0/34로 검증한다.
/// 칸마다: 오류(넘침) 없음, 표 안의 글자는 자기 칸 안에서 줄임표 없이 보인다 (가로로 스크롤되는 것은 정상),
/// 위쪽 글자(전체 N명, 범례)는 화면 폭 안, 머리글이 맨 위에 있고, 누르는 칸은 높이 44 이상이다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[
    rosterManagedScreenEntry,
    rosterPreviewScreenEntry,
  ];

  test('갤러리 상태 이름은 겹치지 않는다', () {
    for (final e in entries) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  for (final entry in entries) {
    for (final state in entry.states) {
      final animates = state.label.contains('불러오는 중');
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final inset in ScreenConditions.bottomInsets) {
            final c = ScreenConditions(
              width: width,
              textScale: scale,
              bottomInset: inset,
            );
            testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
              await pumpScreen(
                tester,
                entry,
                state,
                conditions: c,
                settle: false,
              );
              for (var i = 0; i < 6; i++) {
                await tester.pump(const Duration(milliseconds: 150));
              }
              if (!animates) await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              final table = find.byType(RosterTable);
              for (final element in find.byType(RichText).evaluate()) {
                final box = element.renderObject;
                if (box is! RenderParagraph) continue;
                final inTable = find
                    .descendant(
                      of: table,
                      matching: find.byWidget(element.widget),
                    )
                    .evaluate()
                    .isNotEmpty;
                final rect = box.localToGlobal(Offset.zero) & box.size;
                if (inTable) {
                  expect(
                    box.didExceedMaxLines,
                    isFalse,
                    reason: box.text.toPlainText(),
                  );
                  expect(
                    box.getMinIntrinsicWidth(double.infinity),
                    lessThanOrEqualTo(box.size.width + 0.5),
                    reason: '글자가 칸보다 넓어 잘린다: ${box.text.toPlainText()}',
                  );
                  final cell = element
                      .findAncestorWidgetOfExactType<Container>();
                  if (cell != null) {
                    final cellRect = tester.getRect(find.byWidget(cell).first);
                    expect(
                      rect.right,
                      lessThanOrEqualTo(cellRect.right + 0.5),
                      reason: '칸 밖으로 넘친다: ${box.text.toPlainText()}',
                    );
                  }
                } else {
                  expect(rect.left, greaterThanOrEqualTo(-0.5));
                  expect(
                    rect.right,
                    lessThanOrEqualTo(width + 0.5),
                    reason: box.text.toPlainText(),
                  );
                }
              }

              if (table.evaluate().isNotEmpty) {
                final header = tester.getRect(
                  find.byKey(RosterTable.headerKey),
                );
                final area = tester.getRect(table);
                expect(
                  header.top,
                  closeTo(area.top, 0.5),
                  reason: '머리글은 표의 맨 위에 있다',
                );
                final bottom = c.height - inset;
                expect(area.bottom, lessThanOrEqualTo(bottom + 0.5));
                for (final e
                    in find
                        .descendant(of: table, matching: find.byType(InkWell))
                        .evaluate()) {
                  final r = tester.getRect(find.byWidget(e.widget));
                  if (r.top >= area.bottom || r.bottom <= area.top) continue;
                  expect(r.height, greaterThanOrEqualTo(43.5));
                }
              }
            });
          }
        }
      }
    }
  }
}
