import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/fake_semester.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/groups/semester_models.dart';
import 'package:app/features/groups/semester_page.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 새 학기 조 편성: 세 단계, 초기화 시트(입력 확인, 요약 0, 오류), 미리보기(바꾸기, 분포, 못 한 부원), 확정(체크, payload, 오류 문구), 완료와 직접 정하기
void main() {
  setUpAll(loadPretendard);

  const groups = [
    MemberGroup(id: 1, label: '월 1-3시'),
    MemberGroup(id: 2, label: '화 3-5시'),
    MemberGroup(id: 3, label: '수 1-3시'),
  ];

  MemberSummary m(int id, String name, {int? group}) => MemberSummary(
    id: id,
    name: name,
    studentNo: '2026$id',
    status: 'ACTIVE',
    isAdmin: false,
    groupId: group,
  );

  MembersState membersState({List<MemberGroup> g = groups}) => MembersState(
    phase: MembersPhase.ready,
    groups: g,
    members: [m(1, '기존1', group: 1), m(2, '기존2', group: 1), m(16, '이도윤')],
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

  final network = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );

  late FakeSemesterRemote remote;
  late FakeMembersNotifier members;

  Future<void> open(
    WidgetTester tester, {
    FakeSemesterRemote? r,
    MembersState? state,
    bool viaPush = false,
  }) async {
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeSemesterRemote(previewValue: samplePreview());
    members = FakeMembersNotifier(initial: state ?? membersState());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith((x) => members),
          semesterRemoteProvider.overrideWithValue(remote),
        ],
        child: MaterialApp(
          home: viaPush
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const SemesterPage()),
                      ),
                      child: const Text('열기'),
                    ),
                  ),
                )
              : const SemesterPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (viaPush) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }
    members.calls.clear();
  }

  Finder changeIcon(String name) => find.byWidgetPredicate(
    (w) => w is SmashIconButton && w.semanticLabel == '$name님의 조 바꾸기',
  );

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  Future<void> makePreview(WidgetTester tester) async {
    await tester.tap(button('미리보기 만들기'));
    await tester.pumpAndSettle();
  }

  Future<void> openReset(WidgetTester tester) async {
    await tester.tap(button('새 학기 시작하기'));
    await tester.pumpAndSettle();
  }

  group('세 단계', () {
    testWidgets('1 지난 학기 정리, 2 가능 요일 받기, 3 자동 배정이 순서대로 있고 가능 요일 숫자는 없다', (
      tester,
    ) async {
      await open(tester);
      double top(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(top('1. 지난 학기 정리'), lessThan(top('2. 가능 요일 받기')));
      expect(top('2. 가능 요일 받기'), lessThan(top('3. 자동 배정')));
      expect(find.textContaining('아직 내지 않은 부원은 자동 배정에서 제외돼요'), findsOneWidget);
      expect(find.textContaining('부원 홈에 조 배정 안내가 보여요'), findsOneWidget);
      expect(find.textContaining('제출 현황'), findsNothing);
      expect(find.text('아직 저장되지 않아요. 확정해야 저장돼요.'), findsOneWidget);
    });

    testWidgets('조가 하나도 없으면 "조를 먼저 만들어 주세요"와 조 관리로 가는 단추가 있고 미리보기 단추는 없다', (
      tester,
    ) async {
      await open(tester, state: membersState(g: const []));
      expect(find.text('조를 먼저 만들어 주세요'), findsOneWidget);
      expect(button('미리보기 만들기'), findsNothing);
      await tester.tap(button('조 관리 열기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupsPage), findsOneWidget);
    });
  });

  group('새 학기 시작하기 시트', () {
    testWidgets('열면 서버 영향 요약을 불러와 지워지는 것과 남는 것을 보인다', (tester) async {
      await open(tester);
      await openReset(tester);
      expect(remote.calls, ['summary']);
      expect(find.text('조가 풀리는 부원 120명'), findsOneWidget);
      expect(find.text('부원이 낸 가능 요일 300건'), findsOneWidget);
      expect(find.text('조장 8명 · 부조장 6명 자리'), findsOneWidget);
      expect(find.text('조(요일과 시간대), 활동과 참석 기록'), findsOneWidget);
      expect(find.text('회비 (회비는 회비 관리에서 따로 초기화해요)'), findsOneWidget);
      expect(
        find.textContaining('되돌릴 수 없어요. 지난 달 출석 현황의 조별 부원 목록도 비게 돼요.'),
        findsOneWidget,
      );
    });

    testWidgets('"초기화"를 정확히 입력해야 실행 단추가 켜진다 (체크박스는 없다)', (tester) async {
      await open(tester);
      await openReset(tester);
      expect(find.byType(Checkbox), findsNothing);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기화됨');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNotNull,
      );
      expect(remote.calls, ['summary'], reason: '입력만으로는 실행하지 않는다');
    });

    testWidgets('요약이 모두 0이면 "초기화할 내용이 없어요"이고 입력칸도 실행도 없다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          summaryValue: const ResetSummary(
            releasedMemberCount: 0,
            availabilityCount: 0,
            leaderCount: 0,
            viceLeaderCount: 0,
          ),
        ),
      );
      await openReset(tester);
      expect(find.text('초기화할 내용이 없어요.'), findsOneWidget);
      expect(inSheet(find.byType(TextField)), findsNothing);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
    });

    testWidgets('요약을 못 불러오면 실행할 수 없고 "다시 시도"가 있다', (tester) async {
      await open(tester, r: FakeSemesterRemote(summaryError: network));
      await openReset(tester);
      expect(find.text('영향을 불러오지 못했어요.'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      remote.summaryError = null;
      await tester.tap(inSheet(button('다시 시도')));
      await tester.pumpAndSettle();
      expect(find.text('조가 풀리는 부원 120명'), findsOneWidget);
    });

    testWidgets('실행하면 reset을 한 번 부르고, 서버가 준 건수를 결과 카드에 그대로 보이고, 조를 다시 받는다', (
      tester,
    ) async {
      await open(tester);
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['summary', 'reset']);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('방금 정리했어요'), findsOneWidget);
      expect(find.textContaining('조가 풀린 부원 120명'), findsOneWidget);
      expect(find.textContaining('지운 가능 요일 300건'), findsOneWidget);
      expect(find.textContaining('비운 조장 자리 8개'), findsOneWidget);
      expect(find.textContaining('비운 부조장 자리 6개'), findsOneWidget);
      expect(find.text('지난 학기를 정리했어요.'), findsOneWidget);
      expect(members.calls, contains('refresh'));
    });

    testWidgets('서버가 오류로 거절하면 "초기화하지 못했어요"를 시트 안에 보이고, 영향을 다시 받는다', (
      tester,
    ) async {
      await open(tester, r: FakeSemesterRemote(resetError: http(500, 'X')));
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(find.textContaining('초기화하지 못했어요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(remote.calls, ['summary', 'reset', 'summary']);
      expect(members.calls, contains('refresh'));
    });

    testWidgets('결과를 알 수 없는 네트워크 오류면 "결과를 확인하지 못했어요"를 보이고 조와 영향을 다시 받는다', (
      tester,
    ) async {
      await open(tester, r: FakeSemesterRemote(resetError: network));
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(
        find.text('결과를 확인하지 못했어요. 새로 고침해서 조 배정을 확인해 주세요.'),
        findsOneWidget,
      );
      expect(remote.calls.last, 'summary');
      expect(members.calls, contains('refresh'));
      expect(find.text('방금 정리했어요'), findsNothing);
    });

    testWidgets('쓰다가 취소하면 나갈까요 확인이 뜬다', (tester) async {
      await open(tester);
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초');
      await tester.pump();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
    });
  });

  group('미리보기', () {
    testWidgets('만들기 전에는 서버를 부르지 않는다. 만들면 요약, 조별 인원, 부원별 배정이 보인다', (
      tester,
    ) async {
      await open(tester);
      expect(remote.calls, isEmpty);
      await makePreview(tester);
      expect(remote.calls, ['preview']);
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(find.text('조별 인원'), findsOneWidget);
      expect(find.text('가장 적은 조 3명 · 가장 많은 조 3명'), findsOneWidget);
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('5명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('배정 못 함: 이름과 사유(알려진 사유와 모르는 사유), 확정 뒤에 정할 수 있다는 안내', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await tester.scrollUntilVisible(
        find.text('배정 못 한 부원 2명'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('가능 요일을 내지 않았어요'), findsOneWidget);
      expect(find.text('자동 배정을 할 수 없어요'), findsOneWidget);
      expect(find.text('확정한 뒤에 조를 직접 정할 수 있어요.'), findsOneWidget);
      expect(find.text('조 정하기'), findsNothing, reason: '확정 전에는 수동 배정하지 않는다');
    });

    testWidgets('조 바꾸기: 그 부원이 가능한 조만 현재 인원과 함께 보이고, 고르면 분포와 "바꿨어요"가 갱신된다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('월 1-3시')), findsOneWidget);
      expect(inSheet(find.text('화 3-5시')), findsOneWidget);
      expect(inSheet(find.text('수 1-3시')), findsOneWidget);
      expect(inSheet(find.textContaining('지금 이 조예요')), findsOneWidget);
      expect(inSheet(find.textContaining('지금 3명')), findsWidgets);
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      expect(find.text('바꿨어요'), findsOneWidget);
      expect(find.text('내가 바꾼 조 1명'), findsOneWidget);
      expect(find.text('가장 적은 조 2명 · 가장 많은 조 4명'), findsOneWidget);
    });

    testWidgets('가능한 조가 하나뿐인 부원은 바꿀 수 없다고 안내한다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('박지후'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('고를 수 있는 조가 하나뿐이라 바꿀 수 없어요.')), findsOneWidget);
    });

    testWidgets('이름 검색과 조 칩 필터로 거른다 (결과가 없으면 안내)', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.enterText(find.widgetWithText(TextField, ''), '서연');
      await tester.pump();
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('강하준'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, '서연'), '없는이름');
      await tester.pump();
      expect(find.text('찾는 부원이 없어요'), findsOneWidget);
      await tester.tap(button('검색과 필터 지우기'));
      await tester.pump();
      expect(find.text('강하준'), findsOneWidget);
    });

    testWidgets('대상이 0명이면 "자동 배정할 부원이 없어요"이고 확정 단추가 없다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          previewValue: const AssignmentPreview(
            previewToken: 't',
            basedOnMemberIds: [],
            assignments: [],
            unassigned: [],
            distribution: [
              PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
            ],
          ),
        ),
      );
      await makePreview(tester);
      expect(find.text('자동 배정할 부원이 없어요'), findsOneWidget);
      expect(find.textContaining('배정 확정하기'), findsNothing);
    });

    testWidgets('미리보기를 못 만들면 실패와 "다시 시도"가 있다', (tester) async {
      await open(tester, r: FakeSemesterRemote(previewError: http(500, 'X')));
      await makePreview(tester);
      expect(find.text('미리보기를 만들지 못했어요.'), findsOneWidget);
      remote.previewError = null;
      remote.previewValue = samplePreview();
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
    });

    testWidgets('"미리보기 다시 만들기"는 항상 있다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.ensureVisible(button('미리보기 다시 만들기'));
      await tester.tap(button('미리보기 다시 만들기'));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview', 'preview']);
    });
  });

  group('확정', () {
    Future<void> openConfirm(WidgetTester tester) async {
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('확인 시트: 체크하기 전에는 확정 단추가 꺼져 있고, 돌아가기는 호출하지 않는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await openConfirm(tester);
      expect(find.text('5명의 조를 확정할까요?'), findsOneWidget);
      expect(find.textContaining('확정한 뒤에는 한꺼번에 되돌릴 수 없고'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(inSheet(button('5명 배정 확정하기'))).onPressed,
        isNull,
      );
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview']);
    });

    testWidgets('체크하고 확정하면 바꾼 조를 반영한 배정을 한 번 보내고 완료 화면이 된다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      await openConfirm(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview', 'confirm']);
      expect(
        {for (final p in remote.lastPayload!) p.userId: p.groupId}[11],
        1,
        reason: '바꾼 조',
      );
      expect(remote.lastPayload!.length, 5);
      expect(remote.lastToken, 'token-1');
      expect(find.text('5명의 조가 정해졌어요.'), findsWidgets);
      expect(button('조 관리 열기'), findsOneWidget);
      expect(button('다시 미리보기'), findsOneWidget);
      expect(find.textContaining('배정 확정하기'), findsNothing);
      expect(members.calls, contains('refresh'));
    });

    for (final (error, text) in [
      (
        http(409, 'ASSIGNMENT_CONFLICT'),
        '미리보기를 만든 뒤 부원 상태가 바뀌었어요. 미리보기를 다시 만들어 주세요.',
      ),
      (http(400, 'INVALID_REQUEST'), '배정 내용이 맞지 않아요. 미리보기를 다시 만들어 주세요.'),
      (http(404, 'RESOURCE_NOT_FOUND'), '부원이나 조를 찾을 수 없어요. 미리보기를 다시 만들어 주세요.'),
    ]) {
      testWidgets('오류: "$text"를 보이고 미리보기 다시 만들기 단추가 있다. 부원과 조를 다시 받는다', (
        tester,
      ) async {
        await open(
          tester,
          r: FakeSemesterRemote(
            previewValue: samplePreview(),
            confirmError: error,
          ),
        );
        await makePreview(tester);
        await openConfirm(tester);
        await tester.tap(inSheet(find.byType(Checkbox)));
        await tester.pump();
        await tester.tap(inSheet(button('5명 배정 확정하기')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(text),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(text), findsOneWidget);
        expect(members.calls, contains('refresh'));
        remote.calls.clear();
        await tester.tap(find.text('미리보기 다시 만들기').first);
        await tester.pumpAndSettle();
        expect(remote.calls, ['preview']);
      });
    }

    testWidgets('결과를 알 수 없는 네트워크 오류: "결과를 확인하지 못했어요"', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          previewValue: samplePreview(),
          confirmError: network,
        ),
      );
      await makePreview(tester);
      await openConfirm(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('결과를 확인하지 못했어요. 새로 고침해서 조 배정을 확인해 주세요.'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('결과를 확인하지 못했어요. 새로 고침해서 조 배정을 확인해 주세요.'),
        findsOneWidget,
      );
    });
  });

  group('완료와 직접 정하기', () {
    Future<void> confirmAll(WidgetTester tester) async {
      await makePreview(tester);
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
    }

    testWidgets('배정 못 한 부원이 남으면 같은 화면에 목록과 "조 정하기"가 있다', (tester) async {
      await open(tester);
      await confirmAll(tester);
      expect(find.text('조가 없는 부원 2명'), findsOneWidget);
      expect(find.text('이도윤'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '조 정하기'), findsNWidgets(2));
    });

    testWidgets('조 정하기: 모든 조와 현재 인원이 보이고, 고르면 즉시 저장하고 목록에서 빠진다', (
      tester,
    ) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
      await tester.pumpAndSettle();
      expect(inSheet(find.text('월 1-3시')), findsOneWidget);
      expect(
        inSheet(find.text('지금 2명')),
        findsOneWidget,
        reason: '부원 목록 기준 인원',
      );
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      expect(remote.calls.last, 'assignMember 16 3');
      expect(find.text('조가 없는 부원 1명'), findsOneWidget);
      expect(find.text('이도윤님의 조를 정했어요.'), findsOneWidget);
    });

    testWidgets('활동 중이 아닌 부원은 "활동 중인 부원만 조에 넣을 수 있어요."로 안내하고 목록에 남는다', (
      tester,
    ) async {
      await open(tester);
      await confirmAll(tester);
      remote.assignError = http(409, 'MEMBER_NOT_ACTIVE');
      await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      expect(find.text('활동 중인 부원만 조에 넣을 수 있어요.'), findsOneWidget);
      expect(find.text('조가 없는 부원 2명'), findsOneWidget);
    });

    testWidgets('"다시 미리보기"로 완료 화면에서 나올 수 있다 (옛 화면처럼 갇히지 않는다)', (tester) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(button('다시 미리보기'));
      await tester.pumpAndSettle();
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(find.text('5명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('"조 관리 열기"로 조 관리로 간다', (tester) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(button('조 관리 열기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupsPage), findsOneWidget);
    });
  });

  group('나가기 보호', () {
    testWidgets('조를 바꾼 미리보기가 있으면 나가기 전에 확인한다 ("나가면 미리보기가 사라져요.")', (
      tester,
    ) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나가면 미리보기가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsOneWidget);
    });

    testWidgets('바꾼 것이 없으면 확인 없이 나간다', (tester) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsNothing);
      expect(find.text('나가면 미리보기가 사라져요.'), findsNothing);
    });
  });
}
