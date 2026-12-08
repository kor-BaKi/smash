import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:app/features/home/page/travel_sheet.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 이동 방법 시트: 값(TOGETHER, ALONE)과 호출은 예전과 같고, 고르는 동안 열려 있으며, "나중에 정할게요"로 닫을 수 있다.
void main() {
  setUpAll(loadPretendard);

  late FakeActivityNotifier fake;

  Future<void> open(
    WidgetTester tester, {
    String? current,
    FakeActivityNotifier? notifier,
    double width = 360,
    double scale = 1.0,
  }) async {
    fake =
        notifier ??
        FakeActivityNotifier(
          activities: [galleryActivity(response: 'REGULAR', travel: current)],
        );
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [activityProvider.overrideWith((r) => fake)],
        child: MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showTravelTypeSheet(context, activityId: 1),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  Finder sheet() => find.byType(SmashSheetFrame);

  testWidgets('문구: 제목, 안내, 알약 버튼 둘과 한 줄 설명, 나중에 정할게요 (해요체)', (tester) async {
    await open(tester);
    expect(text('이동 방법을 골라 주세요'), findsOneWidget);
    expect(text('정문에서 함께 이동할까요?'), findsOneWidget);
    expect(find.widgetWithText(SmashButton, '같이 가요'), findsOneWidget);
    expect(find.widgetWithText(SmashButton, '따로 가요'), findsOneWidget);
    expect(text('정문에서 함께 이동해요'), findsOneWidget);
    expect(text('각자 이동해요'), findsOneWidget);
    expect(find.widgetWithText(SmashButton, '나중에 정할게요'), findsOneWidget);
    expect(text('같이 가겠습니다'), findsNothing, reason: '옛 말투는 없다');
  });

  testWidgets('선택 전: 체크 아이콘과 "지금 정한 방법" 문구가 없다', (tester) async {
    await open(tester);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(find.textContaining('지금 정한 방법'), findsNothing);
  });

  testWidgets('이미 정한 값은 체크 아이콘, 문구, 주색 버튼으로 표시된다 (다른 값은 보조 버튼)', (
    tester,
  ) async {
    await open(tester, current: 'ALONE');
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(text('각자 이동해요 · 지금 정한 방법이에요'), findsOneWidget);
    expect(text('정문에서 함께 이동해요'), findsOneWidget);
    SmashButton button(String label) =>
        tester.widget<SmashButton>(find.widgetWithText(SmashButton, label));
    expect(button('따로 가요').variant, SmashButtonVariant.primary);
    expect(button('같이 가요').variant, SmashButtonVariant.secondary);
  });

  testWidgets('스크린리더는 정한 값을 "지금 정한 방법"으로 읽는다', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, current: 'TOGETHER');
    expect(find.bySemanticsLabel('같이 가요, 지금 정한 방법'), findsOneWidget);
    expect(find.bySemanticsLabel('따로 가요'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('같이 가요 → TOGETHER를 보내고 닫힌다', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, [(1, 'TOGETHER')]);
    expect(sheet(), findsNothing);
  });

  testWidgets('따로 가요 → ALONE을 보내고 닫힌다', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(SmashButton, '따로 가요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, [(1, 'ALONE')]);
    expect(sheet(), findsNothing);
  });

  testWidgets('바깥을 눌러도, 아래로 끌어도 닫히지 않는다', (tester) async {
    await open(tester);
    await tester.tapAt(const Offset(180, 20));
    await tester.pumpAndSettle();
    expect(sheet(), findsOneWidget);
    await tester.drag(sheet(), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(sheet(), findsOneWidget);
    expect(fake.travelCalls, isEmpty);
  });

  testWidgets('"나중에 정할게요"는 서버를 부르지 않고 닫는다 (정하지 않은 상태 그대로)', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(SmashButton, '나중에 정할게요'));
    await tester.pumpAndSettle();
    expect(sheet(), findsNothing);
    expect(fake.travelCalls, isEmpty);
    expect(
      fake.state.activities.single.myParticipation!.travelType,
      isNull,
      reason: '이동 방법은 비어 있다 (카드의 "정하기"로 다시 열 수 있다)',
    );
  });

  testWidgets('서버에 보내는 동안 눌린 버튼에 처리 중 표시가 뜨고 다른 버튼과 나중에는 잠기며 닫히지 않는다', (
    tester,
  ) async {
    final done = Completer<ActivityFailure?>();
    await open(
      tester,
      notifier: FakeActivityNotifier(
        activities: [galleryActivity(response: 'REGULAR')],
        onTravel: (self, id, value) => done.future,
      ),
    );
    await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    SmashButton button(String label) =>
        tester.widget<SmashButton>(find.widgetWithText(SmashButton, label));
    expect(button('따로 가요').onPressed, isNull);
    expect(button('나중에 정할게요').onPressed, isNull);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(sheet(), findsOneWidget, reason: '보내는 동안은 닫히지 않는다');
    expect(fake.travelCalls.length, 1);

    done.complete(null);
    await tester.pumpAndSettle();
    expect(sheet(), findsNothing);
  });

  testWidgets('실패하면 시트가 남고 시트 안에 알리며 다시 고르거나 나중에 정할 수 있다', (tester) async {
    var attempt = 0;
    await open(
      tester,
      notifier: FakeActivityNotifier(
        activities: [galleryActivity(response: 'REGULAR')],
        onTravel: (self, id, value) async {
          attempt++;
          return attempt == 1
              ? const ActivityFailure(
                  code: 'NOT_PARTICIPATED',
                  message: '먼저 참여를 응답해 주세요.',
                  reload: true,
                )
              : null;
        },
      ),
    );
    await tester.tap(find.widgetWithText(SmashButton, '같이 가요'));
    await tester.pumpAndSettle();
    expect(text('먼저 참여를 응답해 주세요.'), findsOneWidget);
    expect(sheet(), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.widgetWithText(SmashButton, '따로 가요'));
    await tester.pumpAndSettle();
    expect(fake.travelCalls, [(1, 'TOGETHER'), (1, 'ALONE')]);
    expect(sheet(), findsNothing);
  });

  group('폭과 글자 크기', () {
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('폭 $width 글자 $scale배: 넘치지 않고 버튼은 높이 48 이상이다', (
          tester,
        ) async {
          await open(tester, current: 'TOGETHER', width: width, scale: scale);
          expect(tester.takeException(), isNull);
          for (final e in find.byType(SmashButton).evaluate()) {
            await tester.ensureVisible(find.byWidget(e.widget));
            await tester.pump();
            final rect = tester.getRect(find.byWidget(e.widget));
            expect(rect.height, greaterThanOrEqualTo(48));
            expect(rect.right, lessThanOrEqualTo(width + 0.5));
          }
        });
      }
    }
  });
}
