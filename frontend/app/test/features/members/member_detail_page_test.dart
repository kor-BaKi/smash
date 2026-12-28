import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/tokens.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_messages.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 부원 상세: 헤더 카드와 기본 정보 구조, 전화 걸기(복사 없음), 정보 수정, 조 바꾸기, 권한 바꾸기, 메모, 삭제, 본인 보호, 오류 상태
void main() {
  setUpAll(loadPretendard);

  const groups = [
    MemberGroup(id: 1, label: '월요일 오후 조'),
    MemberGroup(id: 2, label: '화요일 저녁 조'),
    MemberGroup(id: 3, label: '수요일 오후 조'),
  ];

  MemberDetail detail({
    bool admin = false,
    String? department = '디지털보안학과',
    String? phone = '010-1234-5678',
    int? groupId = 2,
    List<MemberNote>? notes,
  }) => MemberDetail(
    id: 4,
    name: '김서연',
    studentNo: '2026102002',
    isAdmin: admin,
    status: 'ACTIVE',
    department: department,
    phone: phone,
    groupId: groupId,
    groupLabel: groupId == null ? null : '화요일 저녁 조',
    notes:
        notes ??
        const [
          MemberNote(id: 1, content: '첫 메모', createdAt: '2026-11-03T18:20'),
        ],
  );

  MemberDetailState ready(MemberDetail d) =>
      MemberDetailState(phase: MemberDetailPhase.ready, detail: d);

  DioException http(int status) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'error': {'code': 'X', 'message': '서버 문구'},
      },
    ),
  );

  late List<Uri> launched;
  late bool launchOk;
  late List<String> clipboard;

  Future<FakeMemberDetailNotifier> open(
    WidgetTester tester,
    MemberDetailState state, {
    int? selfId,
    MemberActionResult action = MemberActionResult.done,
    MemberDeleteResult del = MemberDeleteResult.done,
    Object? failure,
    bool settle = true,
    void Function(MemberDetailExit?)? onExit,
  }) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    launched = [];
    launchOk = true;
    clipboard = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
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
    final fake = FakeMemberDetailNotifier(
      4,
      initial: state,
      selfId: selfId,
      actionResult: action,
      deleteResult: del,
      failure: failure,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberDetailProvider.overrideWith((r, id) => fake),
          membersProvider.overrideWith(
            (r) => FakeMembersNotifier(
              initial: const MembersState(
                phase: MembersPhase.ready,
                groups: groups,
              ),
            ),
          ),
          memberCallLauncherProvider.overrideWithValue((uri) async {
            launched.add(uri);
            return launchOk;
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final r = await Navigator.of(context).push<MemberDetailExit>(
                    MaterialPageRoute(
                      builder: (_) => const MemberDetailPage(memberId: 4),
                    ),
                  );
                  onExit?.call(r);
                },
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    fake.calls.clear();
    return fake;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  group('표시와 구조', () {
    testWidgets('이름, 학번, 학과, 전화번호, 조, 권한, 메모가 보인다', (tester) async {
      await open(tester, ready(detail()));
      expect(find.text('김서연'), findsWidgets);
      expect(find.text('2026102002'), findsWidgets);
      expect(find.text('디지털보안학과'), findsOneWidget);
      expect(find.text('010-1234-5678'), findsOneWidget);
      expect(find.text('화요일 저녁 조'), findsOneWidget);
      expect(find.text('부원'), findsOneWidget);
      expect(find.text('첫 메모'), findsOneWidget);
      expect(find.text('2026-11-03 18:20'), findsOneWidget);
      expect(find.text(MemberMessages.notesPrivate), findsOneWidget);
    });

    testWidgets('권한 알약: 일반 부원은 "부원", 임원은 "임원"이 글자로 보인다', (tester) async {
      await open(tester, ready(detail()));
      expect(find.text('부원'), findsOneWidget);
      expect(find.text('임원'), findsNothing);
    });

    testWidgets('권한 알약: 임원', (tester) async {
      await open(tester, ready(detail(admin: true)));
      expect(find.text('임원'), findsOneWidget);
      expect(find.text('부원'), findsNothing);
    });

    testWidgets('조 패널과 권한 패널이 없다 (조와 권한 글자 단추도 없다)', (tester) async {
      await open(tester, ready(detail()));
      expect(find.text('권한'), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is SmashButton && w.label == '조 바꾸기'),
        findsNothing,
      );
      expect(button('임원으로 지정'), findsNothing);
      expect(button('부원으로 바꾸기'), findsNothing);
      expect(find.text('내 권한은 여기서 바꿀 수 없어요.'), findsNothing);
    });

    testWidgets('기본 정보의 줄 순서는 이름, 학번, 학과, 조, 전화번호이고 그 앞에 헤더, 뒤에 메모와 삭제가 있다', (
      tester,
    ) async {
      await open(tester, ready(detail()));
      double top(String text) => tester.getTopLeft(find.text(text).first).dy;
      final order = [
        top('기본 정보'),
        top('이름'),
        top('학번'),
        top('학과'),
        top('조'),
        top('전화번호'),
        top('개인 메모'),
        top('부원 삭제'),
      ];
      expect(order, [...order]..sort());
      expect(tester.getTopLeft(find.text('부원')).dy, lessThan(order.first));
    });

    testWidgets('조 줄 끝에 "조 바꾸기" 아이콘이 있고 같은 줄에 조 이름이 있다', (tester) async {
      await open(tester, ready(detail()));
      final icon = find.bySemanticsLabel('조 바꾸기');
      expect(icon, findsOneWidget);
      final iconY = tester.getCenter(icon).dy;
      expect(
        (tester.getCenter(find.text('화요일 저녁 조')).dy - iconY).abs(),
        lessThan(30),
      );
      expect(
        tester.getSize(find.byType(SmashIconButton).at(1)).width,
        greaterThanOrEqualTo(44),
        reason: '0번은 헤더의 권한 아이콘, 1번이 조 줄의 아이콘',
      );
    });

    testWidgets('조가 없으면 미배정 칩, 조 정보를 못 찾으면 "조 정보 없음"', (tester) async {
      await open(tester, ready(detail(groupId: null)));
      expect(find.text('미배정'), findsOneWidget);
    });

    testWidgets('조 정보를 못 찾으면 "조 정보 없음"이다 (조 번호만 있고 이름이 없음)', (tester) async {
      await open(
        tester,
        ready(
          const MemberDetail(
            id: 4,
            name: '김서연',
            studentNo: '2026102002',
            isAdmin: false,
            status: 'ACTIVE',
            groupId: 9,
          ),
        ),
      );
      expect(find.text('조 정보 없음'), findsOneWidget);
      expect(find.text('미배정'), findsNothing);
    });

    testWidgets('연락처가 없으면 "등록되지 않았어요"이고 전화 걸기 아이콘이 없다', (tester) async {
      await open(tester, ready(detail(department: null, phone: '  ')));
      expect(find.text(MemberMessages.noPhone), findsNWidgets(2));
      expect(find.bySemanticsLabel('전화번호로 전화 걸기'), findsNothing);
    });

    testWidgets('복사 기능이 없다: 복사 단추, 길게 눌러 복사, "복사했어요." 모두 없다', (tester) async {
      await open(tester, ready(detail()));
      expect(find.bySemanticsLabel(RegExp('복사')), findsNothing);
      expect(find.byIcon(Icons.copy_outlined), findsNothing);
      await tester.longPress(find.text('디지털보안학과'));
      await tester.longPress(find.text('010-1234-5678'));
      await tester.longPress(find.text('2026102002').last);
      await tester.pump();
      expect(clipboard, isEmpty);
      expect(find.text('복사했어요.'), findsNothing);
    });

    testWidgets('전화 걸기: tel 주소로 열고, 열 수 없으면 안내한다', (tester) async {
      await open(tester, ready(detail()));
      await tester.tap(find.bySemanticsLabel('전화번호로 전화 걸기'));
      await tester.pump();
      expect(launched.single.toString(), 'tel:01012345678');
      launchOk = false;
      await tester.tap(find.bySemanticsLabel('전화번호로 전화 걸기'));
      await tester.pump();
      expect(find.text(MemberMessages.callFailed), findsOneWidget);
    });

    for (final (stored, shown) in [
      ('01012345678', '010-1234-5678'),
      ('0101234567', '010-123-4567'),
      ('010-12345678', '010-1234-5678'),
      ('+82 10-1234-5678', '+82 10-1234-5678'),
    ]) {
      testWidgets('전화번호 "$stored"는 "$shown"로 보이고 전화 걸기는 숫자와 +만 쓴다', (
        tester,
      ) async {
        await open(tester, ready(detail(phone: stored)));
        expect(find.text(shown), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('전화번호로 전화 걸기'));
        await tester.pump();
        expect(
          launched.single.toString(),
          'tel:${stored.replaceAll(RegExp(r'[^0-9+]'), '')}',
        );
      });
    }

    test('전화 걸기 주소는 숫자와 앞의 +만 남긴다', () {
      expect(memberCallUri('010-1234-5678').toString(), 'tel:01012345678');
      expect(memberCallUri('+82 10-1234-5678').toString(), 'tel:+821012345678');
    });
  });

  group('상태', () {
    testWidgets('불러오는 중', (tester) async {
      await open(tester, const MemberDetailState(), settle: false);
      expect(find.byType(SmashSkeleton), findsWidgets);
      expect(button('부원 삭제'), findsNothing);
    });

    testWidgets('불러오기 실패: 다시 시도', (tester) async {
      final fake = await open(
        tester,
        MemberDetailState(
          phase: MemberDetailPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(find.text('부원 정보를 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pump();
      expect(fake.calls, ['load']);
    });

    testWidgets('404: 안내하고 "목록으로"로 돌아가면 목록이 알 수 있다', (tester) async {
      MemberDetailExit? exit;
      await open(
        tester,
        MemberDetailState(phase: MemberDetailPhase.gone, loadError: http(404)),
        onExit: (e) => exit = e,
      );
      expect(find.text('이미 삭제되었거나 없는 부원이에요'), findsOneWidget);
      await tester.tap(button('목록으로'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsNothing);
      expect(exit?.kind, MemberDetailExitKind.gone);
    });
  });

  group('정보 수정', () {
    testWidgets('시트에 지금 값이 들어 있고, 바꾼 칸만 보낸다 (학과만 바꾸면 전화번호는 null)', (
      tester,
    ) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      final fields = inSheet(find.byType(TextField));
      expect(
        tester.widget<TextField>(fields.at(0)).controller!.text,
        '디지털보안학과',
      );
      expect(
        tester.widget<TextField>(fields.at(1)).controller!.text,
        '010-1234-5678',
      );
      await tester.enterText(fields.at(0), ' 체육교육과 ');
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['saveInfo department=체육교육과 phone=null']);
      expect(find.text('정보를 저장했어요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('전화번호를 모두 지우면 빈 글자를 보낸다 (null과 다르다)', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(TextField)).at(1), '');
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['saveInfo department=null phone=']);
    });

    testWidgets('바꾼 것이 없으면 서버로 보내지 않고 닫는다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('전화번호 형식이 틀리면 시트 안에 알리고 보내지 않는다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(TextField)).at(1), '010-abcd');
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(find.text('전화번호는 숫자와 하이픈(-)만 쓸 수 있어요.'), findsOneWidget);
      expect(fake.calls, isEmpty);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });

    testWidgets('저장이 실패하면 시트는 열려 있고 입력은 그대로이며 이유가 보인다', (tester) async {
      final fake = await open(
        tester,
        ready(detail()),
        action: MemberActionResult.failed,
        failure: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(TextField)).at(0), '체육교육과');
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls.length, 1);
      expect(find.textContaining('저장하지 못했어요.'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(inSheet(find.byType(TextField)).at(0))
            .controller!
            .text,
        '체육교육과',
      );
    });

    testWidgets('칸에는 화면에 보이는 모양(하이픈)으로 채운다', (tester) async {
      await open(tester, ready(detail(phone: '01012345678')));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(inSheet(find.byType(TextField)).at(1))
            .controller!
            .text,
        '010-1234-5678',
      );
    });

    testWidgets('하이픈만 달라진 입력은 바뀐 것이 아니라서 서버로 보내지 않고, 나갈까요 확인도 없다', (
      tester,
    ) async {
      final fake = await open(tester, ready(detail(phone: '01012345678')));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(
        inSheet(find.byType(TextField)).at(1),
        '0101234-5678',
      );
      await tester.pump();
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('나갈까요?'), findsNothing);
    });

    testWidgets('전화번호를 바꾸면 하이픈을 빼고 숫자만 보낸다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(
        inSheet(find.byType(TextField)).at(1),
        ' 010-9999-8888 ',
      );
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['saveInfo department=null phone=01099998888']);
    });

    testWidgets('형식에 맞지 않는 옛 값이 저장돼 있어도 전화번호를 안 바꾸면 학과만 저장된다', (tester) async {
      final fake = await open(tester, ready(detail(phone: '+82 10-1234-5678')));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(TextField)).at(0), '체육교육과');
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['saveInfo department=체육교육과 phone=null']);
      expect(find.text('전화번호는 숫자와 하이픈(-)만 쓸 수 있어요.'), findsNothing);
    });

    testWidgets('쓰다가 취소하면 나갈까요 확인이 뜬다', (tester) async {
      await open(tester, ready(detail()));
      await tester.tap(button('정보 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(inSheet(find.byType(TextField)).at(0), '체육교육과');
      await tester.pump();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      await tester.tap(find.text('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });
  });

  group('조 바꾸기', () {
    testWidgets('시트에 조 목록이 있고 "미배정" 선택지는 없다. 고르면 그 조 번호로 호출한다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(find.bySemanticsLabel('조 바꾸기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('월요일 오후 조')), findsOneWidget);
      expect(inSheet(find.text('이 조예요')), findsOneWidget);
      expect(inSheet(find.text('미배정')), findsNothing);
      await tester.tap(inSheet(find.text('수요일 오후 조')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['changeGroup 3']);
      expect(find.text('김서연님의 조를 수요일 오후 조로 바꿨어요.'), findsOneWidget);
    });

    testWidgets('지금 조를 고르면 아무것도 보내지 않는다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(find.bySemanticsLabel('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('화요일 저녁 조')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
    });

    testWidgets('미배정인 부원도 조를 고를 수 있다', (tester) async {
      final fake = await open(tester, ready(detail(groupId: null)));
      expect(find.text('미배정'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월요일 오후 조')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['changeGroup 1']);
    });

    testWidgets('실패하면 이유와 함께 알린다', (tester) async {
      await open(
        tester,
        ready(detail()),
        action: MemberActionResult.failed,
        failure: http(500),
      );
      await tester.tap(find.bySemanticsLabel('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월요일 오후 조')));
      await tester.pumpAndSettle();
      expect(find.textContaining('조를 바꾸지 못했어요.'), findsOneWidget);
    });
  });

  group('조 바꾸기 오류', () {
    testWidgets('활동 중이 아닌 부원(409 MEMBER_NOT_ACTIVE)은 정해진 문구로 안내한다', (
      tester,
    ) async {
      await open(
        tester,
        ready(detail()),
        action: MemberActionResult.failed,
        failure: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: '/x'),
            statusCode: 409,
            data: {
              'error': {'code': 'MEMBER_NOT_ACTIVE', 'message': '서버 문구'},
            },
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월요일 오후 조')));
      await tester.pumpAndSettle();
      expect(find.text('활동 중인 부원만 조에 넣을 수 있어요.'), findsOneWidget);
      expect(find.textContaining('조를 바꾸지 못했어요.'), findsNothing);
    });
  });

  group('권한 전환 아이콘', () {
    Finder roleIcon(String label) => find.bySemanticsLabel(label);

    testWidgets('아이콘 하나가 헤더 카드에 있고, 누르면 확인 시트를 거친다. 돌아가기는 호출하지 않는다', (
      tester,
    ) async {
      final fake = await open(tester, ready(detail()));
      expect(roleIcon('임원으로 지정'), findsOneWidget);
      await tester.tap(roleIcon('임원으로 지정'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty, reason: '시트를 건너뛰고 바로 바꾸지 않는다');
      expect(find.text('김서연님을 임원으로 지정할까요?'), findsOneWidget);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await tester.tap(roleIcon('임원으로 지정'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('임원으로 지정하기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['setAdmin true']);
      expect(find.text('김서연님을 임원으로 지정했어요.'), findsOneWidget);
    });

    testWidgets('임원이면 "부원으로 바꾸기" 아이콘이고 확인 뒤 MEMBER 쪽으로 호출한다', (tester) async {
      final fake = await open(tester, ready(detail(admin: true)));
      expect(roleIcon('임원으로 지정'), findsNothing);
      await tester.tap(roleIcon('부원으로 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.text('김서연님을 부원으로 바꿀까요?'), findsOneWidget);
      await tester.tap(inSheet(button('부원으로 바꾸기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['setAdmin false']);
    });

    testWidgets('접근성: 의미 라벨과 길게 누르면 뜨는 안내가 있고 터치 영역은 44 이상이다', (tester) async {
      await open(tester, ready(detail()));
      expect(find.byTooltip('임원으로 지정'), findsOneWidget);
      final size = tester.getSize(find.byType(SmashIconButton).first);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('마지막 임원이면 정해진 문구로 알린다 (서버 문구가 아니다)', (tester) async {
      await open(
        tester,
        ready(detail(admin: true)),
        action: MemberActionResult.lastAdmin,
      );
      await tester.tap(roleIcon('부원으로 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('부원으로 바꾸기')));
      await tester.pumpAndSettle();
      expect(find.text(MemberMessages.lastAdminRole), findsOneWidget);
      expect(
        MemberMessages.lastAdminRole,
        '마지막 임원은 부원으로 바꿀 수 없어요. 다른 임원을 먼저 지정해 주세요.',
      );
    });

    testWidgets('내 계정: 아이콘이 흐리고, 누르면 안내만 하고 시트도 서버 호출도 없다', (tester) async {
      final fake = await open(tester, ready(detail(admin: true)), selfId: 4);
      final icon = roleIcon('내 권한은 바꿀 수 없어요');
      expect(icon, findsOneWidget);
      final button0 = tester.widget<SmashIconButton>(
        find.byType(SmashIconButton).first,
      );
      expect(button0.color, SmashColors.textDisabled);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('내 권한은 여기서 바꿀 수 없어요.'), findsOneWidget, reason: '토스트');
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.calls, isEmpty);
    });
  });

  group('개인 메모', () {
    testWidgets('쓴 글이 있어야 추가 단추가 켜지고, 성공하면 입력이 비워진다', (tester) async {
      final fake = await open(tester, ready(detail()));
      expect(tester.widget<SmashButton>(button('메모 추가')).onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, ''), '새 메모');
      await tester.pump();
      await tester.tap(button('메모 추가'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['addNote 새 메모']);
      expect(find.text('새 메모'), findsNothing, reason: '입력창이 비워졌다');
    });

    testWidgets('저장이 실패하면 쓴 글이 그대로 남는다', (tester) async {
      await open(
        tester,
        ready(detail()),
        action: MemberActionResult.failed,
        failure: http(500),
      );
      await tester.enterText(find.widgetWithText(TextField, ''), '날아가면 안 되는 글');
      await tester.pump();
      await tester.tap(button('메모 추가'));
      await tester.pumpAndSettle();
      expect(find.text('날아가면 안 되는 글'), findsOneWidget);
      expect(find.textContaining('쓴 글은 그대로 두었어요'), findsOneWidget);
    });

    testWidgets('삭제는 확인을 거친다: 돌아가기는 호출하지 않고, 지우기는 그 메모 번호로 호출한다', (
      tester,
    ) async {
      final fake = await open(tester, ready(detail()));
      await tester.tap(find.bySemanticsLabel('2026-11-03 18:20 메모 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('메모를 지울까요?'), findsOneWidget);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await tester.tap(find.bySemanticsLabel('2026-11-03 18:20 메모 지우기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('메모 지우기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['deleteNote 1']);
    });

    testWidgets('메모를 쓰는 중에 뒤로 가면 나갈까요 확인이 뜬다', (tester) async {
      await open(tester, ready(detail()));
      await tester.enterText(find.widgetWithText(TextField, ''), '쓰던 글');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      expect(find.byType(MemberDetailPage), findsOneWidget);
    });
  });

  group('부원 삭제', () {
    Future<void> openDeleteSheet(WidgetTester tester) async {
      await tester.tap(button('부원 삭제'));
      await tester.pumpAndSettle();
    }

    testWidgets('체크하기 전에는 삭제 단추가 꺼져 있고, 체크하면 켜진다. 영향을 단정하지 않고 알린다', (
      tester,
    ) async {
      final fake = await open(tester, ready(detail()));
      await openDeleteSheet(tester);
      expect(find.text('김서연님을 삭제할까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsWidgets);
      expect(
        find.textContaining('참석'),
        findsNothing,
        reason: '삭제 뒤 기록이 어떻게 보이는지는 단정하지 않는다',
      );
      expect(find.textContaining('회비'), findsNothing);
      expect(
        tester.widget<SmashButton>(inSheet(button('부원 삭제하기'))).onPressed,
        isNull,
      );
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('부원 삭제하기'))).onPressed,
        isNotNull,
      );
      expect(fake.calls, isEmpty, reason: '체크만으로는 호출하지 않는다');
    });

    testWidgets('돌아가기는 호출하지 않는다', (tester) async {
      final fake = await open(tester, ready(detail()));
      await openDeleteSheet(tester);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(find.byType(MemberDetailPage), findsOneWidget);
    });

    testWidgets('삭제에 성공하면 상세를 닫고 목록에 삭제했다고 알린다', (tester) async {
      MemberDetailExit? exit;
      final fake = await open(tester, ready(detail()), onExit: (e) => exit = e);
      await openDeleteSheet(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('부원 삭제하기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['deleteMember']);
      expect(find.byType(MemberDetailPage), findsNothing);
      expect(exit?.kind, MemberDetailExitKind.deleted);
      expect(exit?.name, '김서연');
    });

    for (final (result, message) in [
      (MemberDeleteResult.lastAdmin, '마지막 임원은 삭제할 수 없어요. 다른 임원을 먼저 지정해 주세요.'),
      (MemberDeleteResult.self, '내 계정은 내 정보에서 탈퇴해 주세요.'),
      (MemberDeleteResult.notFound, '이미 삭제되었거나 없는 부원이에요.'),
      (MemberDeleteResult.notRemoved, '지웠다고 했는데 목록에 그대로 있어요. 잠시 후 다시 확인해 주세요.'),
    ]) {
      testWidgets('오류 $result: 정해진 문구로 알리고 상세에 머문다', (tester) async {
        await open(tester, ready(detail()), del: result);
        await openDeleteSheet(tester);
        await tester.tap(inSheet(find.byType(Checkbox)));
        await tester.pump();
        await tester.tap(inSheet(button('부원 삭제하기')));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(find.byType(MemberDetailPage), findsOneWidget);
      });
    }

    testWidgets('그 밖의 오류는 일반 문구로 알린다', (tester) async {
      await open(
        tester,
        ready(detail()),
        del: MemberDeleteResult.failed,
        failure: http(500),
      );
      await openDeleteSheet(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('부원 삭제하기')));
      await tester.pumpAndSettle();
      expect(find.textContaining('삭제하지 못했어요.'), findsOneWidget);
    });

    testWidgets('내 계정은 삭제 단추가 없고 안내만 있다', (tester) async {
      final fake = await open(tester, ready(detail(admin: true)), selfId: 4);
      expect(button('부원 삭제'), findsNothing);
      expect(find.text('내 계정은 내 정보에서 탈퇴해 주세요.'), findsOneWidget);
      expect(fake.calls, isEmpty);
    });
  });
}
