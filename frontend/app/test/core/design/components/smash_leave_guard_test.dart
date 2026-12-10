import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fonts.dart';

/// 입력 중 보호: 입력이 바뀐 동안만 나가기 전에 확인을 받고, 확인 없이 나가는 길(pop)과 막는 길(maybePop, 뒤로 가기, iOS 밀기)을 구분한다.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  late TextEditingController controller;
  late bool busy;
  var pushedPops = 0;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 800),
    double scale = 1.0,
    bool busyNow = false,
  }) async {
    controller = TextEditingController();
    busy = busyNow;
    pushedPops = 0;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: SmashTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => StatefulBuilder(
                        builder: (context, setInner) => SmashLeaveGuard(
                          isDirty: () => controller.text.isNotEmpty,
                          changes: controller,
                          busy: busy,
                          child: Scaffold(
                            appBar: AppBar(
                              leading: BackButton(
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                            ),
                            body: Column(
                              children: [
                                TextField(controller: controller),
                                TextButton(
                                  onPressed: () {
                                    pushedPops++;
                                    Navigator.of(context).pop();
                                  },
                                  child: const Text('성공해서 닫기'),
                                ),
                                TextButton(
                                  onPressed: () => setInner(() => busy = true),
                                  child: const Text('처리 중으로'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Finder inPage() => find.byType(TextField);
  Finder confirm() => find.byType(SmashDialog);

  group('입력이 없으면', () {
    testWidgets('뒤로 가기가 확인 없이 나간다 (상단 버튼과 시스템 뒤로 가기 모두)', (tester) async {
      await open(tester);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(inPage(), findsNothing);
      expect(confirm(), findsNothing);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(inPage(), findsNothing);
      expect(confirm(), findsNothing);
    });

    testWidgets('입력했다가 지워서 처음으로 되돌리면 확인 없이 나간다', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '가');
      await tester.pump();
      await tester.enterText(inPage(), '');
      await tester.pump();
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(inPage(), findsNothing);
    });
  });

  group('입력이 있으면', () {
    testWidgets('한 글자만 써도 뒤로 가기에 확인이 뜬다 (해요체 문구, 두 버튼)', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '가');
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      expect(find.text('나갈까요?'), findsOneWidget);
      expect(find.text('작성 중인 내용이 사라져요.'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '나가기'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '계속 작성하기'), findsOneWidget);
      expect(inPage(), findsOneWidget, reason: '아직 나가지 않았다');
    });

    testWidgets('"계속 작성하기"는 그대로 유지하고 입력도 남는다', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '계속 작성하기'));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(inPage(), findsOneWidget);
      expect(controller.text, '안녕');
    });

    testWidgets('"나가기"는 나간다', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '나가기'));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(inPage(), findsNothing);
    });

    testWidgets('확인창 바깥을 눌러 닫으면 계속 작성하는 것이다 (나가지 않는다)', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(inPage(), findsOneWidget);
    });

    testWidgets('확인이 떠 있는 동안 뒤로 가기를 또 누르면 확인만 닫히고 화면은 남는다 (계속 작성하는 것과 같다)', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(inPage(), findsOneWidget);
      expect(controller.text, '안녕');
    });

    testWidgets('저장이나 등록에 성공해 pop()으로 닫으면 확인 없이 나간다', (tester) async {
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.tap(find.text('성공해서 닫기'));
      await tester.pumpAndSettle();
      expect(pushedPops, 1);
      expect(confirm(), findsNothing);
      expect(inPage(), findsNothing);
    });

    testWidgets('스크린리더: 확인창 제목과 두 버튼이 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('나갈까요?'), findsWidgets);
      expect(find.bySemanticsLabel('나가기'), findsOneWidget);
      expect(find.bySemanticsLabel('계속 작성하기'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('폭 320, 글자 2.0에서도 넘치지 않는다', (tester) async {
      await open(tester, size: const Size(320, 568), scale: 2.0);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('키보드', () {
    testWidgets('확인이 뜨는 동안 키보드를 내리고(포커스를 놓고), 계속 작성하기를 누르면 포커스가 돌아온다', (
      tester,
    ) async {
      await open(tester);
      await tester.showKeyboard(inPage());
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      expect(
        editable.widget.focusNode.hasFocus,
        isFalse,
        reason: '키보드가 내려가 확인창과 겹치지 않는다',
      );
      await tester.tap(find.widgetWithText(SmashButton, '계속 작성하기'));
      await tester.pumpAndSettle();
      expect(
        editable.widget.focusNode.hasFocus,
        isTrue,
        reason: '키보드가 다시 올라온다',
      );
    });
  });

  group('등록 중 (busy)', () {
    testWidgets('나가지 못하고 안내만 보인다 (확인도 뜨지 않는다)', (tester) async {
      await open(tester, busyNow: true);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(inPage(), findsOneWidget);
      expect(confirm(), findsNothing);
      expect(find.text('처리하는 중이에요. 잠시만 기다려 주세요.'), findsOneWidget);
    });

    testWidgets('입력이 없어도 처리 중에는 막는다', (tester) async {
      await open(tester);
      await tester.tap(find.text('처리 중으로'));
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(inPage(), findsOneWidget);
    });
  });

  group('iOS 가장자리 밀기', () {
    testWidgets('입력이 바뀐 동안 왼쪽 가장자리에서 오른쪽으로 밀면 같은 확인이 뜬다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await open(tester);
      expect(
        find.byKey(const ValueKey('leave-guard-edge')),
        findsNothing,
        reason: '입력이 없으면 기본 밀기를 쓴다',
      );
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('leave-guard-edge')), findsOneWidget);
      await tester.dragFrom(const Offset(3, 300), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(confirm(), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '나가기'));
      await tester.pumpAndSettle();
      expect(inPage(), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('입력이 없으면 가장자리 밀기를 가로채지 않는다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await open(tester);
      await tester.dragFrom(const Offset(3, 300), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(confirm(), findsNothing);
      expect(inPage(), findsNothing, reason: '기본 밀기로 나간다');
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('안드로이드에서는 가장자리 영역이 없다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('leave-guard-edge')), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('가장자리 영역 옆의 탭은 그대로 입력창에 닿는다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await open(tester);
      await tester.enterText(inPage(), '안녕');
      await tester.pump();
      await tester.pump();
      await tester.tap(inPage());
      await tester.pump();
      expect(confirm(), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('확인 문구는 SUITE가 못 그리는 글자가 없고 해요체이다', (tester) async {
    const text = '나갈까요? 작성 중인 내용이 사라져요. 나가기 계속 작성하기';
    expect(RegExp('[–—•～✔✕›‹▾]').hasMatch(text), isFalse);
    expect(
      const SmashLeaveGuard(isDirty: _no, child: SizedBox()).message,
      endsWith('사라져요.'),
    );
    expect(
      const SmashLeaveGuard(isDirty: _no, child: SizedBox()).leaveLabel,
      '나가기',
    );
    expect(
      const SmashLeaveGuard(isDirty: _no, child: SizedBox()).stayLabel,
      '계속 작성하기',
    );
    final done = Completer<void>()..complete();
    await done.future;
  });
}

bool _no() => false;
