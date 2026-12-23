import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/availability/availability_remote.dart';
import 'package:app/features/dues_member/dues_member_card.dart';
import 'package:app/features/dues_member/dues_member_models.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:app/features/settlement/settlement_toss.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 홈의 회비 카드: 위치, 표시 규칙, 단추 동작, 새로고침(진입, 당겨서, 복귀), 스크린리더
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late FakeMyDuesRemote remote;
  late List<Uri> launched;
  var tossOpens = true;
  String? copied;

  Future<void> open(
    WidgetTester tester, {
    FakeMyDuesRemote? dues,
    bool withPoll = false,
    double width = 360,
  }) async {
    remote = dues ?? FakeMyDuesRemote(rounds: [fakeDuesRound()]);
    launched = [];
    tossOpens = true;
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
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myDuesRemoteProvider.overrideWithValue(remote),
          tossLauncherProvider.overrideWithValue((uri) async {
            launched.add(uri);
            return tossOpens;
          }),
          semesterCurrentRemoteProvider.overrideWithValue(
            FakeSemesterCurrentRemote.inSemester(),
          ),
          authProvider.overrideWith(
            (ref) => FakeAuthNotifier(
              initial: AuthState(user: galleryMemberWithGroup),
            ),
          ),
          availabilityRemoteProvider.overrideWithValue(
            FakeAvailabilityRemote(),
          ),
          activityProvider.overrideWith((ref) => FakeActivityNotifier()),
          pollProvider.overrideWith(
            (ref) => FakePollNotifier(
              PollState(
                polls: withPoll
                    ? [galleryPoll(id: 1, title: '회식 메뉴 정하기')]
                    : const [],
              ),
            ),
          ),
          transportByActivityProvider.overrideWith(
            (ref, id) => FakeTransportNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: Scaffold(
            body: HomeTabView(clock: () => DateTime(2026, 12, 22)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);

  group('표시 규칙', () {
    testWidgets('회차가 없으면 구역과 카드가 없다', (tester) async {
      await open(tester, dues: FakeMyDuesRemote());
      expect(find.byType(MyDuesCard), findsNothing);
      expect(find.text('회비'), findsNothing);
    });

    testWidgets('받지 못하면 홈은 그대로이고 카드만 없다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(currentErrors: [Exception('x')]),
      );
      expect(find.byType(MyDuesCard), findsNothing);
      expect(find.text('안녕하세요, 테스트 님'), findsOneWidget);
    });

    testWidgets('카드는 투표 구역 아래에 있다', (tester) async {
      await open(tester, withPoll: true);
      final poll = tester.getTopLeft(find.text('진행 중인 투표')).dy;
      final dues = tester.getTopLeft(find.byType(MyDuesCard)).dy;
      expect(dues, greaterThan(poll));
      expect(tester.getTopLeft(find.text('회식 메뉴 정하기')).dy, lessThan(dues));
    });

    testWidgets('이름, 금액, 기한(D-day), 기간, 풀이가 보인다', (tester) async {
      await open(tester);
      expect(find.text('12월 회비'), findsOneWidget);
      expect(find.text('13,000원'), findsOneWidget);
      expect(find.text('납부 기한 12월 24일 (D-2)'), findsOneWidget);
      expect(find.text('기간 12월 1일 ~ 12월 31일, 4회'), findsOneWidget);
      expect(find.text('기본 행사비 5,000원 + 체육관비 2,000원 × 4회'), findsOneWidget);
      expect(find.text('아직 송금 전이에요'), findsOneWidget);
    });

    testWidgets('금액이 다르면 풀이가 없다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(rounds: [fakeDuesRound(amount: 12000)]),
      );
      expect(find.text('12,000원'), findsOneWidget);
      expect(find.textContaining('기본 행사비'), findsNothing);
    });

    testWidgets('기한이 지나면 "납부 기한이 지났어요"가 강조색이다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(rounds: [fakeDuesRound(overdue: true)]),
      );
      final label = tester.widget<Text>(find.text('납부 기한이 지났어요'));
      expect(label.style?.color, SmashColors.danger);
      expect(find.textContaining('(D-'), findsNothing);
    });

    testWidgets('1차는 안내 문구가 바뀌고, 되돌려짐은 위에 안내가 붙는다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [fakeDuesRound(level: MyDuesLevel.opened, reverted: true)],
        ),
      );
      expect(find.text('송금하셨다면 "송금했어요"를 눌러 주세요'), findsOneWidget);
      expect(find.text('입금이 확인되지 않았어요. 다시 확인해 주세요.'), findsOneWidget);
    });

    testWidgets('회차 2개는 기한이 빠른 것이 위', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [
            fakeDuesRound(
              id: 2,
              name: '1월 회비',
              dueDate: DateTime(2026, 12, 30),
            ),
            fakeDuesRound(id: 1),
          ],
        ),
      );
      expect(find.byType(MyDuesCard), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('12월 회비')).dy,
        lessThan(tester.getTopLeft(find.text('1월 회비')).dy),
      );
    });

    testWidgets('계좌가 없으면 안내만 있고 단추가 없다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(rounds: [fakeDuesRound(account: null)]),
      );
      expect(find.text('조장이 아직 계좌를 등록하지 않았어요.'), findsOneWidget);
      expect(button('토스로 송금하기'), findsNothing);
      expect(button('계좌번호 복사'), findsNothing);
      expect(button('송금했어요'), findsNothing);
    });

    testWidgets('은행 이름을 바꿀 수 없으면 토스 단추만 없다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [fakeDuesRound(account: fakeDuesAccountUnknownBank)],
        ),
      );
      expect(button('토스로 송금하기'), findsNothing);
      expect(button('계좌번호 복사'), findsOneWidget);
      expect(button('송금했어요'), findsOneWidget);
    });
  });

  group('단추 동작', () {
    testWidgets('계좌 복사: 클립보드와 opened (토스 단추가 없어도 한다)', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [fakeDuesRound(account: fakeDuesAccountUnknownBank)],
        ),
      );
      await tester.tap(button('계좌번호 복사'));
      await tester.pumpAndSettle();
      expect(copied, '000-000-000000');
      expect(remote.openedCalls, [1]);
      expect(find.text('계좌번호를 복사했어요.'), findsOneWidget);
    });

    testWidgets('토스 열기: 열렸으면 opened', (tester) async {
      await open(tester);
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(launched.single.queryParameters['bank'], '기업');
      expect(remote.openedCalls, [1]);
    });

    testWidgets('토스 열기 실패: opened 없음과 안내', (tester) async {
      await open(tester);
      tossOpens = false;
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(remote.openedCalls, isEmpty);
      expect(find.text('토스를 열 수 없어요. 계좌번호를 복사해서 송금해 주세요.'), findsOneWidget);
    });

    testWidgets('opened가 실패해도 송금은 막지 않고 한 번 더 부른다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [fakeDuesRound()],
          openedErrors: [Exception('x')],
        ),
      );
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(launched, hasLength(1));
      expect(remote.openedCalls, [1, 1]);
    });

    testWidgets('송금했어요: 시트를 거치고, 아직이에요면 서버에 알리지 않는다', (tester) async {
      await open(tester);
      await tester.tap(button('송금했어요'));
      await tester.pumpAndSettle();
      expect(remote.confirmCalls, isEmpty);
      await tester.tap(button('아직이에요'));
      await tester.pumpAndSettle();
      expect(remote.confirmCalls, isEmpty);
      expect(find.byType(MyDuesCard), findsOneWidget);
    });

    testWidgets('송금했어요: 확인하면 confirm, 목록을 다시 받아 카드가 사라지고 안내한다', (tester) async {
      await open(tester);
      final before = remote.currentCalls;
      await tester.tap(button('송금했어요'));
      await tester.pumpAndSettle();
      await tester.tap(button('송금했어요').last);
      await tester.pumpAndSettle();
      expect(remote.confirmCalls, [1]);
      expect(remote.currentCalls, greaterThan(before));
      expect(find.byType(MyDuesCard), findsNothing);
      expect(find.text('송금 확인이 끝났어요.'), findsOneWidget);
    });

    testWidgets('송금했어요 실패: 시트 안에 문구가 보이고 다시 누를 수 있다', (tester) async {
      await open(
        tester,
        dues: FakeMyDuesRemote(
          rounds: [fakeDuesRound()],
          confirmErrors: [Exception('x')],
        ),
      );
      await tester.tap(button('송금했어요'));
      await tester.pumpAndSettle();
      await tester.tap(button('송금했어요').last);
      await tester.pumpAndSettle();
      expect(find.text('확인하지 못했어요. 잠시 뒤 다시 눌러 주세요.'), findsOneWidget);
      await tester.tap(button('송금했어요').last);
      await tester.pumpAndSettle();
      expect(remote.confirmCalls, [1, 1]);
      expect(find.byType(MyDuesCard), findsNothing);
    });
  });

  group('새로고침', () {
    testWidgets('앱 복귀(토스에서 돌아옴)에 다시 받는다', (tester) async {
      await open(tester);
      final before = remote.currentCalls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(remote.currentCalls, before + 1);
    });

    testWidgets('당겨서 새로고침에 다시 받는다', (tester) async {
      await open(tester);
      final before = remote.currentCalls;
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 600),
        1000,
      );
      await tester.pumpAndSettle();
      expect(remote.currentCalls, before + 1);
    });
  });

  group('스크린리더', () {
    testWidgets('계좌 정보는 한 덩어리로 읽히고 단추는 각각 이름이 있다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(
        find.bySemanticsLabel('은행 기업은행, 예금주 가나다, 계좌번호 000-000-000000'),
        findsOneWidget,
      );
      for (final l in ['토스로 송금하기', '계좌번호 복사', '송금했어요']) {
        expect(find.bySemanticsLabel(RegExp('^12월 회비 $l')), findsOneWidget);
      }
      handle.dispose();
    });
  });
}
