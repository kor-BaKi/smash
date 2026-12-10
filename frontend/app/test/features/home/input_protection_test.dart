import 'dart:async';
import 'dart:io';

import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_schedule.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/schedule_calendar_view.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/participation_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 입력 중 보호를 적용한 화면(투표 만들기, 행사 추가 시트): 입력이 없으면 바로 나가고, 있으면 확인(계속 작성하기, 나가기),
/// 등록에 성공하면 확인 없이 닫히고, 등록 중에는 나갈 수 없다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final admin = galleryAdminWithGroup;
  late FakePollNotifier polls;
  late FakeCalendarEventsNotifier events;

  // ---------------------------------------------------------------- 투표 만들기

  Future<void> openCreate(
    WidgetTester tester, {
    PollCreatePreset? preset,
    Size size = const Size(390, 1600),
    double scale = 1.0,
    void Function(FakePollNotifier)? tweak,
  }) async {
    polls = FakePollNotifier();
    tweak?.call(polls);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(initial: AuthState(user: admin)),
          ),
          pollProvider.overrideWith((r) => polls),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => PollCreatePage(preset: preset),
                    ),
                  ),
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

  Finder createPage() => find.byType(PollCreatePage);
  Finder confirm() => find.byType(SmashDialog);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Future<void> typeTitle(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
  }

  Future<void> systemBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  group('투표 만들기', () {
    testWidgets('입력이 없으면 상단 뒤로 가기도, 시스템 뒤로 가기도 확인 없이 나간다', (tester) async {
      await openCreate(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(createPage(), findsNothing);
      expect(confirm(), findsNothing);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(createPage(), findsNothing);
      expect(confirm(), findsNothing);
    });

    for (final (label, edit) in <(String, Future<void> Function(WidgetTester))>[
      ('제목 한 글자', (t) async => typeTitle(t, '가')),
      (
        '설명',
        (t) async {
          await t.enterText(find.byType(TextField).at(1), '설명');
          await t.pump();
        },
      ),
      (
        '선택지 글자',
        (t) async {
          await t.enterText(find.byType(TextField).at(2), '토요일');
          await t.pump();
        },
      ),
      (
        '선택지 추가',
        (t) async {
          await t.tap(button('선택지 추가'));
          await t.pump();
        },
      ),
      (
        '익명 투표 켜기',
        (t) async {
          await t.tap(find.byType(SmashSwitchRow).at(0));
          await t.pump();
        },
      ),
      (
        '마감 시간 설정 켜기',
        (t) async {
          await t.tap(find.byType(SmashSwitchRow).at(1));
          await t.pump();
        },
      ),
      (
        '알림 끄기',
        (t) async {
          await t.tap(find.byType(SmashSwitchRow).at(2));
          await t.pump();
        },
      ),
    ]) {
      testWidgets('바뀐 곳이 "$label"만이어도 뒤로 가기에 확인이 뜬다', (tester) async {
        await openCreate(tester);
        await edit(tester);
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();
        expect(confirm(), findsOneWidget);
        expect(createPage(), findsOneWidget);
      });
    }

    testWidgets('쓰다가 모두 지우면(또는 스위치를 되돌리면) 확인 없이 나간다', (tester) async {
      await openCreate(tester);
      await typeTitle(tester, '가나');
      await typeTitle(tester, '');
      await tester.tap(find.byType(SmashSwitchRow).at(0));
      await tester.pump();
      await tester.tap(find.byType(SmashSwitchRow).at(0));
      await tester.pump();
      await systemBack(tester);
      expect(createPage(), findsNothing);
      expect(confirm(), findsNothing);
    });

    testWidgets('확인 문구: 나갈까요? 작성 중인 내용이 사라져요. (나가기, 계속 작성하기)', (tester) async {
      await openCreate(tester);
      await typeTitle(tester, '가');
      await systemBack(tester);
      expect(find.text('나갈까요?'), findsOneWidget);
      expect(find.text('작성 중인 내용이 사라져요.'), findsOneWidget);
      expect(button('나가기'), findsOneWidget);
      expect(button('계속 작성하기'), findsOneWidget);
    });

    testWidgets('"계속 작성하기": 화면과 입력이 그대로이고 서버를 부르지 않는다', (tester) async {
      await openCreate(tester);
      await typeTitle(tester, 'MT 날짜');
      await tester.tap(find.byType(SmashSwitchRow).at(0));
      await tester.pump();
      await systemBack(tester);
      await tester.tap(button('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(createPage(), findsOneWidget);
      expect(find.text('MT 날짜'), findsOneWidget);
      expect(
        tester.widget<SmashSwitchRow>(find.byType(SmashSwitchRow).at(0)).value,
        isTrue,
      );
      expect(polls.createCalls, isEmpty);
    });

    testWidgets('"나가기": 나가고 서버를 부르지 않는다', (tester) async {
      await openCreate(tester);
      await typeTitle(tester, 'MT 날짜');
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(button('나가기'));
      await tester.pumpAndSettle();
      expect(createPage(), findsNothing);
      expect(confirm(), findsNothing);
      expect(polls.createCalls, isEmpty);
    });

    testWidgets('등록에 성공하면 입력이 있어도 확인 없이 닫힌다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
      );
      await tester.tap(button('등록'));
      await tester.pumpAndSettle();
      expect(createPage(), findsNothing);
      expect(confirm(), findsNothing);
      expect(polls.createCalls, hasLength(1));
    });

    testWidgets('등록에 실패하면 화면이 남고 입력이 있으니 나가려 할 때 확인이 뜬다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
        tweak: (p) => p.onCreate = (self) async => false,
      );
      await tester.tap(button('등록'));
      await tester.pumpAndSettle();
      expect(createPage(), findsOneWidget);
      await systemBack(tester);
      expect(confirm(), findsOneWidget);
    });

    testWidgets('등록하는 중에는 나갈 수 없고 안내만 보인다 (확인도 뜨지 않는다)', (tester) async {
      final gate = Completer<bool>();
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
        tweak: (p) => p.onCreate = (self) {
          self.setState(self.state.copyWith(isSubmitting: true));
          return gate.future;
        },
      );
      await tester.tap(button('등록'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      await systemBackNoSettle(tester);
      expect(createPage(), findsOneWidget);
      expect(confirm(), findsNothing);
      expect(find.text('투표를 등록하는 중이에요. 잠시만 기다려 주세요.'), findsWidgets);
      gate.complete(true);
      await tester.pumpAndSettle();
    });

    testWidgets('키보드: 입력 중(포커스) 나가려 하면 키보드를 내리고 확인을 띄우며, 계속 작성하면 포커스가 돌아온다', (
      tester,
    ) async {
      await openCreate(tester);
      await tester.showKeyboard(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, '안녕');
      await tester.pump();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText).first,
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      await systemBack(tester);
      expect(confirm(), findsOneWidget);
      expect(editable.widget.focusNode.hasFocus, isFalse);
      await tester.tap(button('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(editable.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('iOS: 입력이 바뀐 동안 가장자리 밀기에 확인이 뜨고, 나가기로 나간다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await openCreate(tester);
      await typeTitle(tester, '안녕');
      await tester.dragFrom(const Offset(3, 400), const Offset(220, 0));
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      await tester.tap(button('나가기'));
      await tester.pumpAndSettle();
      expect(createPage(), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('스크린리더: 확인창이 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await openCreate(tester);
      await typeTitle(tester, '안녕');
      await systemBack(tester);
      expect(find.bySemanticsLabel('나갈까요?'), findsWidgets);
      expect(find.bySemanticsLabel('나가기'), findsOneWidget);
      expect(find.bySemanticsLabel('계속 작성하기'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('갤러리 미리 값: 입력이 있는 채 열자마자 확인이 뜬다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(
          title: 'MT',
          options: ['가', '나'],
          askLeaveOnOpen: true,
        ),
      );
      expect(confirm(), findsOneWidget);
    });

    testWidgets('폭 320, 글자 2.0에서 확인창이 넘치지 않는다', (tester) async {
      await openCreate(
        tester,
        size: const Size(320, 568),
        scale: 2.0,
        preset: const PollCreatePreset(
          title: 'MT',
          options: ['가', '나'],
          askLeaveOnOpen: true,
        ),
      );
      expect(confirm(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('소스: 투표 만들기는 보호 컴포넌트를 쓰고, 성공 뒤에는 pop()으로 닫는다', () {
      final source = File(
        'lib/features/home/page/poll_create_page.dart',
      ).readAsStringSync();
      expect(source.contains('SmashLeaveGuard('), isTrue);
      expect(source.contains('Navigator.of(context).pop();'), isTrue);
    });
  });

  // ---------------------------------------------------------------- 행사 추가 시트

  Future<void> openEventSheet(
    WidgetTester tester, {
    Size size = const Size(390, 1400),
    double scale = 1.0,
    bool createResult = true,
    Completer<bool>? gate,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(initial: AuthState(user: admin)),
          ),
          scheduleClockProvider.overrideWithValue(() => DateTime(2026, 12, 9)),
          participationProvider.overrideWith(
            (r) => FakeParticipationNotifier(
              monthBuilder: (m) => ParticipationMonth(
                items: const [],
                summary: MonthSummary(
                  year: m.year,
                  month: m.month,
                  guaranteedCount: 4,
                  participatedCount: 0,
                ),
              ),
            ),
          ),
          calendarEventsProvider.overrideWith(
            (r) => events = FakeCalendarEventsNotifier(
              monthBuilder: (_) => const [],
              createResult: createResult,
            ),
          ),
          pollProvider.overrideWith((r) => FakePollNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const Scaffold(body: ScheduleCalendarView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(SmashButton, '12월 9일에 행사 추가'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
    await tester.pumpAndSettle();
  }

  Finder sheet() => find.byType(SmashSheetFrame);

  group('행사 추가 시트', () {
    testWidgets('입력이 없으면 취소와 시스템 뒤로 가기가 확인 없이 닫는다', (tester) async {
      await openEventSheet(tester);
      expect(sheet(), findsOneWidget);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
      expect(confirm(), findsNothing);
      await tester.tap(find.widgetWithText(SmashButton, '12월 9일에 행사 추가'));
      await tester.pumpAndSettle();
      await systemBack(tester);
      expect(sheet(), findsNothing);
      expect(confirm(), findsNothing);
    });

    testWidgets('제목 한 글자를 쓰고 취소하면 확인이 뜬다 (시트는 그대로)', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(0), '가');
      await tester.pump();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      expect(sheet(), findsOneWidget);
    });

    testWidgets('메모만 써도 시스템 뒤로 가기에 확인이 뜬다', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(1), '메모');
      await tester.pump();
      await systemBack(tester);
      expect(confirm(), findsOneWidget);
    });

    testWidgets('"계속 작성하기": 시트와 입력이 그대로이고 추가 호출이 없다', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      await tester.tap(button('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(sheet(), findsOneWidget);
      expect(find.text('송년회'), findsOneWidget);
      expect(events.createCalls, isEmpty);
    });

    testWidgets('"나가기": 시트가 닫히고 추가 호출이 없다', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      await tester.tap(button('나가기'));
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
      expect(confirm(), findsNothing);
      expect(events.createCalls, isEmpty);
    });

    testWidgets('추가에 성공하면 입력이 있어도 확인 없이 닫힌다', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tap(button('추가'));
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
      expect(confirm(), findsNothing);
      expect(events.createCalls, hasLength(1));
    });

    testWidgets('추가에 실패하면 시트가 남고, 나가려 하면 확인이 뜬다', (tester) async {
      await openEventSheet(tester, createResult: false);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tap(button('추가'));
      await tester.pumpAndSettle();
      expect(sheet(), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
    });

    testWidgets('바깥을 눌러도, 아래로 끌어도 닫히지 않는다 (입력을 잃지 않는다)', (tester) async {
      await openEventSheet(tester);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(sheet(), findsOneWidget);
      expect(confirm(), findsNothing);
      await tester.drag(sheet(), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(sheet(), findsOneWidget);
      expect(find.text('송년회'), findsOneWidget);
    });

    testWidgets('추가하는 중에는 취소가 잠기고, 시스템 뒤로 가기는 안내만 보이며, 끝나면 확인 없이 닫힌다', (
      tester,
    ) async {
      final gate = Completer<bool>();
      await openEventSheet(tester);
      events.onCreate = () => gate.future;
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await tester.tap(button('추가'));
      await tester.pump();
      expect(tester.widget<SmashButton>(button('취소')).onPressed, isNull);
      await systemBackNoSettle(tester);
      expect(sheet(), findsOneWidget);
      expect(confirm(), findsNothing);
      expect(find.text('행사를 추가하는 중이에요. 잠시만 기다려 주세요.'), findsOneWidget);
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(sheet(), findsNothing);
      expect(confirm(), findsNothing);
    });

    testWidgets('키보드: 쓰던 중 뒤로 가기를 하면 키보드를 내리고 확인을 띄우며, 계속 작성하면 돌아온다', (
      tester,
    ) async {
      await openEventSheet(tester);
      await tester.showKeyboard(find.byType(TextField).at(0));
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText).first,
      );
      await systemBack(tester);
      expect(confirm(), findsOneWidget);
      expect(editable.widget.focusNode.hasFocus, isFalse);
      await tester.tap(button('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(editable.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('폭 320, 글자 2.0에서 확인창이 넘치지 않는다', (tester) async {
      await openEventSheet(tester, size: const Size(320, 568), scale: 2.0);
      await tester.enterText(find.byType(TextField).at(0), '송년회');
      await tester.pump();
      await systemBack(tester);
      expect(confirm(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> systemBackNoSettle(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
}
