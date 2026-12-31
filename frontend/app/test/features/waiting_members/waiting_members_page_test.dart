import '../../support/typing.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_waiting_members.dart';
import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/waiting_members/waiting_member_models.dart';
import 'package:app/features/waiting_members/waiting_members_page.dart';
import 'package:app/features/waiting_members/waiting_members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 가입 대기 관리: 확인 없이는 호출이 가지 않음, 처리 메뉴, 직접 등록과 나가기 보호, 오류 안내
void main() {
  setUpAll(loadAppFonts);

  WaitingMember m(
    int id,
    String name,
    String no, [
    WaitingStatus s = WaitingStatus.beforeSignup,
  ]) => WaitingMember(id: id, name: name, studentNo: no, status: s);

  /// 위쪽 상태 전환의 칸
  Finder segment(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is SmashSegmentedControl),
    matching: find.text(label),
  );

  List<WaitingMember> items() => [
    m(1, '강하준', '2026102001'),
    m(2, '김서연', '2026102002'),
    m(3, '박지후', '2026102003'),
    m(7, '임수아', '2026102007', WaitingStatus.rejected),
  ];

  WaitingMembersState ready(
    List<WaitingMember> list, {
    Set<int> busy = const {},
  }) => WaitingMembersState(
    phase: WaitingPhase.ready,
    items: list,
    busyIds: busy,
  );

  Future<FakeWaitingMembersNotifier> open(
    WidgetTester tester,
    WaitingMembersState state, {
    WaitingActionResult action = WaitingActionResult.done,
    WaitingDeleteResult delete = WaitingDeleteResult.done,
    Future<WaitingRegisterOutcome> Function(WaitingRegisterInput)? onRegister,
    bool viaPush = false,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeWaitingMembersNotifier(
      initial: state,
      actionResult: action,
      deleteResult: delete,
      onRegister: onRegister,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [waitingMembersProvider.overrideWith((r) => fake)],
        child: MaterialApp(
          home: viaPush
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => const WaitingMembersPage(),
                        ),
                      ),
                      child: const Text('열기'),
                    ),
                  ),
                )
              : const WaitingMembersPage(),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    if (viaPush) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }
    fake.calls.clear();
    return fake;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  group('목록', () {
    testWidgets('요약과 칩 숫자는 전체 수이고, 승인한다는 말이 없다', (tester) async {
      await open(tester, ready(items()));
      expect(find.text('가입을 기다리는 3명'), findsOneWidget);
      expect(segment('가입 전 3'), findsOneWidget);
      expect(segment('불합격 1'), findsOneWidget);
      expect(find.textContaining('승인 대기'), findsNothing);
      expect(find.textContaining('임원이 승인할 일은 없어요'), findsOneWidget);
    });

    testWidgets('카드는 이름, 상태(아이콘과 글자), 학번만 보인다 (연락처 없음)', (tester) async {
      await open(tester, ready(items()));
      expect(find.text('강하준'), findsOneWidget);
      expect(find.text('2026102001'), findsOneWidget);
      expect(find.byIcon(Icons.person_outline), findsWidgets);
      expect(find.textContaining('010-'), findsNothing);
    });

    testWidgets('칩으로 불합격 목록을 본다', (tester) async {
      await open(tester, ready(items()));
      await tester.tap(segment('불합격 1'));
      await tester.pumpAndSettle();
      expect(find.text('임수아'), findsOneWidget);
      expect(find.text('강하준'), findsNothing);
    });

    testWidgets('빈 목록과 상태별 빈 목록 안내', (tester) async {
      await open(tester, ready(const []));
      expect(find.text('가입을 기다리는 사람이 없어요'), findsOneWidget);
    });

    testWidgets('불합격만 있으면 가입 전 칩이 비어 있다고 안내한다', (tester) async {
      await open(
        tester,
        ready([m(7, '임수아', '2026102007', WaitingStatus.rejected)]),
      );
      expect(find.text('가입을 기다리는 사람이 없어요'), findsOneWidget);
    });

    testWidgets('불러오기 실패는 다시 시도로 서버를 다시 부른다', (tester) async {
      final fake = await open(
        tester,
        const WaitingMembersState(phase: WaitingPhase.failed),
      );
      expect(find.text('가입 대기 목록을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load']);
    });

    testWidgets('앱으로 돌아오면 조용히 다시 받는다', (tester) async {
      final fake = await open(tester, ready(items()));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fake.calls, ['load silent']);
    });

    testWidgets('처리 중인 사람의 메뉴는 잠긴다', (tester) async {
      await open(tester, ready(items(), busy: {2}));
      expect(find.text('처리하는 중이에요'), findsOneWidget);
      final menu = tester.widget<SmashIconButton>(
        find.widgetWithIcon(SmashIconButton, Icons.more_vert).at(1),
      );
      expect(menu.onPressed, isNull);
    });
  });

  group('처리 메뉴와 확인 시트', () {
    Future<void> openMenu(WidgetTester tester, String name) async {
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text(name),
            matching: find.byType(SmashPanel),
          ),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('가입 전: 불합격 처리와 삭제만 있다', (tester) async {
      await open(tester, ready(items()));
      await openMenu(tester, '김서연');
      expect(inSheet(find.text('불합격 처리')), findsOneWidget);
      expect(inSheet(find.text('삭제')), findsOneWidget);
      expect(inSheet(find.text('불합격 취소')), findsNothing);
    });

    testWidgets('불합격: 불합격 취소와 삭제만 있다', (tester) async {
      await open(tester, ready(items()));
      await tester.tap(segment('불합격 1'));
      await tester.pumpAndSettle();
      await openMenu(tester, '임수아');
      expect(inSheet(find.text('불합격 취소')), findsOneWidget);
      expect(inSheet(find.text('삭제')), findsOneWidget);
      expect(inSheet(find.text('불합격 처리')), findsNothing);
    });

    testWidgets('불합격 처리: 영향을 알리고 확인해야 호출한다', (tester) async {
      final fake = await open(tester, ready(items()));
      await openMenu(tester, '김서연');
      await tester.tap(inSheet(find.text('불합격 처리')));
      await tester.pumpAndSettle();
      expect(find.text('김서연님을 불합격 처리할까요?'), findsOneWidget);
      expect(find.textContaining('가입코드가 있어도 가입할 수 없어요'), findsOneWidget);
      expect(find.textContaining('지원서의 상태는 바뀌지 않아요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await openMenu(tester, '김서연');
      await tester.tap(inSheet(find.text('불합격 처리')));
      await tester.pumpAndSettle();
      await tester.tap(button('불합격 처리하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['reject 2']);
      expect(find.textContaining('불합격 처리했어요'), findsOneWidget);
    });

    testWidgets('불합격 취소도 확인 시트를 거친다', (tester) async {
      final fake = await open(tester, ready(items()));
      await tester.tap(segment('불합격 1'));
      await tester.pumpAndSettle();
      await openMenu(tester, '임수아');
      await tester.tap(inSheet(find.text('불합격 취소')));
      await tester.pumpAndSettle();
      expect(find.text('임수아님의 불합격을 취소할까요?'), findsOneWidget);
      expect(find.textContaining('가입 전 상태로 돌아와요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('불합격 취소하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['restore 7']);
    });

    testWidgets('삭제: 서버 코드로 확인한 영향(지워지는 것, 합격한 지원서는 합격으로 남음)을 알리고 확인해야 호출한다', (
      tester,
    ) async {
      final fake = await open(tester, ready(items()));
      await openMenu(tester, '박지후');
      await tester.tap(inSheet(find.text('삭제')));
      await tester.pumpAndSettle();
      expect(find.text('박지후님을 삭제할까요?'), findsOneWidget);
      expect(
        find.textContaining('이름, 학번, 학과, 전화번호가 지워지고 가능 요일도 삭제돼요. 되돌릴 수 없어요.'),
        findsOneWidget,
      );
      expect(find.textContaining('합격한 지원서는 합격으로 남아요'), findsOneWidget);
      expect(find.textContaining('새 지원서를 합격시키거나 직접 등록'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['delete 3']);
      expect(find.text('지웠어요.'), findsOneWidget);
    });

    testWidgets('상태가 바뀌어 있었으면 그렇게 안내한다', (tester) async {
      await open(
        tester,
        ready(items()),
        action: WaitingActionResult.statusChanged,
      );
      await openMenu(tester, '김서연');
      await tester.tap(inSheet(find.text('불합격 처리')));
      await tester.pumpAndSettle();
      await tester.tap(button('불합격 처리하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('그 사이에 상태가 바뀌었어요'), findsOneWidget);
    });

    for (final (result, text) in [
      (
        WaitingDeleteResult.notPending,
        '이미 가입한 부원이라 여기서 지울 수 없어요. 부원 관리에서 처리해 주세요.',
      ),
      (WaitingDeleteResult.alreadyDeleted, '이미 삭제된 계정이에요.'),
      (WaitingDeleteResult.notFound, '존재하지 않는 지원자예요.'),
      (WaitingDeleteResult.notRemoved, '지웠다고 했는데 목록에 그대로 있어요.'),
      (WaitingDeleteResult.failedUnverified, '지웠는지 확인하지 못했어요'),
      (WaitingDeleteResult.doneAfterError, '서버 목록에서 사라진 것을 확인했어요'),
    ]) {
      testWidgets('삭제 결과 안내: $result', (tester) async {
        await open(tester, ready(items()), delete: result);
        await openMenu(tester, '박지후');
        await tester.tap(inSheet(find.text('삭제')));
        await tester.pumpAndSettle();
        await tester.tap(button('삭제하기'));
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
      });
    }

    testWidgets('삭제 오류 문구에 서버 문구나 개발용 글자가 섞이지 않는다', (tester) async {
      await open(
        tester,
        ready(items()),
        delete: WaitingDeleteResult.notPending,
      );
      await openMenu(tester, '박지후');
      await tester.tap(inSheet(find.text('삭제')));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('MEMBER_NOT_PENDING'), findsNothing);
      expect(find.textContaining('가입 대기 중인 계정만'), findsNothing);
    });
  });

  group('직접 등록', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(button('한 명 직접 등록'));
      await tester.pumpAndSettle();
    }

    testWidgets('보조 단추로 열고, 이름과 학번이 비면 호출하지 않고 안내한다', (tester) async {
      final fake = await open(tester, ready(items()));
      await openSheet(tester);
      expect(inSheet(find.textContaining('지원서 없이 부원을 들일 때')), findsOneWidget);
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('이름을 입력해 주세요.')), findsOneWidget);
      expect(inSheet(find.text('학번을 입력해 주세요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('입력하고 등록하면 자른 값으로 한 번 호출하고 시트가 확인 없이 닫힌다', (tester) async {
      WaitingRegisterInput? sent;
      final fake = await open(
        tester,
        ready(items()),
        onRegister: (i) async {
          sent = i;
          return const WaitingRegisterOutcome(WaitingRegisterKind.done);
        },
      );
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '  홍길동 ');
      await tester.enterText(fields.at(1), ' 2026012345');
      await tester.enterText(fields.at(3), '010-1234-5678');
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['register 홍길동']);
      expect(sent!.name, '홍길동');
      expect(sent!.studentNo, '2026012345');
      expect(sent!.department, '');
      expect(sent!.phone, '01012345678', reason: '서버에는 숫자만 보낸다 (하이픈 제거)');
      expect(
        find.byType(SmashSheetFrame),
        findsNothing,
        reason: '성공하면 나갈까요 확인 없이 닫힌다',
      );
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.textContaining('등록했어요'), findsOneWidget);
    });

    Future<List<String>> fillAndSubmit(
      WidgetTester tester, {
      String name = '홍길동',
      String studentNo = '2026012345',
      String phone = '',
    }) async {
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), name);
      await tester.enterText(fields.at(1), studentNo);
      await tester.enterText(fields.at(3), phone);
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      return [
        for (final t in tester.widgetList<Text>(inSheet(find.byType(Text))))
          t.data ?? '',
      ];
    }

    for (final phone in [
      '010-1234-5678',
      '01012345678',
      '02-123-4567',
      '1',
      '  010-1234-5678  ',
      '',
    ]) {
      testWidgets('전화번호 통과: "$phone" (비워도 되고, 숫자와 하이픈이면 된다)', (tester) async {
        final fake = await open(tester, ready(items()));
        await fillAndSubmit(tester, phone: phone);
        expect(fake.calls, ['register 홍길동'], reason: '서버 호출이 간다');
        expect(
          find.text(WaitingRegisterRules.phoneFormatMessage),
          findsNothing,
        );
      });
    }

    for (final phone in [
      '010 1234 5678',
      '010.1234.5678',
      '+82-10-1234-5678',
      'abc',
      '010-1234-abcd',
      '---',
      '(010)1234',
    ]) {
      testWidgets('전화번호 거절: "$phone" (칸 아래에 알리고 서버 호출이 가지 않는다)', (
        tester,
      ) async {
        final fake = await open(tester, ready(items()));
        await fillAndSubmit(tester, phone: phone);
        expect(fake.calls, isEmpty);
        expect(
          inSheet(find.text(WaitingRegisterRules.phoneFormatMessage)),
          findsOneWidget,
        );
        expect(find.byType(SmashSheetFrame), findsOneWidget);
      });
    }

    testWidgets('형식 오류 문구에는 입력한 이름, 학번, 전화번호가 들어가지 않는다', (tester) async {
      await open(tester, ready(items()));
      await fillAndSubmit(
        tester,
        name: '비밀이름',
        studentNo: '99887766',
        phone: 'x1234',
      );
      final messages = tester
          .widgetList<SmashLabel>(inSheet(find.byType(SmashLabel)))
          .map((l) => l.data ?? '')
          .where((t) => t.contains('쓸 수 있어요'));
      expect(messages, isNotEmpty);
      for (final m in messages) {
        expect(m, isNot(contains('x1234')));
        expect(m, isNot(contains('99887766')));
        expect(m, isNot(contains('비밀이름')));
      }
    });

    testWidgets('학번만 비어 있어도 호출하지 않고 가입 화면과 같은 문구로 안내한다 (공백만 있어도 같다)', (
      tester,
    ) async {
      final fake = await open(tester, ready(items()));
      await fillAndSubmit(tester, studentNo: '   ');
      expect(
        inSheet(find.text(AuthMessages.studentNoRequired)),
        findsOneWidget,
      );
      expect(inSheet(find.text('이름을 입력해 주세요.')), findsNothing);
      expect(fake.calls, isEmpty);
    });

    testWidgets('이름만 비어 있어도 호출하지 않는다', (tester) async {
      final fake = await open(tester, ready(items()));
      await fillAndSubmit(tester, name: ' ');
      expect(inSheet(find.text('이름을 입력해 주세요.')), findsOneWidget);
      expect(inSheet(find.text(AuthMessages.studentNoRequired)), findsNothing);
      expect(fake.calls, isEmpty);
    });

    testWidgets('이름, 학번, 전화번호 오류가 한꺼번에 칸마다 보인다 (학번 문구는 가입 화면과 같다)', (
      tester,
    ) async {
      final fake = await open(tester, ready(items()));
      await fillAndSubmit(tester, name: '', studentNo: '', phone: 'abc');
      expect(inSheet(find.text('이름을 입력해 주세요.')), findsOneWidget);
      expect(
        inSheet(find.text(AuthMessages.studentNoRequired)),
        findsOneWidget,
      );
      expect(
        inSheet(find.text(WaitingRegisterRules.phoneFormatMessage)),
        findsOneWidget,
      );
      expect(fake.calls, isEmpty);
    });

    testWidgets('고쳐 쓰기 시작하면 오류가 사라지고, 고쳐서 다시 등록하면 호출된다', (tester) async {
      final fake = await open(tester, ready(items()));
      await fillAndSubmit(tester, phone: 'abc');
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(3), '010-1234-5678');
      await tester.pump();
      expect(find.text(WaitingRegisterRules.phoneFormatMessage), findsNothing);
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['register 홍길동']);
    });

    test('전화번호 규칙 함수: 빈 값 통과, 숫자와 하이픈만 통과', () {
      expect(WaitingRegisterRules.phoneError(''), isNull);
      expect(WaitingRegisterRules.phoneError('   '), isNull);
      expect(WaitingRegisterRules.phoneError('010-1234-5678'), isNull);
      expect(
        WaitingRegisterRules.phoneError('010 1234'),
        WaitingRegisterRules.phoneFormatMessage,
      );
      expect(
        WaitingRegisterRules.phoneError('-'),
        WaitingRegisterRules.phoneFormatMessage,
      );
      expect(
        WaitingRegisterRules.phoneError('abc'),
        WaitingRegisterRules.phoneFormatMessage,
      );
    });

    testWidgets('같은 학번이 있으면(409) 학번 칸 아래에 알리고 시트와 입력은 그대로이다', (tester) async {
      await open(
        tester,
        ready(items()),
        onRegister: (_) async =>
            const WaitingRegisterOutcome(WaitingRegisterKind.alreadyRegistered),
      );
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '홍길동');
      await tester.enterText(fields.at(1), '2026012345');
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('이미 등록된 학번이에요')), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, '홍길동');
    });

    testWidgets('다른 요청과 겹치면 학번 오류가 아니라 겹쳤다고 알리고 입력은 그대로이다', (tester) async {
      await open(
        tester,
        ready(items()),
        onRegister: (_) async =>
            const WaitingRegisterOutcome(WaitingRegisterKind.concurrent),
      );
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '홍길동');
      await tester.enterText(fields.at(1), '2026012345');
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(
        inSheet(
          find.text(
            '등록하지 못했어요. 다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요. 입력한 내용은 그대로 두었어요.',
          ),
        ),
        findsOneWidget,
      );
      expect(inSheet(find.textContaining('이미 등록된 학번')), findsNothing);
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, '홍길동');
      expect(
        tester.widget<TextField>(fields.at(1)).controller!.text,
        '2026012345',
      );
    });

    testWidgets('실패 종류별 안내: 등록되지 않음, 등록됐는지 모름', (tester) async {
      await open(
        tester,
        ready(items()),
        onRegister: (_) async => WaitingRegisterOutcome(
          WaitingRegisterKind.failedRechecked,
          error: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '홍길동');
      await tester.enterText(fields.at(1), '2026012345');
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(
        inSheet(find.textContaining('등록하지 못했어요. 인터넷에 연결되지 않았어요')),
        findsOneWidget,
      );
      expect(
        inSheet(find.textContaining('서버 목록에도 없어서 등록되지 않았어요')),
        findsOneWidget,
      );
    });

    testWidgets('등록됐는지 모르면 목록 확인을 안내하고 입력은 지우지 않는다', (tester) async {
      await open(
        tester,
        ready(items()),
        onRegister: (_) async =>
            const WaitingRegisterOutcome(WaitingRegisterKind.failedUnverified),
      );
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '홍길동');
      await tester.enterText(fields.at(1), '2026012345');
      await tester.pump();
      await tester.tap(inSheet(button('등록')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('등록됐는지 확인하지 못했어요')), findsOneWidget);
      expect(
        tester.widget<TextField>(fields.at(1)).controller!.text,
        '2026012345',
      );
    });

    testWidgets('입력 중에 취소하면 나갈까요 확인이 뜨고, 계속 쓰기와 나가기가 된다', (tester) async {
      await open(tester, ready(items()));
      await openSheet(tester);
      final fields = find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '홍');
      await tester.pump();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      await tester.tap(find.text('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('입력이 없으면 확인 없이 닫힌다', (tester) async {
      await open(tester, ready(items()));
      await openSheet(tester);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('등록 중인 사이에 다시 등록 단추가 눌리지 않는다 (등록 중 표시)', (tester) async {
      await open(
        tester,
        WaitingMembersState(
          phase: WaitingPhase.ready,
          items: items(),
          registering: true,
        ),
        settle: false,
      );
      expect(tester.widget<SmashButton>(button('한 명 직접 등록')).onPressed, isNull);
    });
  });

  group('iOS에서 첫 글자를 써도 키보드가 내려가지 않는다', () {
    testWidgets('직접 등록 시트: 이름 입력창', (tester) async {
      await asIOS(() async {
        await open(tester, ready(items()));
        await tester.tap(button('한 명 직접 등록'));
        await tester.pumpAndSettle();
        await expectTypingKeepsInput(
          tester,
          find
              .descendant(
                of: find.byType(SmashSheetFrame),
                matching: find.byType(TextField),
              )
              .first,
          '홍길동',
        );
      });
    });
  });
}
