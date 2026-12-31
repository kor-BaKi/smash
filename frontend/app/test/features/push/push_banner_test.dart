import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:app/features/push/push_banner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/real_app.dart';
import '../../support/screen_pump.dart';

/// 앱을 보는 중에 온 알림의 배너 (Android): 표시, 자동으로 사라지기, 이동, 하던 일 지키기, 연달아 오기, 큰 글자, 스크린리더
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  const title = '새 투표가 열렸어요';
  const body = '가짜 투표에 참여해 주세요';
  final card = find.byType(PushBannerCard);
  Finder button(String label) => find.widgetWithText(SmashButton, label);

  Future<void> deliver(
    WidgetTester tester,
    RealApp app, {
    Map<String, Object?>? data,
    String t = title,
    String b = body,
  }) async {
    app.push.deliver(data ?? FakePushSource.poll(1), title: t, body: b);
    await tester.pump(); // 알림이 전달되고
    await tester.pump(); // 배너가 내려오기 시작해서
    await tester.pump(const Duration(milliseconds: 300)); // 다 내려온다
  }

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$label, ')));
    await tester.pumpAndSettle();
  }

  group('보이기와 사라지기', () {
    testWidgets('제목과 내용이 화면 위쪽에 보이고 화면은 바뀌지 않는다', (tester) async {
      final app = await RealApp.start(tester);
      await deliver(tester, app);
      expect(find.text(title), findsOneWidget);
      expect(find.text(body), findsOneWidget);
      expect(tester.getTopLeft(find.text(title)).dy, lessThan(60));
      expect(find.byType(HomeTabView), findsOneWidget);
      expect(find.byType(PollDetailPage), findsNothing);
      await tester.pumpAndSettle(PushBannerHost.shownFor);
    });

    testWidgets('6초가 지나면 스스로 사라진다', (tester) async {
      final app = await RealApp.start(tester);
      await deliver(tester, app);
      await tester.pump(const Duration(milliseconds: 5300));
      await tester.pumpAndSettle(); // 사라지는 중이면 끝까지 사라지게 한다
      expect(card, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('스크린리더를 쓰면 20초 동안 둔다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      final app = await RealApp.start(tester);
      await deliver(tester, app);
      await tester.pump(const Duration(seconds: 19));
      await tester.pumpAndSettle(); // 사라지는 중이면 끝까지 사라지게 한다
      expect(card, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('닫기를 누르거나 위로 밀면 사라지고 이동하지 않는다', (tester) async {
      final app = await RealApp.start(tester);
      await deliver(tester, app);
      await tester.tap(find.bySemanticsLabel('알림 닫기'));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      await deliver(tester, app);
      await tester.fling(find.text(title), const Offset(0, -80), 800);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(find.byType(PollDetailPage), findsNothing);
    });

    testWidgets('제목과 내용이 모두 비었으면 보이지 않는다. 하나만 있으면 그것만 보인다', (tester) async {
      final app = await RealApp.start(tester);
      await deliver(tester, app, t: ' ', b: '');
      expect(card, findsNothing);
      await deliver(tester, app, t: '');
      expect(card, findsOneWidget);
      expect(find.text(body), findsOneWidget);
      await tester.pumpAndSettle(PushBannerHost.shownFor);
    });

    testWidgets('로그인하지 않았으면 보이지 않고, 로그아웃하면 바로 사라진다', (tester) async {
      final out = await RealApp.start(tester, loggedIn: false);
      await deliver(tester, out);
      expect(card, findsNothing);
      await tester.pumpWidget(const SizedBox());

      final app = await RealApp.start(tester);
      await deliver(tester, app);
      expect(card, findsOneWidget);
      await app.auth.logout();
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('iPhone은 시스템 알림이 뜨므로 배너를 보이지 않는다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final app = await RealApp.start(tester);
        await deliver(tester, app);
        expect(card, findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('누르면 알림을 눌렀을 때와 같은 곳으로 간다', () {
    testWidgets('투표: 상세로 가고 뒤로 가면 홈이다 (다른 탭에 있었어도)', (tester) async {
      final app = await RealApp.start(tester);
      await goTab(tester, '내 정보');
      await deliver(tester, app);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(card, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('회비: 묻지 않고 홈 탭으로 간다', (tester) async {
      final app = await RealApp.start(tester);
      await goTab(tester, '내 정보');
      await deliver(tester, app, data: {'type': 'DUES', 'roundId': '3'});
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('모르는 종류: 누르면 닫히기만 한다', (tester) async {
      final app = await RealApp.start(tester);
      await goTab(tester, '내 정보');
      await deliver(tester, app, data: {'type': 'NEW'});
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(find.byType(ProfilePage), findsOneWidget);
    });
  });

  group('하던 일을 지킨다', () {
    final titleField = find.byType(EditableText).first;

    Future<RealApp> typing(WidgetTester tester) async {
      final app = await RealApp.start(tester, user: galleryAdminWithGroup);
      await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 만들기'));
      await tester.pumpAndSettle();
      await tester.showKeyboard(titleField);
      await tester.enterText(titleField, 'MT 날짜');
      await tester.pump();
      return app;
    }

    bool focused(WidgetTester tester) =>
        tester.widget<EditableText>(titleField).focusNode.hasFocus;

    testWidgets('입력 중에 와도 글자, 포커스, 키보드가 그대로이다', (tester) async {
      final app = await typing(tester);
      expect(focused(tester), isTrue);
      await deliver(tester, app);
      expect(card, findsOneWidget);
      expect(focused(tester), isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.bySemanticsLabel('알림 닫기'));
      await tester.pumpAndSettle();
      expect(focused(tester), isTrue, reason: '배너를 눌러도 키보드가 내려가지 않는다');
      expect(find.text('MT 날짜'), findsOneWidget);
    });

    testWidgets('작성 중에 누르면 먼저 묻고, "그대로 있기"면 입력이 남는다', (tester) async {
      final app = await typing(tester);
      await deliver(tester, app);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('이동할까요?'), findsOneWidget);
      expect(find.byType(PollCreatePage), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle(); // 사라지는 중이면 끝까지 사라지게 한다
      expect(find.text('이동할까요?'), findsOneWidget, reason: '답할 때까지 둔다');
      await tester.tap(button('그대로 있기'));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(find.text('MT 날짜'), findsOneWidget);
      expect(focused(tester), isTrue);
      expect(find.byType(PollDetailPage), findsNothing);
    });

    testWidgets('작성 중에 "이동하기"를 고르면 화면을 닫고 이동한다', (tester) async {
      final app = await typing(tester);
      await deliver(tester, app);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(button('이동하기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(find.byType(PollCreatePage), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeTabView), findsOneWidget);
    });

    testWidgets('키보드를 내린 뒤에도 작성 중인 화면이면 묻는다', (tester) async {
      final app = await typing(tester);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(focused(tester), isFalse);
      await deliver(tester, app);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('이동할까요?'), findsOneWidget);
      expect(find.byType(PollCreatePage), findsOneWidget);
      await tester.tap(button('그대로 있기'));
      await tester.pumpAndSettle();
      expect(find.text('MT 날짜'), findsOneWidget);
    });

    testWidgets('갈 곳이 없는 알림은 작성 중에 눌러도 묻지 않고 닫히기만 한다', (tester) async {
      final app = await typing(tester);
      await deliver(tester, app, data: {'type': 'NEW'});
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(find.byType(PollCreatePage), findsOneWidget);
      expect(find.text('MT 날짜'), findsOneWidget);
    });

    testWidgets('입력하지 않은 화면에서는 묻지 않는다', (tester) async {
      final app = await RealApp.start(tester, user: galleryAdminWithGroup);
      await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
      await tester.pumpAndSettle();
      await deliver(tester, app);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
    });

    testWidgets('시트에 입력 중이어도 시트와 입력이 그대로이고, 누르면 묻는다', (tester) async {
      final app = await RealApp.start(tester, size: const Size(390, 1600));
      await goTab(tester, '내 정보');
      await tester.tap(find.text('비밀번호 변경'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, 'fake-input-1');
      await deliver(tester, app);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('이동할까요?'), findsOneWidget);
      await tester.tap(button('그대로 있기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'fake-input-1',
      );
    });

    testWidgets('확인 창 위에도 보이고, 확인 창은 그대로 답할 수 있다', (tester) async {
      final app = await RealApp.start(tester, size: const Size(390, 1600));
      await goTab(tester, '내 정보');
      await tester.tap(find.text('로그아웃'));
      await tester.pumpAndSettle();
      await deliver(tester, app);
      expect(card, findsOneWidget);
      expect(find.text('로그아웃 할까요?'), findsOneWidget);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.text('로그아웃 할까요?'), findsNothing);
      expect(app.auth.logoutCalls, 0);
      await tester.pumpAndSettle(PushBannerHost.shownFor);
    });
  });

  // 시스템 알림(잠금 화면, 알림 목록, iPhone에서 앱을 보는 중에 뜬 배너)을 눌렀을 때
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('시스템 알림을 누르면 (${platform.name})', () {
      final titleField = find.byType(EditableText).first;

      /// 테스트가 끝날 때 플랫폼이 남아 있으면 안 되어서 본문 안에서 되돌린다
      void check(String name, Future<void> Function(WidgetTester) run) =>
          testWidgets(name, (tester) async {
            debugDefaultTargetPlatformOverride = platform;
            try {
              await run(tester);
            } finally {
              debugDefaultTargetPlatformOverride = null;
            }
          });

      Future<void> tapSystem(WidgetTester tester, RealApp app) async {
        app.push.tapOpened(FakePushSource.poll(1));
        await tester.pumpAndSettle();
      }

      Future<RealApp> createPage(WidgetTester tester) async {
        final app = await RealApp.start(tester, user: galleryAdminWithGroup);
        await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
        await tester.pumpAndSettle();
        await tester.tap(button('투표 만들기'));
        await tester.pumpAndSettle();
        return app;
      }

      check('작성 중이면 먼저 묻고, "그대로 있기"면 입력이 남는다', (tester) async {
        final app = await createPage(tester);
        await tester.enterText(titleField, 'MT 날짜');
        await tapSystem(tester, app);
        expect(find.text('이동할까요?'), findsOneWidget);
        expect(find.byType(PollDetailPage), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(find.text('이동할까요?'), findsOneWidget, reason: '답할 때까지 둔다');
        await tester.tap(button('그대로 있기'));
        await tester.pumpAndSettle();
        expect(card, findsNothing);
        expect(find.text('MT 날짜'), findsOneWidget);
        expect(find.byType(PollDetailPage), findsNothing);
      });

      check('작성 중에 "이동하기"를 고르면 작성 화면을 닫고 이동한다', (tester) async {
        final app = await createPage(tester);
        await tester.enterText(titleField, 'MT 날짜');
        await tapSystem(tester, app);
        await tester.tap(button('이동하기'));
        await tester.pumpAndSettle();
        expect(card, findsNothing);
        expect(find.byType(PollDetailPage), findsOneWidget);
        expect(find.byType(PollCreatePage), findsNothing);
      });

      check('시트가 열려 있으면 묻는다', (tester) async {
        final app = await RealApp.start(tester, size: const Size(390, 1600));
        await goTab(tester, '내 정보');
        await tester.tap(find.text('비밀번호 변경'));
        await tester.pumpAndSettle();
        await tapSystem(tester, app);
        expect(find.text('이동할까요?'), findsOneWidget);
        await tester.tap(button('그대로 있기'));
        await tester.pumpAndSettle();
        expect(find.byType(SmashSheetFrame), findsOneWidget);
      });

      check('작성 중이 아니면 묻지 않고 바로 간다 (쌓인 화면이 있어도)', (tester) async {
        final app = await createPage(tester);
        await tapSystem(tester, app);
        expect(card, findsNothing);
        expect(find.byType(PollDetailPage), findsOneWidget);
      });

      check('갈 곳을 모르는 알림은 작성 중에 눌러도 묻지 않는다', (tester) async {
        final app = await createPage(tester);
        await tester.enterText(titleField, 'MT 날짜');
        app.push.tapOpened({'type': 'NEW'});
        await tester.pumpAndSettle();
        expect(card, findsNothing);
        expect(find.text('MT 날짜'), findsOneWidget);
      });

      check('꺼져 있다가 알림으로 켜지면 묻지 않고 바로 간다', (tester) async {
        await RealApp.start(tester, initialPush: FakePushSource.poll(1));
        expect(card, findsNothing);
        expect(find.byType(PollDetailPage), findsOneWidget);
      });
    });
  }

  testWidgets('로그인하지 않은 채 가입을 쓰던 중이면 묻지 않고, 로그인한 뒤에 간다', (tester) async {
    final app = await RealApp.start(tester, loggedIn: false);
    await tester.enterText(find.byType(EditableText).first, '20260001');
    app.push.tapOpened(FakePushSource.poll(1));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('20260001'), findsOneWidget);
    app.auth.setUser(galleryMemberWithGroup);
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailPage), findsOneWidget);
  });

  group('연달아 올 때', () {
    testWidgets('새 알림이 바로 대신하고, 시간을 처음부터 다시 센다', (tester) async {
      final app = await RealApp.start(tester);
      await deliver(tester, app, t: '첫째');
      await tester.pump(const Duration(seconds: 4));
      await deliver(tester, app, t: '둘째');
      expect(find.text('첫째'), findsNothing);
      expect(find.text('둘째'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('둘째'), findsOneWidget, reason: '첫 알림의 시간으로 사라지지 않는다');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('묻는 중에 새 알림이 오면 새 알림으로 바뀌고 이동하지 않는다', (tester) async {
      final app = await RealApp.start(tester, size: const Size(390, 1600));
      await goTab(tester, '내 정보');
      await tester.tap(find.text('비밀번호 변경'));
      await tester.pumpAndSettle();
      await deliver(tester, app, t: '첫째');
      await tester.tap(find.text('첫째'));
      await tester.pumpAndSettle();
      await deliver(tester, app, t: '둘째');
      expect(find.text('이동할까요?'), findsNothing);
      expect(find.text('둘째'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.pumpAndSettle(PushBannerHost.shownFor);
    });
  });

  testWidgets('스크린리더: 나타나면 바로 읽히고, 제목과 내용이 한 단추, 닫기는 따로이다', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await RealApp.start(tester);
    await deliver(tester, app);
    expect(
      tester.getSemantics(find.bySemanticsLabel('새 알림, $title, $body')),
      isSemantics(isButton: true, isLiveRegion: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('알림 닫기')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.pumpAndSettle(PushBannerHost.shownFor);
    handle.dispose();
  });

  group('작은 화면과 큰 글자에서 넘치지 않는다', () {
    for (final size in const [Size(320, 568), Size(390, 844), Size(740, 360)]) {
      for (final scale in const [1.0, 1.3, 2.0, 3.0]) {
        testWidgets('${size.width.toInt()}x${size.height.toInt()} $scale배', (
          tester,
        ) async {
          final app = await RealApp.start(tester, size: const Size(390, 1600));
          await goTab(tester, '내 정보');
          await tester.tap(find.text('비밀번호 변경'));
          await tester.pumpAndSettle();
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          tester.takeException(); // 시트 자체의 배치는 여기서 보지 않는다
          await deliver(
            tester,
            app,
            t: '아주 긴 알림 제목 ' * 6,
            b: '아주 긴 알림 내용이 여러 줄로 이어져요 ' * 8,
          );
          expect(tester.takeException(), isNull);
          final box = tester.getRect(card);
          expect(box.top, greaterThanOrEqualTo(0));
          expect(box.bottom, lessThanOrEqualTo(size.height + 32));
          expect(tester.getSize(find.bySemanticsLabel('알림 닫기')).height, 48);

          await tester.tap(find.bySemanticsLabel(RegExp('^새 알림, ')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(button('이동하기'));
          expect(
            tester.getRect(button('이동하기')).bottom,
            lessThanOrEqualTo(size.height),
          );
        });
      }
    }
  });
}
