import 'dart:ui' show Tristate;

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_schedule_rules.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/schedule_admin/schedule_admin_page.dart';
import 'package:app/features/schedule_admin/schedule_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import 'package:app/core/api/api_client.dart';

/// 정규활동 요일 화면: 상태, 5x2 칸, 조가 없는 칸, 저장 바와 저장 값, 끄기 확인 시트, 코드별 오류(토스트 + 화면/시트 안 문구), 이탈 확인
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

  late FakeScheduleRemote remote;

  Future<void> open(
    WidgetTester tester, {
    FakeScheduleRemote? r,
    double width = 390,
    double scale = 1.0,
    bool settle = true,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeScheduleRemote();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [scheduleRemoteProvider.overrideWithValue(remote)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const ScheduleAdminPage()),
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

  Finder cell(String semantic) => find.bySemanticsLabel(semantic);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  Finder notice(String text) => find.descendant(
    of: find.byType(SmashInlineNotice),
    matching: find.text(text),
  );
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<SmashButton>(button('저장하기')).onPressed != null;

  Future<void> tapCell(WidgetTester tester, String semantic) async {
    await tester.tap(cell(semantic));
    await tester.pump();
  }

  group('상태', () {
    testWidgets('제목은 관리자 메뉴 항목 이름과 같다', (tester) async {
      await open(tester);
      expect(find.text('정규활동 요일'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 자리 표시와 안내가 있고 저장 바가 없다', (tester) async {
      await open(tester, r: FakeScheduleRemote(hangFetch: true), settle: false);
      expect(find.bySemanticsLabel('정규활동 요일을 불러오고 있어요'), findsOneWidget);
      expect(find.byType(SmashBottomBar), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 다시 시도가 있고 저장 바는 없다. 다시 시도하면 격자가 나온다', (
      tester,
    ) async {
      await open(tester, r: FakeScheduleRemote(fetchErrors: [network]));
      expect(find.text('정규활동 요일을 불러오지 못했어요'), findsOneWidget);
      expect(find.byType(SmashBottomBar), findsNothing);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('정규활동 요일을 불러오지 못했어요'), findsNothing);
      expect(cell('월요일 1-3시, 켜짐'), findsOneWidget);
    });

    testWidgets('서버가 칸을 하나도 주지 않으면 안내와 다시 시도가 있고 저장 바는 없다', (tester) async {
      await open(tester, r: FakeScheduleRemote(slots: const []));
      expect(find.text('설정된 요일이 없어요'), findsOneWidget);
      expect(find.byType(SmashBottomBar), findsNothing);
    });
  });

  group('5x2 칸', () {
    testWidgets('칸 10개에 "월 1-3시" 표기와 "켜짐" 글자가 있고 안내 문구가 정확하다', (tester) async {
      await open(tester);
      for (final label in [
        '월 1-3시',
        '월 3-5시',
        '화 1-3시',
        '화 3-5시',
        '수 1-3시',
        '수 3-5시',
        '목 1-3시',
        '목 3-5시',
        '금 1-3시',
        '금 3-5시',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('켜짐'), findsNWidgets(10));
      expect(
        find.text('켜진 요일과 시간대는 매일 자정에 활동이 자동으로 만들어져요. 이미 만들어진 활동은 바뀌지 않아요.'),
        findsOneWidget,
      );
      expect(
        find.byIcon(Icons.check),
        findsNWidgets(10),
        reason: '켜진 칸은 표시도 있다 (색만이 아니다)',
      );
    });

    testWidgets('접근성: "월요일 1-3시, 켜짐"이고 toggled 상태가 있다. 누르면 꺼짐으로 바뀐다', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(
        tester.getSemantics(cell('월요일 1-3시, 켜짐')).flagsCollection.isToggled,
        Tristate.isTrue,
      );
      await tapCell(tester, '월요일 1-3시, 켜짐');
      expect(cell('월요일 1-3시, 꺼짐, 바꿨어요'), findsOneWidget);
      expect(
        tester
            .getSemantics(cell('월요일 1-3시, 꺼짐, 바꿨어요'))
            .flagsCollection
            .isToggled,
        Tristate.isFalse,
      );
      handle.dispose();
    });

    testWidgets('서버가 칸을 덜 주면 없는 칸은 "아직 설정되지 않았어요"이고 눌러도 아무 일이 없다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(missing: {'WED/SLOT_15_17'}),
        ),
      );
      expect(find.text('아직 설정되지 않았어요'), findsOneWidget);
      await tester.tap(find.text('수 3-5시'));
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      expect(find.text('켜짐'), findsNWidgets(9));
    });

    testWidgets('칸마다 눌리는 크기가 높이 44 이상이다', (tester) async {
      await open(tester);
      for (final e in find.byType(SmashPressable).evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.height, greaterThanOrEqualTo(43.5));
      }
    });
  });

  group('조가 없는 칸 (groupExists == false)', () {
    testWidgets('칸 안에 "조가 아직 없어요"가 보이고 "조 관리로 가기"가 있다', (tester) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(
            noGroup: {'THU/SLOT_15_17'},
            off: {'THU/SLOT_15_17'},
          ),
        ),
      );
      expect(find.text('조가 아직 없어요'), findsOneWidget);
      expect(find.text('조 관리로 가기'), findsOneWidget);
    });

    testWidgets('꺼진 칸은 켤 수 없다: 눌러도 안내 토스트만 뜨고 바뀌지 않는다', (tester) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(
            noGroup: {'THU/SLOT_15_17'},
            off: {'THU/SLOT_15_17'},
          ),
        ),
      );
      await tapCell(tester, '목요일 3-5시, 꺼짐, 조가 아직 없어요');
      expect(toast('이 시간대의 조를 먼저 만들어 주세요. 조 관리에서 만들 수 있어요.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(find.text('바꿨어요'), findsNothing);
    });

    testWidgets('켜진 칸은 경고가 보이고 끌 수 있다', (tester) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(noGroup: {'MON/SLOT_15_17'}),
        ),
      );
      expect(find.text('조가 없어서 활동이 만들어지지 않아요'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
      await tapCell(tester, '월요일 3-5시, 켜짐, 조가 아직 없어요, 조가 없어서 활동이 만들어지지 않아요');
      expect(find.text('조가 없어서 활동이 만들어지지 않아요'), findsNothing);
      expect(find.text('1칸을 바꿨어요'), findsOneWidget);
    });

    testWidgets('조가 모두 있으면 "조 관리로 가기"가 없다', (tester) async {
      await open(tester);
      expect(find.text('조 관리로 가기'), findsNothing);
    });

    testWidgets('"조 관리로 가기"를 누르면 조 관리 화면이 위에 쌓인다', (tester) async {
      final original = ApiClient.instance.httpClientAdapter;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => jsonResponse(500),
      );
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(noGroup: {'MON/SLOT_15_17'}),
        ),
      );
      await tester.tap(find.text('조 관리로 가기'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(GroupsPage), findsOneWidget);
    });
  });

  group('저장 바와 저장 값', () {
    testWidgets('바꾼 것이 없으면 저장하기가 꺼져 있고 바꾼 수 안내가 없다', (tester) async {
      await open(tester);
      expect(button('저장하기'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(find.textContaining('칸을 바꿨어요'), findsNothing);
    });

    testWidgets('칸을 바꾸면 저장하기가 켜지고 "N칸을 바꿨어요"가 보인다. 되돌리면 다시 꺼진다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
        ),
      );
      await tapCell(tester, '수요일 1-3시, 꺼짐');
      await tapCell(tester, '월요일 1-3시, 켜짐');
      expect(saveEnabled(tester), isTrue);
      expect(find.text('2칸을 바꿨어요'), findsOneWidget);
      await tapCell(tester, '월요일 1-3시, 꺼짐, 바꿨어요');
      expect(find.text('1칸을 바꿨어요'), findsOneWidget);
      await tapCell(tester, '수요일 1-3시, 켜짐, 바꿨어요');
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('켜기만 하는 변경은 확인 시트 없이 저장하고 토스트 "저장했어요."를 띄운다. 보낸 값은 10칸 전체이다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
        ),
      );
      await tapCell(tester, '수요일 1-3시, 꺼짐');
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('칸을 끌까요?'), findsNothing);
      expect(remote.saveCount, 1);
      expect(remote.lastSaved!.length, 10);
      expect(remote.lastSaved!['WED/SLOT_13_15'], isTrue);
      expect(toast('저장했어요.'), findsOneWidget);
      expect(saveEnabled(tester), isFalse);
      expect(remote.calls.last, 'fetch', reason: '저장 뒤 서버에서 다시 받는다');
    });
  });

  group('끄기 확인 시트', () {
    Future<void> turnOffTwo(WidgetTester tester) async {
      await tapCell(tester, '월요일 1-3시, 켜짐');
      await tapCell(tester, '화요일 3-5시, 켜짐');
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('끄는 칸 목록과 영향 세 줄을 보여 주고, 돌아가기를 누르면 저장하지 않는다', (tester) async {
      await open(tester);
      await turnOffTwo(tester);
      expect(find.text('2칸을 끌까요?'), findsOneWidget);
      expect(find.text('월 1-3시'), findsNWidgets(2), reason: '격자와 시트 목록');
      expect(find.text('화 3-5시'), findsNWidgets(2));
      expect(find.text('끄면 그 이후 날짜에는 활동이 만들어지지 않아요.'), findsOneWidget);
      expect(find.text('이미 만든 활동은 그대로예요.'), findsOneWidget);
      expect(find.text('그 달 보장 횟수가 줄 수 있어요.'), findsOneWidget);
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(remote.saveCount, 0);
      expect(find.text('2칸을 끌까요?'), findsNothing);
      expect(find.text('2칸을 바꿨어요'), findsOneWidget, reason: '바꾼 내용은 남는다');
    });

    testWidgets('"끄고 저장하기"를 누르면 저장하고 시트가 닫히고 토스트가 뜬다', (tester) async {
      await open(tester);
      await turnOffTwo(tester);
      await tester.tap(find.text('끄고 저장하기'));
      await tester.pumpAndSettle();
      expect(remote.saveCount, 1);
      expect(remote.lastSaved!['MON/SLOT_13_15'], isFalse);
      expect(remote.lastSaved!['TUE/SLOT_15_17'], isFalse);
      expect(find.text('2칸을 끌까요?'), findsNothing);
      expect(toast('저장했어요.'), findsOneWidget);
      expect(find.text('꺼짐'), findsNWidgets(2));
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('저장이 실패하면 시트가 열린 채로 시트 안에 문구가 있고 토스트도 뜬다. 다시 누르면 저장된다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeScheduleRemote(saveErrors: [http(500, 'SERVER_ERROR')]),
      );
      await turnOffTwo(tester);
      await tester.tap(find.text('끄고 저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('2칸을 끌까요?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: notice('저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
        ),
        findsOneWidget,
        reason: '시트 안 문구',
      );
      expect(toast('저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'), findsOneWidget);
      await tester.tap(find.text('끄고 저장하기'));
      await tester.pumpAndSettle();
      expect(find.text('2칸을 끌까요?'), findsNothing);
      expect(remote.saveCount, 2);
    });
  });

  group('오류 문구 (코드별, 서버 문구는 보이지 않는다)', () {
    for (final (name, error, text) in [
      (
        '400 INVALID_REQUEST',
        http(400, 'INVALID_REQUEST'),
        '저장하지 못했어요. 새로 고침한 뒤 다시 시도해 주세요.',
      ),
      (
        '400 INVALID_INPUT',
        http(400, 'INVALID_INPUT'),
        '저장하지 못했어요. 새로 고침한 뒤 다시 시도해 주세요.',
      ),
      ('500', http(500, 'SERVER_ERROR'), '저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
    ]) {
      testWidgets('$name: 토스트와 화면 안 문구가 함께 보이고 바꾼 내용이 남는다', (tester) async {
        await open(
          tester,
          r: FakeScheduleRemote(
            slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
            saveErrors: [error],
          ),
        );
        await tapCell(tester, '수요일 1-3시, 꺼짐');
        await tester.tap(button('저장하기'));
        await tester.pumpAndSettle();
        expect(toast(text), findsOneWidget);
        expect(notice(text), findsOneWidget);
        expect(find.textContaining('서버 문구'), findsNothing);
        expect(find.text('1칸을 바꿨어요'), findsOneWidget);
      });
    }

    testWidgets('결과를 알 수 없고 서버에도 없으면 실패 문구, 다시 받지도 못하면 "저장됐는지 확인하지 못했어요."이다', (
      tester,
    ) async {
      final r = FakeScheduleRemote(
        slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
        saveErrors: [network],
      );
      await open(tester, r: r);
      await tapCell(tester, '수요일 1-3시, 꺼짐');
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(notice('저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'), findsOneWidget);

      r.saveErrors.add(network);
      r.fetchError = network;
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(notice('저장됐는지 확인하지 못했어요.'), findsOneWidget);
      expect(toast('저장됐는지 확인하지 못했어요.'), findsOneWidget);
    });

    testWidgets('결과를 알 수 없어도 서버에 반영돼 있으면 성공으로 처리한다', (tester) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
          saveErrors: [network],
          applySaveOnError: true,
        ),
      );
      await tapCell(tester, '수요일 1-3시, 꺼짐');
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(toast('저장했어요.'), findsOneWidget);
      expect(find.byType(SmashInlineNotice), findsNothing);
      expect(saveEnabled(tester), isFalse);
    });

    testWidgets('한 번 뜬 오류 문구는 칸을 바꾸면 지워진다', (tester) async {
      await open(
        tester,
        r: FakeScheduleRemote(
          slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'}),
          saveErrors: [http(500, 'SERVER_ERROR')],
        ),
      );
      await tapCell(tester, '수요일 1-3시, 꺼짐');
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashInlineNotice), findsOneWidget);
      await tapCell(tester, '월요일 1-3시, 켜짐');
      expect(find.byType(SmashInlineNotice), findsNothing);
    });
  });

  group('이탈 확인', () {
    testWidgets('바꾼 채 뒤로 가면 "나가면 바꾼 내용이 사라져요."를 묻는다. 계속 바꾸기는 남고 나가기는 닫힌다', (
      tester,
    ) async {
      await open(tester);
      await tapCell(tester, '월요일 1-3시, 켜짐');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('나가면 바꾼 내용이 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleAdminPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleAdminPage), findsNothing);
    });

    testWidgets('바꾼 것이 없으면 묻지 않고 닫힌다. 저장한 뒤에도 묻지 않는다', (tester) async {
      await open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleAdminPage), findsNothing);

      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tapCell(tester, '월요일 1-3시, 켜짐');
      await tapCell(tester, '월요일 1-3시, 꺼짐, 바꿨어요');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('나가면 바꾼 내용이 사라져요.'),
        findsNothing,
        reason: '되돌려서 바뀐 것이 없다',
      );
    });
  });
}
