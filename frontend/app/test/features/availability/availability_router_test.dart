import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/availability/availability_page.dart';
import 'package:app/features/availability/availability_remote.dart';
import 'package:app/features/home/page/home_need_group_notice.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`로 홈 안내 카드 → 가능 요일 화면 → 제출 → 홈 복귀, 409 처리, 결과를 알 수 없는 오류의 재확인,
/// 조가 정해졌다는 것을 알게 될 때 홈 카드가 사라지는 흐름
void main() {
  setUpAll(loadPretendard);

  late FakeAuthNotifier auth;
  late FakeAvailabilityRemote remote;

  final network = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );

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

  Future<void> start(
    WidgetTester tester, {
    UserInfo? user,
    FakeAvailabilityRemote? r,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeAvailabilityRemote();
    auth = FakeAuthNotifier(
      initial: AuthState(user: user ?? FakeAuthNotifier.fakeUser),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => auth),
          availabilityRemoteProvider.overrideWithValue(remote),
          activityProvider.overrideWith((ref) => FakeActivityNotifier()),
          pollProvider.overrideWith((ref) => FakePollNotifier()),
          transportByActivityProvider.overrideWith(
            (ref, id) => FakeTransportNotifier(),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder cell(String label) => find.bySemanticsLabel(label);
  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  testWidgets('홈 카드(안 냄) → 가능 요일 화면 → 제출 → 홈으로 돌아와 카드가 "냈어요"가 되고 토스트가 보인다', (
    tester,
  ) async {
    await start(tester);
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('가능 요일을 내 주세요'), findsOneWidget);

    await tester.tap(button('가능 요일 제출하기'));
    await tester.pumpAndSettle();
    expect(find.byType(AvailabilityPage), findsOneWidget);
    expect(auth.refreshUserCalls, 1, reason: '진입할 때 내 정보를 다시 받는다');

    await tester.tap(cell('월 1-3시, 선택 안 됨'));
    await tester.tap(cell('수 3-5시, 선택 안 됨'));
    await tester.pump();
    await tester.tap(button('제출하기'));
    await tester.pumpAndSettle();

    expect(remote.lastSubmitted, [1, 6]);
    expect(find.byType(AvailabilityPage), findsNothing);
    expect(find.byType(HomePage), findsOneWidget);
    expect(toast('가능 요일을 제출했어요.'), findsOneWidget);
    expect(find.text('가능 요일을 냈어요'), findsOneWidget);
    expect(find.text('2개 조를 골랐어요. 조가 정해질 때까지 수정할 수 있어요.'), findsOneWidget);
    expect(button('수정하기'), findsOneWidget);
  });

  testWidgets('카드(냄) "수정하기" → 낸 조가 선택되어 있고 "저장하기" → 저장하면 카드의 개수가 바뀐다', (
    tester,
  ) async {
    await start(tester, r: FakeAvailabilityRemote()..mineValue = [1, 2]);
    expect(find.text('2개 조를 골랐어요. 조가 정해질 때까지 수정할 수 있어요.'), findsOneWidget);
    await tester.tap(button('수정하기'));
    await tester.pumpAndSettle();
    expect(cell('월 1-3시, 선택됨'), findsOneWidget);
    expect(cell('월 3-5시, 선택됨'), findsOneWidget);
    await tester.tap(cell('금 3-5시, 선택 안 됨'));
    await tester.pump();
    await tester.tap(button('저장하기'));
    await tester.pumpAndSettle();
    expect(toast('가능 요일을 저장했어요.'), findsOneWidget);
    expect(find.text('3개 조를 골랐어요. 조가 정해질 때까지 수정할 수 있어요.'), findsOneWidget);
  });

  testWidgets('임원도 홈 카드에서 같은 화면으로 낸다', (tester) async {
    await start(tester, user: FakeAuthNotifier.fakeAdmin);
    await tester.tap(button('가능 요일 제출하기'));
    await tester.pumpAndSettle();
    await tester.tap(cell('화 1-3시, 선택 안 됨'));
    await tester.pump();
    await tester.tap(button('제출하기'));
    await tester.pumpAndSettle();
    expect(remote.lastSubmitted, [3]);
    expect(find.text('가능 요일을 냈어요'), findsOneWidget);
  });

  testWidgets('409: 내 정보를 다시 받아 조가 생기고, 화면은 "이미 조가 정해졌어요", 홈으로 돌아가면 카드가 없다', (
    tester,
  ) async {
    await start(
      tester,
      r: FakeAvailabilityRemote(submitErrors: [http(409, 'ALREADY_ASSIGNED')]),
    );
    await tester.tap(button('가능 요일 제출하기'));
    await tester.pumpAndSettle();
    await tester.tap(cell('월 1-3시, 선택 안 됨'));
    await tester.pump();
    // 서버에는 그 사이 조가 정해졌다: 다시 받으면 조 번호가 있다
    auth.nextUser = UserInfo(
      id: 1,
      name: '테스트',
      role: 'MEMBER',
      studentNo: '3',
      groupId: 2,
    );
    final before = auth.refreshUserCalls;
    await tester.tap(button('제출하기'));
    await tester.pumpAndSettle();

    expect(auth.refreshUserCalls, before + 1, reason: '409에서 내 정보를 다시 받는다');
    expect(toast('이미 조가 정해졌어요. 홈에서 내 조를 확인해 주세요.'), findsOneWidget);
    expect(find.text('이미 조가 정해졌어요'), findsOneWidget);
    expect(find.byType(AvailabilityPage), findsOneWidget);

    await tester.tap(button('홈으로 가기'));
    await tester.pumpAndSettle();
    expect(find.byType(AvailabilityPage), findsNothing);
    expect(
      find.byType(NeedGroupNotice),
      findsNothing,
      reason: '조가 생겼으니 안내 카드가 사라진다',
    );
  });

  testWidgets('결과를 알 수 없는 오류: 다시 받아 보니 제출되어 있으면 성공으로 처리하고 홈 카드가 바뀐다', (
    tester,
  ) async {
    await start(
      tester,
      r: FakeAvailabilityRemote(
        submitErrors: [network],
        applySubmitOnError: true,
      ),
    );
    await tester.tap(button('가능 요일 제출하기'));
    await tester.pumpAndSettle();
    await tester.tap(cell('월 1-3시, 선택 안 됨'));
    await tester.pump();
    await tester.tap(button('제출하기'));
    await tester.pumpAndSettle();
    expect(find.byType(AvailabilityPage), findsNothing);
    expect(find.text('가능 요일을 냈어요'), findsOneWidget);
  });

  testWidgets('화면에서 돌아오면 홈 카드의 값을 서버에서 다시 받는다 (제출 없이 나가도)', (tester) async {
    await start(tester);
    remote.calls.clear();
    await tester.tap(button('가능 요일 제출하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(AvailabilityPage), findsNothing);
    expect(
      remote.calls.where((c) => c == 'mine').length,
      greaterThanOrEqualTo(2),
    );
  });
}
