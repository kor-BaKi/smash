import 'dart:ui' show Tristate;

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_invite_code.dart';
import 'package:app/features/invite_code_admin/invite_code_page.dart';
import 'package:app/features/invite_code_admin/invite_code_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 가입코드 화면: 상태, 코드 표시, 복사, 켜고 끄기, 다시 만들기 확인 시트, 코드별 오류(토스트 + 화면/시트 안 문구)
void main() {
  setUpAll(loadPretendard);

  DioException http(int status, String code) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'error': {'code': code, 'message': '서버 문구'},
      },
    ),
  );
  final network = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );

  late FakeInviteCodeRemote remote;
  String? copied;

  Future<void> open(
    WidgetTester tester, {
    FakeInviteCodeRemote? r,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    copied = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    remote = r ?? FakeInviteCodeRemote();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inviteCodeRemoteProvider.overrideWithValue(remote)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const InviteCodeAdminPage(),
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  Finder notice(String text) => find.descendant(
    of: find.byType(SmashInlineNotice),
    matching: find.text(text),
  );
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);
  Finder switchRow() => find.bySemanticsLabel('가입코드 사용');

  Future<void> tapSwitch(WidgetTester tester) async {
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
  }

  group('상태', () {
    testWidgets('제목은 메뉴 항목 이름과 같다', (tester) async {
      await open(tester);
      expect(find.text('가입코드 관리'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 자리 표시가 있다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(hangFetch: true),
        settle: false,
      );
      expect(find.bySemanticsLabel('가입코드를 불러오고 있어요'), findsOneWidget);
      expect(button('복사'), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 다시 시도가 있고, 다시 시도하면 코드가 나온다', (tester) async {
      await open(tester, r: FakeInviteCodeRemote(fetchErrors: [network]));
      expect(find.text('가입코드를 불러오지 못했어요.'), findsOneWidget);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('가입코드를 불러오지 못했어요.'), findsNothing);
      expect(find.text('K7P2'), findsOneWidget);
    });

    testWidgets(
      '코드가 없으면 안내와 "가입코드 만들기"가 있다. 누르면 확인 없이 만들고, 새 코드가 보이고, 토스트가 뜬다',
      (tester) async {
        await open(tester, r: FakeInviteCodeRemote(codes: const []));
        expect(find.text('아직 가입코드가 없어요'), findsOneWidget);
        expect(button('코드 다시 만들기'), findsNothing);
        await tester.tap(find.text('가입코드 만들기'));
        await tester.pumpAndSettle();
        expect(find.byType(SmashSheetFrame), findsNothing);
        expect(remote.calls, ['fetch', 'create', 'fetch']);
        expect(toast('새 가입코드를 만들었어요.'), findsOneWidget);
        expect(find.text('R4T8'), findsOneWidget);
        expect(find.text('W3ZB'), findsOneWidget);
      },
    );

    testWidgets('코드가 없을 때 만들기가 실패하면 토스트와 화면 안 문구가 함께 보이고 단추가 남는다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(
          codes: const [],
          createErrors: [http(500, 'SERVER_ERROR')],
        ),
      );
      await tester.tap(find.text('가입코드 만들기'));
      await tester.pumpAndSettle();
      const text = '가입코드를 만들지 못했어요. 잠시 뒤 다시 시도해 주세요.';
      expect(toast(text), findsOneWidget);
      expect(notice(text), findsOneWidget);
      expect(find.text('가입코드 만들기'), findsOneWidget);
      await tester.tap(find.text('가입코드 만들기'));
      await tester.pumpAndSettle();
      expect(notice(text), findsNothing, reason: '성공하면 오류 문구가 지워진다');
    });
  });

  group('코드 표시 (항상 보임)', () {
    testWidgets('코드가 4글자씩 끊어 보이고 사용 중과 설명이 보인다. 가림 표시와 보기/가리기 단추는 없다', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('K7P2'), findsOneWidget);
      expect(find.text('M9QX'), findsOneWidget);
      expect(find.text('사용 중'), findsOneWidget);
      expect(find.text('이 코드로 새 부원이 가입할 수 있어요.'), findsOneWidget);
      expect(find.textContaining('*'), findsNothing);
      expect(button('보기'), findsNothing);
      expect(button('가리기'), findsNothing);
    });

    testWidgets('접근성: 코드를 글자 단위로 읽는다. 가려져 있다는 라벨과 보기/가리기 라벨은 없다', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(find.bySemanticsLabel('가입코드, 케이 칠 피 이 엠 구 큐 엑스'), findsOneWidget);
      expect(find.bySemanticsLabel('가입코드 복사'), findsOneWidget);
      expect(find.bySemanticsLabel('가입코드, 가려져 있어요'), findsNothing);
      expect(find.bySemanticsLabel('가입코드 보기'), findsNothing);
      handle.dispose();
    });

    testWidgets('앱이 백그라운드로 갔다 돌아와도 코드는 그대로 보인다', (tester) async {
      await open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('K7P2'), findsOneWidget);
      expect(find.text('M9QX'), findsOneWidget);
    });

    testWidgets('꺼져 있어도 코드가 보인다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(codes: [fakeInviteCode(active: false)]),
      );
      expect(find.text('K7P2'), findsOneWidget);
      expect(find.text('M9QX'), findsOneWidget);
    });

    testWidgets('끄고 켠 뒤에도 같은 코드가 보인다', (tester) async {
      await open(tester);
      await tapSwitch(tester);
      expect(find.text('K7P2'), findsOneWidget);
      await tapSwitch(tester);
      expect(find.text('K7P2'), findsOneWidget);
    });
  });

  group('복사', () {
    testWidgets('복사하면 클립보드에 끊김 없는 원래 코드가 들어가고 토스트가 뜬다', (tester) async {
      await open(tester);
      await tester.tap(button('복사'));
      await tester.pumpAndSettle();
      expect(copied, 'K7P2M9QX');
      expect(copied, isNot(contains(' ')));
      expect(toast('가입코드를 복사했어요.'), findsOneWidget);
    });

    testWidgets('복사 안내 문구("가려져 있어도 복사돼요")는 없다', (tester) async {
      await open(tester);
      expect(find.textContaining('가려져'), findsNothing);
    });

    testWidgets('복사가 실패하면 실패 토스트가 뜬다', (tester) async {
      await open(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            throw PlatformException(code: 'x');
          }
          return null;
        },
      );
      await tester.tap(button('복사'));
      await tester.pumpAndSettle();
      expect(toast('복사하지 못했어요. 잠시 뒤 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('꺼져 있어도 복사된다. 상태 안내는 꺼져 있다고 알린다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(codes: [fakeInviteCode(active: false)]),
      );
      expect(find.text('꺼져 있어요'), findsOneWidget);
      expect(find.text('지금은 새 부원이 가입할 수 없어요.'), findsOneWidget);
      await tester.tap(button('복사'));
      await tester.pumpAndSettle();
      expect(copied, 'K7P2M9QX');
    });
  });

  group('켜고 끄기', () {
    testWidgets('스위치 행은 "가입코드 사용"과 설명이 있고 켜짐으로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(
        find.text('끄면 새 부원이 가입할 수 없어요. 이미 가입한 부원은 영향이 없어요.'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(switchRow()).flagsCollection.isToggled,
        Tristate.isTrue,
      );
      handle.dispose();
    });

    testWidgets('끄면 바로 저장되고 "꺼져 있어요"가 된다 (확인 시트 없음). 다시 켜면 "사용 중"이다', (
      tester,
    ) async {
      await open(tester);
      await tapSwitch(tester);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(remote.calls, contains('setActive 1 false'));
      expect(find.text('꺼져 있어요'), findsOneWidget);
      expect(find.text('지금은 새 부원이 가입할 수 없어요.'), findsOneWidget);
      await tapSwitch(tester);
      expect(remote.calls, contains('setActive 1 true'));
      expect(find.text('사용 중'), findsOneWidget);
    });

    testWidgets('저장이 실패하면 되돌리고 토스트와 화면 안 문구가 함께 보인다. 다음 시도에서 지워진다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(toggleErrors: [http(500, 'SERVER_ERROR')]),
      );
      await tapSwitch(tester);
      const text = '상태를 바꾸지 못했어요. 잠시 뒤 다시 시도해 주세요.';
      expect(toast(text), findsOneWidget);
      expect(notice(text), findsOneWidget);
      expect(find.text('사용 중'), findsOneWidget, reason: '되돌려졌다');
      expect(find.textContaining('서버 문구'), findsNothing);
      await tapSwitch(tester);
      expect(notice(text), findsNothing);
      expect(find.text('꺼져 있어요'), findsOneWidget);
    });

    testWidgets('404이면 안내 문구와 함께 목록을 다시 받는다 (코드가 없어졌으면 없음 상태)', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(
          toggleErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      remote.codes = const [];
      await tapSwitch(tester);
      const text = '가입코드를 찾을 수 없어요. 새로 고침해 주세요.';
      expect(toast(text), findsOneWidget);
      expect(find.text('아직 가입코드가 없어요'), findsOneWidget);
      expect(remote.calls.where((c) => c == 'fetch').length, 2);
    });

    testWidgets('결과를 알 수 없고 서버에 반영돼 있으면 성공으로 처리한다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(toggleErrors: [network], applyOnError: true),
      );
      await tapSwitch(tester);
      expect(find.text('꺼져 있어요'), findsOneWidget);
      expect(find.byType(SmashInlineNotice), findsNothing);
    });

    testWidgets('결과를 알 수 없고 서버에 반영돼 있지 않으면 실패 문구이고 되돌려진다', (tester) async {
      await open(tester, r: FakeInviteCodeRemote(toggleErrors: [network]));
      await tapSwitch(tester);
      expect(toast('상태를 바꾸지 못했어요. 잠시 뒤 다시 시도해 주세요.'), findsOneWidget);
      expect(find.text('사용 중'), findsOneWidget);
    });

    testWidgets('다시 받지도 못하면 "저장됐는지 확인하지 못했어요."이다', (tester) async {
      await open(tester, r: FakeInviteCodeRemote(toggleErrors: [network]));
      remote.fetchErrors.addAll([network, network]);
      await tapSwitch(tester);
      expect(toast('저장됐는지 확인하지 못했어요.'), findsOneWidget);
      expect(notice('저장됐는지 확인하지 못했어요.'), findsOneWidget);
    });
  });

  group('다시 만들기', () {
    testWidgets('확인 시트가 제목과 안내를 보이고, 취소하면 서버를 부르지 않는다', (tester) async {
      await open(tester);
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('코드를 다시 만들까요?'), findsOneWidget);
      expect(
        find.text('이전 코드는 바로 쓸 수 없게 돼요. 꺼 둔 코드도 다시 켜져요. 이미 가입한 부원은 영향이 없어요.'),
        findsOneWidget,
      );
      expect(remote.calls, ['fetch'], reason: '확인 전에는 부르지 않는다');
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.text('코드를 다시 만들까요?'), findsNothing);
      expect(remote.calls, ['fetch']);
      expect(find.text('K7P2'), findsOneWidget, reason: '취소하면 코드가 그대로이다');
    });

    testWidgets('"다시 만들기"를 누르면 만들고 시트가 닫히고 새 코드가 보이고 토스트가 뜬다. 이전 코드는 없다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      expect(remote.calls, ['fetch', 'create', 'fetch']);
      expect(find.text('코드를 다시 만들까요?'), findsNothing);
      expect(toast('새 가입코드를 만들었어요.'), findsOneWidget);
      expect(find.text('R4T8'), findsOneWidget);
      expect(find.text('W3ZB'), findsOneWidget);
      expect(find.textContaining('K7P2'), findsNothing);
    });

    testWidgets('꺼 둔 코드를 다시 만들면 "사용 중"이 된다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(codes: [fakeInviteCode(active: false)]),
      );
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('사용 중'), findsOneWidget);
    });

    testWidgets('실패하면 시트가 열린 채 시트 안 문구와 토스트가 함께 보이고, 다시 누르면 만들어진다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(createErrors: [http(500, 'SERVER_ERROR')]),
      );
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      const text = '가입코드를 만들지 못했어요. 잠시 뒤 다시 시도해 주세요.';
      expect(find.text('코드를 다시 만들까요?'), findsOneWidget);
      expect(inSheet(find.text(text)), findsOneWidget);
      expect(toast(text), findsOneWidget);
      expect(find.textContaining('서버 문구'), findsNothing);
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('코드를 다시 만들까요?'), findsNothing);
      expect(remote.calls.where((c) => c == 'create').length, 2);
    });

    testWidgets('결과를 알 수 없고 서버 코드가 바뀌어 있으면 성공이다', (tester) async {
      await open(
        tester,
        r: FakeInviteCodeRemote(createErrors: [network], applyOnError: true),
      );
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('코드를 다시 만들까요?'), findsNothing);
      expect(toast('새 가입코드를 만들었어요.'), findsOneWidget);
    });

    testWidgets('다시 받지도 못하면 시트 안에 "저장됐는지 확인하지 못했어요."를 보인다', (tester) async {
      await open(tester, r: FakeInviteCodeRemote(createErrors: [network]));
      remote.fetchErrors.addAll([network, network]);
      await tester.tap(button('코드 다시 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('다시 만들기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('저장됐는지 확인하지 못했어요.')), findsOneWidget);
      expect(toast('저장됐는지 확인하지 못했어요.'), findsOneWidget);
    });

    testWidgets('안내 카드: 가입 흐름 사실만 있고 권고 문구는 없다', (tester) async {
      await open(tester);
      expect(
        find.text('부원은 이 코드와 학번으로 가입해요. 지원서에 합격했거나 임원이 미리 등록한 학번만 가입할 수 있어요.'),
        findsOneWidget,
      );
      expect(find.textContaining('권해요'), findsNothing);
    });
  });
}
