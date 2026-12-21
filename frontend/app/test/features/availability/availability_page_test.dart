import 'dart:ui' show Tristate;

import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/availability/availability_page.dart';
import 'package:app/features/availability/availability_provider.dart';
import 'package:app/features/availability/availability_remote.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 가능 요일 제출 화면: 로딩, 오류, 빈 상태, 이미 조가 있음, 5x2 선택판, 제출 규칙, 코드별 오류(토스트 + 화면 안 문구), 이탈 확인, 성공 뒤 닫힘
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

  late FakeAvailabilityRemote remote;
  late FakeAuthNotifier auth;
  late ProviderContainer container;

  UserInfo member({int? groupId}) => UserInfo(
    id: 1,
    name: '테스트',
    role: 'MEMBER',
    studentNo: '3',
    groupId: groupId,
  );

  /// 홈 대신 "열기" 단추가 있는 바탕 화면에서 가능 요일 화면을 밀어 올린다 (닫힘과 토스트를 보려고)
  Future<void> open(
    WidgetTester tester, {
    FakeAvailabilityRemote? r,
    UserInfo? user,
    double width = 390,
    double height = 1400,
    double scale = 1.0,
    double bottomInset = 0,
    bool settle = true,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeAvailabilityRemote();
    auth = FakeAuthNotifier(initial: AuthState(user: user ?? member()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => auth),
          availabilityRemoteProvider.overrideWithValue(remote),
        ],
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: EdgeInsets.only(bottom: bottomInset),
                  viewPadding: EdgeInsets.only(bottom: bottomInset),
                ),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => const AvailabilityPage(),
                      ),
                    ),
                    child: const Text('열기'),
                  ),
                ),
              ),
            );
          },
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

  Finder cell(String label) => find.bySemanticsLabel(label);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  Finder notice(String text) => find.descendant(
    of: find.byType(SmashInlineNotice),
    matching: find.text(text),
  );

  group('상태', () {
    testWidgets('불러오는 중에는 자리 표시와 안내가 있고 제출 단추가 없다', (tester) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(hangGroups: true),
        settle: false,
      );
      expect(find.bySemanticsLabel('가능 요일 화면을 불러오고 있어요'), findsOneWidget);
      expect(find.byType(SmashBottomBar), findsNothing);
      expect(button('제출하기'), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 다시 시도가 있고 제출 단추는 없다. 다시 시도하면 선택판이 나온다', (
      tester,
    ) async {
      final r = FakeAvailabilityRemote(groupsError: network);
      await open(tester, r: r);
      expect(find.text('가능 요일 화면을 불러오지 못했어요'), findsOneWidget);
      expect(button('제출하기'), findsNothing);
      r.groupsError = null;
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('월요일'), findsOneWidget);
      expect(button('제출하기'), findsOneWidget);
    });

    testWidgets('내 선택만 못 받아도 같은 오류 화면이다 (제출 단추 없음)', (tester) async {
      await open(tester, r: FakeAvailabilityRemote(mineError: network));
      expect(find.text('가능 요일 화면을 불러오지 못했어요'), findsOneWidget);
      expect(button('제출하기'), findsNothing);
    });

    testWidgets('조가 하나도 없으면 안내만 있고 제출 단추가 없다', (tester) async {
      await open(tester, r: FakeAvailabilityRemote(groupsValue: const []));
      expect(find.text('아직 만들어진 조가 없어요'), findsOneWidget);
      expect(find.text('관리자가 조를 만들면 낼 수 있어요.'), findsOneWidget);
      expect(find.byType(SmashBottomBar), findsNothing);
    });

    testWidgets('이미 조가 있는 사용자가 들어오면 선택판 대신 안내와 홈으로 가는 단추가 있다', (tester) async {
      await open(tester, user: member(groupId: 3));
      expect(find.text('이미 조가 정해졌어요'), findsOneWidget);
      expect(find.text('홈에서 내 조를 확인해 주세요.'), findsOneWidget);
      expect(find.text('월요일'), findsNothing);
      expect(find.byType(SmashBottomBar), findsNothing);
      await tester.tap(button('홈으로 가기'));
      await tester.pumpAndSettle();
      expect(find.byType(AvailabilityPage), findsNothing);
    });

    testWidgets('진입 직후 내 정보를 다시 받아 조가 생겼으면 선택판이 안내로 바뀐다', (tester) async {
      await open(tester);
      expect(auth.refreshUserCalls, 1, reason: '진입할 때 한 번');
      expect(find.text('월요일'), findsOneWidget);
      auth.state = auth.state.copyWith(user: member(groupId: 2));
      await tester.pumpAndSettle();
      expect(find.text('이미 조가 정해졌어요'), findsOneWidget);
      expect(find.text('월요일'), findsNothing);
    });
  });

  group('5x2 선택판', () {
    testWidgets('월~금 다섯 줄, 줄마다 1-3시와 3-5시 두 칸이다', (tester) async {
      await open(tester);
      for (final d in ['월', '화', '수', '목', '금']) {
        expect(find.text('$d요일'), findsOneWidget);
      }
      expect(find.text('1-3시'), findsNWidgets(5));
      expect(find.text('3-5시'), findsNWidgets(5));
      expect(cell('월 1-3시, 선택 안 됨'), findsOneWidget);
      expect(cell('금 3-5시, 선택 안 됨'), findsOneWidget);
    });

    testWidgets('칸을 누르면 선택과 해제가 되고, 스크린리더에는 선택 상태가 전달된다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      await tester.tap(cell('화 3-5시, 선택 안 됨'));
      await tester.pump();
      expect(cell('화 3-5시, 선택됨'), findsOneWidget);
      expect(
        tester.getSemantics(cell('화 3-5시, 선택됨')).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        tester.getSemantics(cell('월 1-3시, 선택 안 됨')).flagsCollection.isSelected,
        Tristate.isFalse,
      );
      await tester.tap(cell('화 3-5시, 선택됨'));
      await tester.pump();
      expect(cell('화 3-5시, 선택 안 됨'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('선택한 칸은 색뿐 아니라 체크 아이콘으로도 구분된다', (tester) async {
      await open(tester);
      expect(find.byIcon(Icons.check), findsNothing);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('만들어지지 않은 칸은 "만들어지지 않았어요"로 흐리게 보이고 누를 수 없다', (tester) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(
          groupsValue: availabilityGroups(skip: {2, 5}),
        ),
      );
      expect(find.text('만들어지지 않았어요'), findsNWidgets(2));
      expect(cell('월 3-5시, 만들어지지 않았어요'), findsOneWidget);
      await tester.tap(cell('월 3-5시, 만들어지지 않았어요'));
      await tester.pump();
      expect(find.text('0개 선택했어요'), findsOneWidget);
    });

    testWidgets('선택 개수가 "N개 선택했어요"로 바뀐다', (tester) async {
      await open(tester);
      expect(find.text('0개 선택했어요'), findsOneWidget);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.tap(cell('수 3-5시, 선택 안 됨'));
      await tester.pump();
      expect(find.text('2개 선택했어요'), findsOneWidget);
    });

    testWidgets('위쪽 안내와 도움말', (tester) async {
      await open(tester);
      expect(
        find.text('조는 학기마다 새로 정해요. 참여할 수 있는 조를 모두 골라 주세요.'),
        findsOneWidget,
      );
      expect(find.text('많이 고를수록 조를 정하기 쉬워요.'), findsOneWidget);
      expect(find.text('가능 요일 제출'), findsOneWidget, reason: '앱바 제목');
    });

    testWidgets('칸의 터치 높이는 44 이상이다', (tester) async {
      await open(tester);
      for (final c in find.byType(SmashPressable).evaluate()) {
        final rect = tester.getRect(find.byWidget(c.widget));
        expect(rect.height, greaterThanOrEqualTo(43.5));
      }
    });
  });

  group('제출 단추', () {
    testWidgets('처음에는 "제출하기"이고 아무것도 안 골랐으면 꺼져 있다. 고르면 켜진다', (tester) async {
      await open(tester);
      expect(tester.widget<SmashButton>(button('제출하기')).onPressed, isNull);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      expect(tester.widget<SmashButton>(button('제출하기')).onPressed, isNotNull);
    });

    testWidgets('이미 낸 적이 있으면 "저장하기"이고, 변경이 없으면 꺼지고 바꾸면 켜진다', (tester) async {
      await open(tester, r: FakeAvailabilityRemote()..mineValue = [1, 4]);
      expect(button('제출하기'), findsNothing);
      expect(tester.widget<SmashButton>(button('저장하기')).onPressed, isNull);
      expect(cell('월 1-3시, 선택됨'), findsOneWidget, reason: '서버의 선택이 채워진다');
      await tester.tap(cell('금 3-5시, 선택 안 됨'));
      await tester.pump();
      expect(tester.widget<SmashButton>(button('저장하기')).onPressed, isNotNull);
    });

    testWidgets('단추는 공용 하단 막대 안에 있고 안전 영역 위에 온전히 있다', (tester) async {
      await open(tester, height: 844, bottomInset: 34);
      final bar = find.byType(SmashBottomBar);
      expect(bar, findsOneWidget);
      final rect = tester.getRect(button('제출하기'));
      expect(rect.bottom, lessThanOrEqualTo(844 - 34 - 16 + 0.5));
      expect(tester.getRect(bar).bottom, 844);
    });
  });

  group('제출', () {
    testWidgets('성공: 화면이 닫히고 "가능 요일을 제출했어요." 토스트, 홈 카드의 값이 바로 바뀐다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.tap(cell('수 3-5시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(remote.lastSubmitted, [1, 6]);
      expect(find.byType(AvailabilityPage), findsNothing);
      expect(toast('가능 요일을 제출했어요.'), findsOneWidget);
      final summary = container.read(availabilitySummaryProvider);
      expect(summary.submitted, isTrue);
      expect(summary.count, 2);
    });

    testWidgets('이미 낸 것을 바꿔 저장하면 "가능 요일을 저장했어요."', (tester) async {
      await open(tester, r: FakeAvailabilityRemote()..mineValue = [1]);
      await tester.tap(cell('화 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(toast('가능 요일을 저장했어요.'), findsOneWidget);
      expect(find.byType(AvailabilityPage), findsNothing);
    });

    testWidgets('제출 중에는 단추가 처리 중이고 칸을 바꿀 수 없다', (tester) async {
      await open(tester, r: FakeAvailabilityRemote(hangSubmit: true));
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pump();
      expect(
        tester.widget<SmashButton>(find.byType(SmashButton).last).isLoading,
        isTrue,
      );
      await tester.tap(cell('화 1-3시, 선택 안 됨'));
      await tester.pump();
      expect(find.text('1개 선택했어요'), findsOneWidget);
    });

    for (final (error, text) in [
      (http(403, 'NOT_ACTIVE'), '활동 중인 부원만 가능 요일을 낼 수 있어요.'),
      (http(404, 'RESOURCE_NOT_FOUND'), '조를 찾을 수 없어요. 새로 고침해 주세요.'),
      (http(400, 'INVALID_REQUEST'), '가능 요일을 제출하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
      (http(500, 'X'), '가능 요일을 제출하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
    ]) {
      testWidgets('오류 "$text": 토스트와 화면 안 문구가 함께 보이고 화면은 그대로다', (tester) async {
        await open(tester, r: FakeAvailabilityRemote(submitErrors: [error]));
        await tester.tap(cell('월 1-3시, 선택 안 됨'));
        await tester.pump();
        await tester.tap(button('제출하기'));
        await tester.pumpAndSettle();
        expect(toast(text), findsOneWidget);
        expect(notice(text), findsOneWidget);
        expect(find.byType(AvailabilityPage), findsOneWidget);
        expect(
          cell('월 1-3시, 선택됨'),
          findsOneWidget,
          reason: '선택이 남아 다시 시도할 수 있다',
        );
      });
    }

    testWidgets('404이면 조 목록을 다시 받는다', (tester) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(
          submitErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      remote.calls.clear();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(remote.calls.where((c) => c == 'groups'), isNotEmpty);
    });

    testWidgets('409: 토스트, 내 정보를 다시 받음, 화면이 "이미 조가 정해졌어요"로 바뀐다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(
          submitErrors: [http(409, 'ALREADY_ASSIGNED')],
        ),
      );
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      final before = auth.refreshUserCalls;
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(toast('이미 조가 정해졌어요. 홈에서 내 조를 확인해 주세요.'), findsOneWidget);
      expect(auth.refreshUserCalls, before + 1);
      expect(find.text('이미 조가 정해졌어요'), findsOneWidget);
      expect(find.text('월요일'), findsNothing);
      expect(button('제출하기'), findsNothing);
      expect(
        find.text('이미 조가 정해졌어요. 홈에서 내 조를 확인해 주세요.'),
        findsNWidgets(2),
        reason: '토스트와 화면 안 문구',
      );
    });

    testWidgets('결과를 알 수 없고 다시 받아 보니 같으면 성공으로 처리해 닫힌다', (tester) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(
          submitErrors: [network],
          applySubmitOnError: true,
        ),
      );
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(find.byType(AvailabilityPage), findsNothing);
      expect(toast('가능 요일을 제출했어요.'), findsOneWidget);
    });

    testWidgets('결과를 알 수 없고 다시 받아 보니 다르면 실패 문구이다', (tester) async {
      await open(tester, r: FakeAvailabilityRemote(submitErrors: [network]));
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(notice('가능 요일을 제출하지 못했어요. 잠시 뒤 다시 시도해 주세요.'), findsOneWidget);
      expect(find.byType(AvailabilityPage), findsOneWidget);
    });

    testWidgets('결과를 알 수 없고 다시 받지도 못하면 "제출됐는지 확인하지 못했어요."', (tester) async {
      final r = FakeAvailabilityRemote(submitErrors: [network]);
      await open(tester, r: r);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      r.mineError = network;
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(toast('제출됐는지 확인하지 못했어요.'), findsOneWidget);
      expect(notice('제출됐는지 확인하지 못했어요.'), findsOneWidget);
    });

    testWidgets('오류 문구는 새로 고르면 지워진다', (tester) async {
      await open(
        tester,
        r: FakeAvailabilityRemote(submitErrors: [http(500, 'X')]),
      );
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashInlineNotice), findsOneWidget);
      await tester.tap(cell('화 1-3시, 선택 안 됨'));
      await tester.pump();
      expect(find.byType(SmashInlineNotice), findsNothing);
    });
  });

  group('나가기 보호', () {
    testWidgets('서버 값과 다르게 고른 채 뒤로 가면 "나가면 선택이 사라져요."를 묻는다', (tester) async {
      await open(tester);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나가면 선택이 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 고르기'));
      await tester.pumpAndSettle();
      expect(find.byType(AvailabilityPage), findsOneWidget);
    });

    testWidgets('"나가기"를 누르면 닫힌다', (tester) async {
      await open(tester);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(AvailabilityPage), findsNothing);
    });

    testWidgets('바꾼 것이 없으면 확인 없이 닫힌다', (tester) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나가면 선택이 사라져요.'), findsNothing);
      expect(find.byType(AvailabilityPage), findsNothing);
    });

    testWidgets('고른 뒤 다시 해제해서 서버 값과 같아지면 확인 없이 닫힌다', (tester) async {
      await open(tester);
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(cell('월 1-3시, 선택됨'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(AvailabilityPage), findsNothing);
    });
  });

  group('임원', () {
    testWidgets('임원도 같은 선택판과 제출 단추를 쓴다', (tester) async {
      await open(
        tester,
        user: UserInfo(id: 2, name: '임원', role: 'ADMIN', studentNo: '1'),
      );
      await tester.tap(cell('월 1-3시, 선택 안 됨'));
      await tester.pump();
      await tester.tap(button('제출하기'));
      await tester.pumpAndSettle();
      expect(remote.lastSubmitted, [1]);
      expect(toast('가능 요일을 제출했어요.'), findsOneWidget);
    });
  });

  group('디자인 규칙', () {
    testWidgets('옛 어두운 테마 색을 쓰지 않는다 (바탕은 밝은 새 바탕)', (tester) async {
      await open(tester);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, SmashColors.background);
    });
  });
}
