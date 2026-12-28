import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/activity_admin_states.dart';
import 'package:app/dev/screens/screen_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/chip_row_checks.dart';
import '../../support/screen_pump.dart';

/// 날짜별 활동 관리, 활동 사진, 사진 크게 보기, 출석 현황 갤러리의 모든 상태를 폭 320/360/390 × 글자 1.0/2.0으로 검증한다
/// (입력칸이 없는 화면이라 키보드는 올라오지 않는다).
/// 칸마다: 오류(넘침) 없음, 글자는 폭 안, 누르는 것은 높이 44 이상이고 폭 안, 시트는 화면 안에 있다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final entries = <ScreenEntry>[
    activityDayScreenEntry,
    activityPhotosScreenEntry,
    activityPhotoViewerScreenEntry,
    attendanceScreenEntry,
  ];

  test('갤러리 상태 이름은 겹치지 않는다', () {
    for (final e in entries) {
      final labels = e.states.map((s) => s.label);
      expect(labels.toSet().length, labels.length, reason: e.name);
    }
  });

  for (final entry in entries) {
    for (final state in entry.states) {
      final withPhotos =
          entry != activityDayScreenEntry &&
          entry != attendanceScreenEntry &&
          !state.label.contains('사진 없음') &&
          !state.label.contains('불러오기 실패');
      // 사진 칸은 사진을 받는 동안 자리 표시 애니메이션이 계속 돈다
      final animates =
          withPhotos ||
          state.label.contains('불러오는 중') ||
          state.label.contains('올리는 중') ||
          state.label.contains('처리 중');
      final overlay =
          state.label.contains('확인 시트') || state.label.contains('참여 현황 시트');
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          final c = ScreenConditions(width: width, textScale: scale);
          testWidgets('${entry.name} | ${state.label} | $c', (tester) async {
            // 가짜 사진을 미리 만들어 둔다 (그림 만들기는 실제 비동기가 필요하다)
            await tester.runAsync(() async {
              for (var i = 1; i <= 7; i++) {
                await galleryPhotoBytes(
                  'https://example.test/files/photos/$i.jpg',
                );
              }
            });
            await pumpScreen(
              tester,
              entry,
              state,
              conditions: c,
              settle: false,
            );
            for (var i = 0; i < 8; i++) {
              await tester.pump(const Duration(milliseconds: 150));
            }
            if (!animates) await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            for (final element in find.byType(RichText).evaluate()) {
              final box = element.renderObject;
              if (box is! RenderParagraph || inChipRow(element)) continue;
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

            for (final e in find.byType(SmashPressable).evaluate()) {
              final rect = tester.getRect(find.byWidget(e.widget));
              // 호차 안의 사람 칩은 44, 나머지는 48 이상이다
              expect(rect.height, greaterThanOrEqualTo(43.5));
              if (inChipRow(e)) continue;
              expect(rect.left, greaterThanOrEqualTo(-0.5));
              expect(rect.right, lessThanOrEqualTo(width + 0.5));
            }

            if (overlay && find.byType(SmashSheetFrame).evaluate().isNotEmpty) {
              final surface = tester.getRect(
                find
                    .descendant(
                      of: find.byType(SmashSheetFrame),
                      matching: find.byType(Material),
                    )
                    .first,
              );
              expect(surface.left, greaterThanOrEqualTo(-0.5));
              expect(surface.right, lessThanOrEqualTo(width + 0.5));
              expect(surface.bottom, lessThanOrEqualTo(c.height + 0.5));
            }
          });
        }
      }
    }
  }
}
