import 'dart:async';
import 'dart:io';

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_settlement.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/settlement/settlement_create_form.dart';
import 'package:app/features/settlement/settlement_model.dart';
import 'package:app/features/settlement/settlement_page.dart';
import 'package:app/features/settlement/settlement_provider.dart';
import 'package:app/features/settlement/settlement_toss.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 택시 정산 화면: 등록(정산 시작하기), 결제자 화면, 탑승자 화면, 오류 (가짜 정산 상태, 서버 호출은 settlement_provider_test)
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  TransportGroupInfo taxiGroup({int people = 4}) => TransportGroupInfo(
    groupId: 3,
    groupNumber: 2,
    members: [
      TransportMemberInfo(userId: 1, name: '테스트'),
      TransportMemberInfo(userId: 5, name: '김하늘'),
      TransportMemberInfo(userId: 6, name: '박바다'),
      TransportMemberInfo(userId: 7, name: '이구름'),
    ].take(people).toList(),
  );

  SettlementPayment rider(int id, String name, {bool paid = false}) =>
      SettlementPayment(
        userId: id,
        userName: name,
        isPaid: paid,
        paidAt: paid ? '2026-12-09T14:30' : null,
      );

  SettlementInfo payerInfo({int paid = 0}) => SettlementInfo(
    id: 7,
    payerName: '테스트',
    payerUserId: 1,
    totalAmount: 12000,
    amountPerPerson: 3000,
    accountBank: '국민은행',
    accountNumber: '123456-01-234567',
    payments: [
      rider(5, '김하늘', paid: paid >= 1),
      rider(6, '박바다', paid: paid >= 2),
      rider(7, '이구름', paid: paid >= 3),
    ],
  );

  SettlementInfo riderInfo({
    bool confirmed = false,
    String bank = '국민은행',
    String number = '123456-01-234567',
  }) => SettlementInfo(
    id: 8,
    payerName: '김하늘',
    payerUserId: 5,
    totalAmount: 12000,
    amountPerPerson: 3000,
    accountBank: bank,
    accountNumber: number,
    payments: [
      rider(1, '테스트', paid: confirmed),
      rider(6, '박바다', paid: true),
      rider(7, '이구름'),
    ],
  );

  late FakeSettlementNotifier fake;
  final copied = <String>[];
  final launched = <Uri>[];

  Future<void> open(
    WidgetTester tester, {
    SettlementState state = const SettlementState(phase: SettlementPhase.none),
    int people = 4,
    List<TransportGroupInfo>? groups,
    SettlementPagePreset? preset,
    Size size = const Size(390, 1800),
    double scale = 1.0,
    int myId = 1,
    Future<SettlementCreateResult> Function(
      FakeSettlementNotifier,
      SettlementInput,
    )?
    onCreate,
    Future<SettlementToggleResult> Function(FakeSettlementNotifier, int)?
    onToggle,
    Future<SettlementDeleteResult> Function(FakeSettlementNotifier)? onDelete,
    Widget Function(Widget page)? wrap,
    bool settle = true,
    TossLauncher? launcher,
  }) async {
    copied.clear();
    launched.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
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
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget page = SettlementPage(activityId: 1, groupId: 3, preset: preset);
    if (wrap != null) page = wrap(page);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: UserInfo(
                  id: myId,
                  name: '나',
                  role: 'MEMBER',
                  studentNo: '1',
                  groupId: 1,
                ),
              ),
            ),
          ),
          tossLauncherProvider.overrideWithValue(
            launcher ??
                (uri) async {
                  launched.add(uri);
                  return true;
                },
          ),
          transportByActivityProvider.overrideWith(
            (r, id) =>
                FakeTransportNotifier(groups ?? [taxiGroup(people: people)]),
          ),
          settlementProvider.overrideWith(
            (r, key) => fake = FakeSettlementNotifier(
              key,
              initial: state,
              people: people,
              onCreate: onCreate,
              onToggle: onToggle,
              onDelete: onDelete,
              riders: [
                for (final m in taxiGroup(people: people).members)
                  if (m.userId != 1) rider(m.userId, m.name),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(),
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
                  onPressed: () => Navigator.of(
                    context,
                  ).push<void>(MaterialPageRoute(builder: (_) => page)),
                  child: const Text('열기'),
                ),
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
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
  }

  Finder text(String t) => find.text(t);
  Finder button(String label) => find.widgetWithText(SmashButton, label);

  Future<void> fillValid(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).at(0), '12000');
    await tester.pump();
    await tester.tap(find.widgetWithText(SmashChip, '국민은행'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(1), '123456-01-234567');
    await tester.pump();
  }

  Future<void> tapRegister(WidgetTester tester) async {
    await tester.ensureVisible(button('등록하기'));
    await tester.tap(button('등록하기'));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  group('정산 시작하기 (정산이 없고 내가 탑승자)', () {
    testWidgets('구성: 호차와 탑승자, 안내, 총액, 은행 선택칩, 계좌번호, 알림(기본 켬), 등록하기', (
      tester,
    ) async {
      await open(tester);
      expect(text('2호차 탑승자 4명'), findsOneWidget);
      for (final n in ['테스트', '김하늘', '박바다', '이구름']) {
        expect(text(n), findsOneWidget);
      }
      expect(
        text('택시비를 낸 사람이 등록해 주세요. 등록한 사람이 결제자가 되어 나머지 탑승자에게 송금을 요청해요.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(SmashTextField, '택시비 총액'), findsOneWidget);
      expect(find.widgetWithText(SmashTextField, '계좌번호'), findsOneWidget);
      for (final bank in ['국민은행', '신한은행', '카카오뱅크', '직접 입력']) {
        expect(find.widgetWithText(SmashChip, bank), findsOneWidget);
      }
      final sw = tester.widget<SmashSwitchRow>(find.byType(SmashSwitchRow));
      expect(sw.value, isTrue, reason: '알림 기본값은 켬');
      expect(sw.label, '탑승자에게 알림 보내기');
      expect(button('등록하기'), findsOneWidget);
    });

    testWidgets('총액을 쓰면 천 단위 구분이 들어가고 1인당 약 금액이 보인다 (서버와 같은 내림)', (
      tester,
    ) async {
      await open(tester);
      expect(text('총액을 입력하면 1인당 금액을 계산해 보여 드려요.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '12000');
      await tester.pump();
      expect(text('12,000'), findsOneWidget);
      expect(text('1인당 약 3,000원'), findsOneWidget);
      expect(text('총액을 결제자를 포함한 탑승자 4명으로 나눈 금액이에요.'), findsOneWidget);
      expect(find.textContaining('내림'), findsNothing);
    });

    testWidgets('나누어떨어지지 않으면 "나누어떨어지지 않아 내림해요."가 붙는다', (tester) async {
      await open(tester, people: 3);
      await tester.enterText(find.byType(TextField).at(0), '10000');
      await tester.pump();
      expect(text('1인당 약 3,333원'), findsOneWidget);
      expect(text('나누어떨어지지 않아 내림해요.'), findsOneWidget);
    });

    testWidgets('총액이 0이면 계산을 보이지 않는다', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).at(0), '0');
      await tester.pump();
      expect(find.textContaining('1인당 약'), findsNothing);
    });

    testWidgets('계좌번호에는 숫자와 하이픈만 들어간다', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).at(1), 'ab12 3-4x');
      await tester.pump();
      expect(find.text('123-4'), findsOneWidget);
    });

    testWidgets('입력이 틀리면 칸 아래에 알리고 확인 시트도 서버 호출도 없다', (tester) async {
      await open(tester);
      await tapRegister(tester);
      expect(text('택시비 총액을 입력해 주세요.'), findsOneWidget);
      expect(text('입금 받을 은행을 골라 주세요.'), findsOneWidget);
      expect(text('계좌번호를 입력해 주세요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.createCalls, isEmpty);
    });

    for (final (label, total, expected) in [
      ('0원', '0', '1원 이상 입력해 주세요.'),
      ('상한 초과', '1000001', '1,000,000원 이하로 입력해 주세요.'),
    ]) {
      testWidgets('총액 $label: "$expected"', (tester) async {
        await open(tester);
        await fillValid(tester);
        await tester.enterText(find.byType(TextField).at(0), total);
        await tester.pump();
        await tapRegister(tester);
        expect(text(expected), findsOneWidget);
        expect(fake.createCalls, isEmpty);
      });
    }

    testWidgets('계좌번호가 짧거나 길면 다시 확인하라고 한다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tester.enterText(find.byType(TextField).at(1), '12345');
      await tester.pump();
      await tapRegister(tester);
      expect(text('계좌번호를 다시 확인해 주세요.'), findsOneWidget);
      expect(fake.createCalls, isEmpty);
    });

    testWidgets('직접 입력을 고르면 은행 이름 칸이 생기고, 비어 있으면 안내한다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tester.tap(find.widgetWithText(SmashChip, '직접 입력'));
      await tester.pump();
      expect(find.widgetWithText(SmashTextField, '은행 이름'), findsOneWidget);
      await tapRegister(tester);
      expect(text('은행 이름을 입력해 주세요.'), findsOneWidget);
    });

    testWidgets('입력을 고치면 그 칸의 오류가 사라진다', (tester) async {
      await open(tester);
      await tapRegister(tester);
      await tester.enterText(find.byType(TextField).at(0), '5000');
      await tester.pump();
      expect(text('택시비 총액을 입력해 주세요.'), findsNothing);
    });

    testWidgets('확인 시트: 보내는 값을 모두 보이고 고칠 수 없다고 알린다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tapRegister(tester);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('이대로 등록할까요?'), findsOneWidget);
      expect(text('12,000원'), findsOneWidget);
      expect(text('4명 (결제자 포함)'), findsOneWidget);
      expect(text('3,000원'), findsOneWidget);
      expect(text('국민은행 123456-01-234567'), findsOneWidget);
      expect(text('탑승자에게 보내요'), findsOneWidget);
      expect(
        text('등록한 뒤에는 고칠 수 없어요. 잘못 등록했다면 삭제하고 다시 등록해야 해요.'),
        findsOneWidget,
      );
      expect(fake.createCalls, isEmpty, reason: '아직 보내지 않았다');
    });

    testWidgets('확인 시트: 나누어떨어지지 않으면 내림 안내, 알림을 끄면 "보내지 않아요"', (tester) async {
      await open(tester, people: 3);
      await fillValid(tester);
      await tester.enterText(find.byType(TextField).at(0), '10000');
      await tester.tap(find.byType(SmashSwitchRow));
      await tester.pump();
      await tapRegister(tester);
      expect(text('3,333원'), findsOneWidget);
      expect(text('나누어떨어지지 않아 내림해요.'), findsWidgets);
      expect(text('보내지 않아요'), findsOneWidget);
    });

    testWidgets('"돌아가기"는 아무것도 보내지 않고 입력이 그대로이다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tapRegister(tester);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.createCalls, isEmpty);
      expect(find.text('12,000'), findsOneWidget);
    });

    testWidgets('"등록하기"를 확인하면 입력한 값 그대로 한 번 등록한다 (총액은 숫자, 계좌는 앞뒤 공백 없이)', (
      tester,
    ) async {
      await open(tester);
      await fillValid(tester);
      await tapRegister(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('등록하기'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.createCalls, hasLength(1));
      final c = fake.createCalls.single;
      expect(c.totalAmount, 12000);
      expect(c.bank, '국민은행');
      expect(c.account, '123456-01-234567');
      expect(c.notify, isTrue);
    });

    testWidgets('직접 입력한 은행과 알림 끔도 그대로 보낸다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tester.tap(find.widgetWithText(SmashChip, '직접 입력'));
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(SmashTextField, '은행 이름'),
          matching: find.byType(TextField),
        ),
        '새마을금고',
      );
      await tester.tap(find.byType(SmashSwitchRow));
      await tester.pump();
      await tapRegister(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('등록하기'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.createCalls.single.bank, '새마을금고');
      expect(fake.createCalls.single.notify, isFalse);
    });

    testWidgets('등록에 성공하면 결제자 화면이 되고 안내가 뜬다 (알림을 보냈다고)', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tapRegister(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('등록하기'),
        ),
      );
      await tester.pumpAndSettle();
      expect(text('정산을 등록하고 탑승자에게 알림을 보냈어요.'), findsOneWidget);
      expect(text('탑승자별 확인'), findsOneWidget);
      expect(text('정산 삭제'), findsOneWidget);
    });

    testWidgets('알림을 껐으면 안내가 "정산을 등록했어요."이다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tester.tap(find.byType(SmashSwitchRow));
      await tester.pump();
      await tapRegister(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('등록하기'),
        ),
      );
      await tester.pumpAndSettle();
      expect(text('정산을 등록했어요.'), findsOneWidget);
    });

    for (final (result, message) in [
      (SettlementCreateResult.alreadyExisted, '이미 정산이 등록됐어요. 등록된 정산을 보여 드려요.'),
      (SettlementCreateResult.invalid, '입력한 내용을 확인해 주세요.'),
      (SettlementCreateResult.groupGone, '호차를 찾을 수 없어요. 홈에서 다시 확인해 주세요.'),
      (
        SettlementCreateResult.failed,
        '정산을 등록하지 못했어요. 다시 등록하면 먼저 이미 등록됐는지 확인해요.',
      ),
    ]) {
      testWidgets('등록 결과 $result: "$message"', (tester) async {
        await open(tester, onCreate: (self, input) async => result);
        await fillValid(tester);
        await tapRegister(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(SmashSheetFrame),
            matching: button('등록하기'),
          ),
        );
        await tester.pumpAndSettle();
        expect(text(message), findsOneWidget);
      });
    }

    testWidgets('등록하는 동안 입력과 버튼이 잠긴다', (tester) async {
      await open(
        tester,
        state: const SettlementState(
          phase: SettlementPhase.none,
          submitting: true,
        ),
        preset: const SettlementPagePreset(
          total: '12,000',
          bank: '국민은행',
          account: '123456-01-234567',
        ),
        settle: false,
      );
      expect(tester.widget<SmashButton>(button('등록하기')).onPressed, isNull);
      expect(tester.widget<SmashButton>(button('등록하기')).isLoading, isTrue);
      for (final field in tester.widgetList<SmashTextField>(
        find.byType(SmashTextField),
      )) {
        expect(field.enabled, isFalse);
      }
      expect(
        tester.widget<SmashSwitchRow>(find.byType(SmashSwitchRow)).onChanged,
        isNull,
      );
      expect(
        tester
            .widget<SmashChip>(find.widgetWithText(SmashChip, '국민은행'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('등록하는 동안 뒤로 가기는 막히고 안내만 보인다', (tester) async {
      await open(
        tester,
        state: const SettlementState(
          phase: SettlementPhase.none,
          submitting: true,
        ),
        settle: false,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(SettlementPage), findsOneWidget);
      expect(text('정산을 등록하는 중이에요. 잠시만 기다려 주세요.'), findsOneWidget);
    });

    testWidgets('입력 중 보호: 입력이 없으면 바로 나가고, 있으면 확인을 거친다', (tester) async {
      await open(tester);
      await back(tester);
      expect(find.byType(SettlementPage), findsNothing);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '5');
      await tester.pump();
      await back(tester);
      expect(find.byType(SmashDialog), findsOneWidget);
      expect(text('나갈까요?'), findsOneWidget);
      await tester.tap(button('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SettlementPage), findsOneWidget);
      await back(tester);
      await tester.tap(button('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(SettlementPage), findsNothing);
      expect(fake.createCalls, isEmpty);
    });

    testWidgets('알림 스위치만 바꿔도 입력이 바뀐 것이다 (나가기 확인)', (tester) async {
      await open(tester);
      await tester.tap(find.byType(SmashSwitchRow));
      await tester.pump();
      await back(tester);
      expect(find.byType(SmashDialog), findsOneWidget);
    });

    testWidgets('등록에 성공한 뒤에는 확인 없이 나갈 수 있다', (tester) async {
      await open(tester);
      await fillValid(tester);
      await tapRegister(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('등록하기'),
        ),
      );
      await tester.pumpAndSettle();
      await back(tester);
      expect(find.byType(SmashDialog), findsNothing);
      expect(find.byType(SettlementPage), findsNothing);
    });

    testWidgets('호차 이름이 많아도 넘치지 않는다 (폭 320, 글자 2.0)', (tester) async {
      await open(tester, size: const Size(320, 800), scale: 2.0);
      await fillValid(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('결제자 화면', () {
    testWidgets('요약: 총액, 1인당 금액, 받을 금액, 확인한 금액, N명 중 M명 확인', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 1),
        ),
      );
      expect(text('12,000원'), findsOneWidget);
      expect(text('3,000원'), findsWidgets);
      expect(text('9,000원'), findsOneWidget, reason: '받을 금액 3,000 × 3명');
      expect(text('3명 중 1명 확인'), findsOneWidget);
    });

    testWidgets('확인 상태는 아이콘과 글자로: 확인 전(시계), 확인했어요(체크, 시각)', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 1),
        ),
      );
      expect(find.byIcon(Icons.schedule), findsNWidgets(2));
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(text('확인 전'), findsNWidgets(2));
      expect(text('확인했어요 · 12월 9일 14:30'), findsOneWidget);
    });

    testWidgets('탑승자별 줄에 이름과 금액과 동작 단추가 있다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 1),
        ),
      );
      for (final n in ['김하늘', '박바다', '이구름']) {
        expect(text(n), findsOneWidget);
      }
      expect(button('되돌리기'), findsOneWidget, reason: '확인한 사람');
      expect(button('확인했어요'), findsNWidgets(2), reason: '확인 전인 사람');
    });

    testWidgets('"확인했어요"를 누르면 그 탑승자 id로 한 번 부르고 결과가 보인다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      await tester.tap(find.widgetWithText(SmashButton, '확인했어요').at(1));
      await tester.pumpAndSettle();
      expect(fake.toggleCalls, [6]);
      expect(text('3명 중 1명 확인'), findsOneWidget);
    });

    testWidgets('되돌리기도 같은 동작이다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 1),
        ),
      );
      await tester.tap(button('되돌리기'));
      await tester.pumpAndSettle();
      expect(fake.toggleCalls, [5]);
      expect(text('3명 중 0명 확인'), findsOneWidget);
    });

    testWidgets('요청 중인 사람의 단추는 잠겨서 연타해도 한 번만 부른다', (tester) async {
      final gate = Completer<SettlementToggleResult>();
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
        onToggle: (self, id) {
          self.setState(self.state.copyWith(busyUserIds: {id}));
          return gate.future;
        },
      );
      await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
      await tester.pump();
      final locked = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '확인했어요').first,
      );
      expect(locked.isLoading, isTrue);
      expect(locked.onPressed, isNull);
      await tester.tap(
        find.widgetWithText(SmashButton, '확인했어요').first,
        warnIfMissed: false,
      );
      expect(fake.toggleCalls, hasLength(1));
      fake.setState(fake.state.copyWith(busyUserIds: {}));
      gate.complete(SettlementToggleResult.done);
      await tester.pumpAndSettle();
    });

    for (final c in <(String, SettlementToggleResult, String, bool)>[
      (
        '서버는 처리 안 됨',
        SettlementToggleResult.notApplied,
        '확인 상태를 바꾸지 못했어요. 서버 상태를 다시 확인했어요. 잠시 후 다시 시도해 주세요.',
        true,
      ),
      (
        '서버는 처리됨(응답만 실패)',
        SettlementToggleResult.appliedDespiteError,
        '서버 상태를 다시 확인했어요. 확인 상태가 바뀌었어요.',
        false,
      ),
      (
        '서버 상태도 확인 못 함',
        SettlementToggleResult.revertedUnverified,
        '확인 상태를 바꾸지 못했어요. 서버 상태를 확인하지 못했으니 당겨서 새로고침해 주세요.',
        true,
      ),
    ]) {
      testWidgets('실패 뒤 결과 안내: ${c.$1}', (tester) async {
        await open(
          tester,
          state: SettlementState(
            phase: SettlementPhase.ready,
            info: payerInfo(),
          ),
          onToggle: (self, id) async => c.$2,
        );
        await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
        await tester.pumpAndSettle();
        expect(text(c.$3), findsOneWidget);
        // 오류 안내는 오류 모양(아이콘 포함), 처리됐을 때는 오류처럼 보이지 않는 안내
        expect(
          find.byIcon(Icons.error_outline),
          c.$4 ? findsOneWidget : findsNothing,
        );
        expect(
          find.byIcon(Icons.info_outline),
          c.$4 ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('정상 처리와 무시된 요청은 안내하지 않는다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
        onToggle: (self, id) async => SettlementToggleResult.ignored,
      );
      await tester.tap(find.widgetWithText(SmashButton, '확인했어요').first);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('모두 확인하면 "모두 보냈어요"', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 3),
        ),
      );
      expect(text('모두 보냈어요'), findsOneWidget);
      expect(text('3명 중 3명 확인'), findsOneWidget);
      expect(button('확인했어요'), findsNothing);
    });

    testWidgets('내 계좌 카드와 복사', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      expect(text('내 계좌'), findsOneWidget);
      expect(text('국민은행'), findsOneWidget);
      expect(text('123456-01-234567'), findsOneWidget);
      await tester.ensureVisible(button('계좌번호 복사'));
      await tester.tap(button('계좌번호 복사'));
      await tester.pumpAndSettle();
      expect(copied, ['123456-01-234567']);
      expect(text('계좌번호를 복사했어요.'), findsOneWidget);
    });

    testWidgets('정산 삭제: 확인창이 알림이 가지 않고 되돌릴 수 없다고 알리고, 취소하면 삭제하지 않는다', (
      tester,
    ) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      await tester.ensureVisible(button('정산 삭제'));
      await tester.tap(button('정산 삭제'));
      await tester.pumpAndSettle();
      expect(text('정산을 삭제할까요?'), findsOneWidget);
      expect(
        text('탑승자에게 알림이 가지 않아요. 삭제하면 되돌릴 수 없고, 필요하면 다시 등록해야 해요.'),
        findsOneWidget,
      );
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 0);
      expect(text('탑승자별 확인'), findsOneWidget);
    });

    testWidgets('삭제를 확인하면 한 번 삭제하고 정산 시작하기가 다시 보인다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      await tester.ensureVisible(button('정산 삭제'));
      await tester.tap(button('정산 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(SmashDialog), matching: button('삭제')),
      );
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 1);
      expect(text('정산을 삭제했어요.'), findsOneWidget);
      expect(find.widgetWithText(SmashTextField, '택시비 총액'), findsOneWidget);
    });

    testWidgets('삭제가 실패하면 정산이 남고 알린다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
        onDelete: (self) async => SettlementDeleteResult.failed,
      );
      await tester.ensureVisible(button('정산 삭제'));
      await tester.tap(button('정산 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(SmashDialog), matching: button('삭제')),
      );
      await tester.pumpAndSettle();
      expect(text('정산을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(text('탑승자별 확인'), findsOneWidget);
    });

    testWidgets('삭제 확인 단추는 위험 동작(삭제)이고 처음 포커스는 취소에 있다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
        preset: const SettlementPagePreset(openDeleteConfirm: true),
      );
      final del = tester.widget<SmashButton>(
        find.descendant(of: find.byType(SmashDialog), matching: button('삭제')),
      );
      expect(del.variant, SmashButtonVariant.danger);
      final cancel = tester.widget<SmashButton>(
        find.descendant(of: find.byType(SmashDialog), matching: button('취소')),
      );
      expect(cancel.autofocus, isTrue);
    });
  });

  group('결제자 화면에는 토스 단추가 없다', () {
    testWidgets('결제자 화면과 등록 화면', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      expect(button('토스로 송금하기'), findsNothing);
      expect(find.textContaining('토스'), findsNothing);
      await open(tester);
      expect(button('토스로 송금하기'), findsNothing);
    });
  });

  group('탑승자 화면', () {
    testWidgets('"OOO님께 N원을 보내 주세요"가 가장 크다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
        myId: 1,
      );
      final headline = find.text('김하늘님께 3,000원을 보내 주세요');
      expect(headline, findsOneWidget);
      final size = tester.getSize(headline).height;
      for (final other in [text('결제자가 확인하기 전이에요'), text('국민은행')]) {
        expect(size, greaterThan(tester.getSize(other).height));
      }
    });

    testWidgets('계좌 카드: 은행, 계좌번호, 두 복사 단추가 클립보드에 알맞게 복사한다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      expect(text('123456-01-234567'), findsOneWidget);
      await tester.ensureVisible(button('계좌번호 복사'));
      await tester.tap(button('계좌번호 복사'));
      await tester.pumpAndSettle();
      expect(copied.last, '123456-01-234567');
      expect(text('계좌번호를 복사했어요.'), findsOneWidget);
      await tester.tap(button('은행과 계좌번호 함께 복사'));
      await tester.pumpAndSettle();
      expect(copied.last, '국민은행 123456-01-234567');
      expect(text('은행과 계좌번호를 복사했어요.'), findsOneWidget);
    });

    testWidgets('"토스로 송금하기"는 계좌 카드 안의 주 단추이고, 복사 단추보다 위에 있고 더 눈에 띈다', (
      tester,
    ) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      final toss = button('토스로 송금하기');
      expect(toss, findsOneWidget);
      final widget = tester.widget<SmashButton>(toss);
      expect(widget.variant, SmashButtonVariant.primary);
      expect(widget.size, SmashButtonSize.large);
      final copy = tester.widget<SmashButton>(button('계좌번호 복사'));
      expect(copy.variant, SmashButtonVariant.secondary);
      expect(
        tester.getTopLeft(toss).dy,
        lessThan(tester.getTopLeft(button('계좌번호 복사')).dy),
      );
      // 계좌 카드 안에 있다
      expect(
        find.descendant(
          of: find.ancestor(
            of: text('123456-01-234567'),
            matching: find.byType(SmashPanel),
          ),
          matching: toss,
        ),
        findsOneWidget,
      );
      expect(text('토스에 정보가 채워지지 않으면 아래에서 복사해서 쓰세요.'), findsOneWidget);
      expect(button('계좌번호 복사'), findsOneWidget);
      expect(button('은행과 계좌번호 함께 복사'), findsOneWidget);
    });

    testWidgets('누르면 토스 송금 주소로 연다 (은행, 하이픈 없는 계좌, 서버가 준 1인당 금액)', (
      tester,
    ) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      await tester.ensureVisible(button('토스로 송금하기'));
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(launched, hasLength(1));
      final uri = launched.single;
      expect(uri.scheme, 'supertoss');
      expect(uri.host, 'send');
      expect(uri.queryParameters, {
        'bank': '국민은행',
        'accountNo':
            '123456'
            '01'
            '234567',
        'amount': '3000',
      });
      expect(copied, isEmpty, reason: '열렸으면 복사하지 않는다');
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('금액은 서버가 준 1인당 금액 그대로이다 (총액을 사람 수로 다시 나누지 않는다)', (
      tester,
    ) async {
      final base = riderInfo();
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: SettlementInfo(
            id: base.id,
            payerName: base.payerName,
            payerUserId: base.payerUserId,
            totalAmount: 10000,
            amountPerPerson: 3333,
            accountBank: base.accountBank,
            accountNumber: base.accountNumber,
            payments: base.payments,
          ),
        ),
      );
      await tester.ensureVisible(button('토스로 송금하기'));
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(launched.single.queryParameters['amount'], '3333');
    });

    for (final failure in <(String, TossLauncher)>[
      ('열 수 없음(false)', (uri) async => false),
      ('열기 중 예외', (uri) async => throw StateError('no app')),
    ]) {
      testWidgets('토스를 열지 못하면(${failure.$1}) 계좌번호를 복사하고 안내한다', (tester) async {
        await open(
          tester,
          state: SettlementState(
            phase: SettlementPhase.ready,
            info: riderInfo(),
          ),
          launcher: failure.$2,
        );
        await tester.ensureVisible(button('토스로 송금하기'));
        await tester.tap(button('토스로 송금하기'));
        await tester.pumpAndSettle();
        expect(copied, ['123456-01-234567']);
        expect(text('토스 앱을 열 수 없어요. 계좌번호를 복사했어요. 직접 송금해 주세요.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // 복사 단추는 그대로 쓸 수 있다
        expect(
          tester.widget<SmashButton>(button('계좌번호 복사')).onPressed,
          isNotNull,
        );
      });
    }

    testWidgets('안내와 화면 어디에도 주소(supertoss)나 금액이 들어간 주소 글자가 없다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
        launcher: (uri) async => false,
      );
      await tester.ensureVisible(button('토스로 송금하기'));
      await tester.tap(button('토스로 송금하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('supertoss'), findsNothing);
      expect(find.textContaining('accountNo'), findsNothing);
    });

    testWidgets('계좌가 "-"이면 토스 단추도 없다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: riderInfo(bank: '-', number: '-'),
        ),
      );
      expect(button('토스로 송금하기'), findsNothing);
      expect(text('계좌 정보가 없어요. 결제자에게 직접 확인해 주세요.'), findsOneWidget);
    });

    testWidgets('내 상태: 확인 전은 시계 아이콘과 안내, 확인됨은 체크와 시각', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      expect(text('결제자가 확인하기 전이에요'), findsOneWidget);
      expect(text('송금한 뒤 결제자가 확인하면 바뀌어요.'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: riderInfo(confirmed: true),
        ),
      );
      expect(text('확인됐어요'), findsOneWidget);
      expect(text('12월 9일 14:30'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(text('송금한 뒤 결제자가 확인하면 바뀌어요.'), findsNothing);
    });

    testWidgets('전체 진행은 합계만 보이고 다른 탑승자의 이름과 납부 여부는 보이지 않는다', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      expect(text('3명 중 1명 확인'), findsOneWidget, reason: '박바다만 확인된 합계');
      expect(find.textContaining('박바다'), findsNothing);
      expect(find.textContaining('이구름'), findsNothing);
      expect(find.textContaining('확인 전'), findsNothing);
      expect(button('확인했어요'), findsNothing);
      expect(button('되돌리기'), findsNothing);
      expect(button('정산 삭제'), findsNothing);
    });

    testWidgets('탑승자 본인이 "보냈어요"를 표시하는 단추는 없다 (서버에 없는 기능)', (tester) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      expect(find.textContaining('보냈어요'), findsNothing);
      expect(find.widgetWithText(SmashButton, '보냈어요'), findsNothing);
      expect(fake.toggleCalls, isEmpty);
    });

    testWidgets('계좌가 "-"이면 계좌 대신 안내하고 복사 단추가 없다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: riderInfo(bank: '-', number: '-'),
        ),
      );
      expect(text('계좌 정보가 없어요. 결제자에게 직접 확인해 주세요.'), findsOneWidget);
      expect(button('계좌번호 복사'), findsNothing);
      expect(button('은행과 계좌번호 함께 복사'), findsNothing);
      expect(find.text('-'), findsNothing);
    });

    testWidgets('스크린리더: 큰 문구가 제목으로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: riderInfo()),
      );
      expect(
        find.bySemanticsLabel(RegExp('김하늘님께 3,000원을 보내 주세요')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('오류와 불러오기', () {
    testWidgets('불러오는 중에는 자리 표시', (tester) async {
      await open(tester, state: const SettlementState(), settle: false);
      expect(find.byType(SmashSkeleton), findsWidgets);
    });

    testWidgets('403: 이 호차의 탑승자만 볼 수 있다', (tester) async {
      await open(
        tester,
        state: const SettlementState(phase: SettlementPhase.forbidden),
      );
      expect(text('이 호차의 탑승자만 볼 수 있어요'), findsOneWidget);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(find.byType(SettlementPage), findsNothing);
    });

    testWidgets('호차 탑승자 목록에 내가 없으면 같은 안내이다 (정산 조회 없이)', (tester) async {
      await open(tester, myId: 99);
      expect(text('이 호차의 탑승자만 볼 수 있어요'), findsOneWidget);
    });

    testWidgets('호차가 사라졌으면 안내한다', (tester) async {
      await open(tester, groups: const []);
      expect(text('호차를 찾을 수 없어요'), findsOneWidget);
      expect(find.widgetWithText(SmashTextField, '택시비 총액'), findsNothing);
    });

    testWidgets('불러오지 못하면 안내와 다시 시도이고, 누르면 다시 불러온다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(text('정산을 불러오지 못했어요'), findsOneWidget);
      expect(text('인터넷에 연결되지 않았어요. 연결을 확인해 주세요.'), findsOneWidget);
      fake.loadCalls.clear();
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(fake.loadCalls, [false]);
    });

    testWidgets('열 때 한 번 불러오고, 당겨서 새로고침하면 다시 부르고, 앱이 돌아오면 조용히 부른다', (
      tester,
    ) async {
      await open(
        tester,
        state: SettlementState(phase: SettlementPhase.ready, info: payerInfo()),
      );
      expect(fake.loadCalls, [false]);
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(fake.loadCalls.length, 2);
      fake.loadCalls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fake.loadCalls, [true]);
    });

    testWidgets('글자 2.0과 폭 320에서 결제자 화면이 넘치지 않는다', (tester) async {
      await open(
        tester,
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: payerInfo(paid: 1),
        ),
        size: const Size(320, 900),
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('디자인 규칙', () {
    test('이 화면은 투표 청록과 성공 초록을 쓰지 않는다 (소스 확인)', () {
      for (final f in Directory(
        'lib/features/settlement',
      ).listSync().whereType<File>()) {
        final source = f.readAsStringSync();
        for (final banned in [
          'SmashColors.poll',
          'SmashColors.success',
          'successBg',
          'pollTint',
          'pollBar',
          'pollBand',
          'Colors.green',
          'Colors.teal',
          'AppColors',
        ]) {
          expect(
            source.contains(banned),
            isFalse,
            reason: '${f.path}: $banned',
          );
        }
      }
    });

    test('금액과 숫자는 tabular 스타일을 쓴다 (소스 확인)', () {
      final source = File(
        'lib/features/settlement/settlement_views.dart',
      ).readAsStringSync();
      expect(source.contains('tabular('), isTrue);
    });

    test('화면 문구에 SUITE가 못 그리는 글자가 없다', () {
      for (final f in Directory(
        'lib/features/settlement',
      ).listSync().whereType<File>()) {
        final source = f.readAsStringSync();
        for (final m in RegExp(r"'([^'\n]*[가-힣][^'\n]*)'").allMatches(source)) {
          final t = m.group(1)!;
          expect(
            RegExp('[–—•～✔✕›‹▾]').hasMatch(t),
            isFalse,
            reason: '${f.path}: $t',
          );
          expect(t.contains('회원'), isFalse, reason: t);
        }
      }
    });
  });
}
