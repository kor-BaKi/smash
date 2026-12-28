import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_groups.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/features/groups/group_detail_page.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 조 상세: 조장/부조장 지정과 해제, 조원 목록과 조에서 빼기, 코드별 오류 문구
void main() {
  setUpAll(loadPretendard);

  MemberSummary m(int id, String name, {int? group, bool admin = false}) =>
      MemberSummary(
        id: id,
        name: name,
        studentNo: '2026$id',
        status: 'ACTIVE',
        isAdmin: admin,
        groupId: group,
      );

  /// 조 1: 조장 김임원(1), 부조장 박임원(2). 조원 4명. 다른 임원 이임원(3)은 조가 없음
  List<MemberSummary> members() => [
    m(1, '김임원', group: 1, admin: true),
    m(2, '박임원', group: 1, admin: true),
    m(3, '이임원', admin: true),
    m(4, '강하준', group: 1),
    m(5, '오서윤', group: 1),
    m(6, '다른조', group: 2),
  ];

  MembersState ready({
    List<MemberSummary>? list,
    int? leader = 1,
    int? vice = 2,
  }) => MembersState(
    phase: MembersPhase.ready,
    members: list ?? members(),
    groups: [
      MemberGroup(
        id: 1,
        label: '월 1-3시',
        leaderUserId: leader,
        viceLeaderUserId: vice,
      ),
      const MemberGroup(id: 2, label: '화 3-5시'),
    ],
  );

  Future<FakeGroupActions> open(
    WidgetTester tester,
    MembersState state, {
    FakeGroupActions? actions,
  }) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final act = actions ?? FakeGroupActions();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith(
            (r) => FakeMembersNotifier(initial: state),
          ),
          groupActionsProvider.overrideWithValue(act),
          memberDetailProvider.overrideWith(
            (r, id) => FakeMemberDetailNotifier(
              id,
              initial: MemberDetailState(
                phase: MemberDetailPhase.ready,
                detail: MemberDetail(
                  id: id,
                  name: '상세$id',
                  studentNo: '1',
                  isAdmin: false,
                  status: 'ACTIVE',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: GroupDetailPage(groupId: 1)),
      ),
    );
    await tester.pumpAndSettle();
    return act;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);
  Finder icon(String label) => find.bySemanticsLabel(label);
  Finder snackText(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  group('표시', () {
    testWidgets('조 이름과 인원, 조장, 부조장, 조원이 보인다 (조원은 가나다순)', (tester) async {
      await open(tester, ready());
      expect(find.text('월 1-3시'), findsWidgets);
      expect(find.text('4명'), findsOneWidget);
      expect(find.text('김임원'), findsWidgets);
      expect(find.text('조원 4명'), findsOneWidget);
      double top(String n) => tester.getTopLeft(find.text(n).last).dy;
      expect(top('강하준'), lessThan(top('김임원')));
      expect(top('김임원'), lessThan(top('박임원')));
      expect(top('박임원'), lessThan(top('오서윤')));
      expect(find.text('다른조'), findsNothing);
    });

    testWidgets('조장과 부조장이 없으면 "미지정"이고 아이콘은 "지정"이다', (tester) async {
      await open(tester, ready(leader: null, vice: null));
      expect(find.text('미지정'), findsNWidgets(2));
      expect(icon('조장 지정'), findsOneWidget);
      expect(icon('부조장 지정'), findsOneWidget);
      expect(icon('조장 해제'), findsNothing);
    });

    testWidgets('조원이 없으면 빈 상태', (tester) async {
      await open(
        tester,
        ready(list: [m(6, '다른조', group: 2)], leader: null, vice: null),
      );
      expect(find.text('조원이 없어요'), findsOneWidget);
    });

    testWidgets('조원을 누르면 부원 상세로 간다', (tester) async {
      await open(tester, ready());
      await tester.tap(find.widgetWithText(SmashPanel, '강하준'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsOneWidget);
    });
  });

  group('조장과 부조장 지정', () {
    testWidgets('조장 시트: 그 조의 부조장은 목록에서 빠지고, 현재 조장은 "맡고 있어요"로 보인다', (
      tester,
    ) async {
      await open(tester, ready());
      await tester.tap(icon('조장 바꾸기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('이임원')), findsOneWidget);
      expect(inSheet(find.text('김임원')), findsOneWidget);
      expect(
        inSheet(find.text('박임원')),
        findsNothing,
        reason: '부조장은 조장이 될 수 없다',
      );
      expect(inSheet(find.text('맡고 있어요')), findsOneWidget);
      expect(inSheet(find.text('강하준')), findsNothing, reason: '임원만');
    });

    testWidgets('부조장 시트: 그 조의 조장은 목록에서 빠진다', (tester) async {
      await open(tester, ready());
      await tester.tap(icon('부조장 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        inSheet(find.text('김임원')),
        findsNothing,
        reason: '조장은 부조장이 될 수 없다',
      );
      expect(inSheet(find.text('박임원')), findsOneWidget);
      expect(inSheet(find.text('이임원')), findsOneWidget);
    });

    testWidgets('고르고 "지정하기"를 눌러야 저장된다 (고르기만 해서는 호출하지 않는다)', (tester) async {
      final act = await open(tester, ready());
      await tester.tap(icon('조장 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SmashButton>(inSheet(button('지정하기'))).onPressed,
        isNull,
      );
      await tester.tap(inSheet(find.text('이임원')));
      await tester.pump();
      expect(act.calls, isEmpty);
      await tester.tap(inSheet(button('지정하기')));
      await tester.pumpAndSettle();
      expect(act.calls, isEmpty, reason: '이 조 소속이 아니면 먼저 묻는다');
      await tester.tap(inSheet(button('지정만 하기')));
      await tester.pumpAndSettle();
      expect(act.calls, ['setLeader 1 3']);
      expect(find.text('조장을 지정했어요.'), findsOneWidget);
    });

    /// 조장으로 [name]을 고르고 "지정하기"까지 누른다
    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(icon('조장 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text(name)));
      await tester.pump();
      await tester.tap(inSheet(button('지정하기')));
      await tester.pumpAndSettle();
    }

    testWidgets('이미 이 조 소속이면 묻지 않고 바로 지정한다', (tester) async {
      final act = await open(
        tester,
        ready(list: [...members(), m(7, '최임원', group: 1, admin: true)]),
      );
      await pick(tester, '최임원');
      expect(act.calls, ['setLeader 1 7']);
      expect(find.text('조장을 지정했어요.'), findsOneWidget);
    });

    testWidgets('소속이 아니면 지금 소속과 달라지는 것을 보이고, "이 조로 옮기고 지정"을 눌러야 옮긴다', (
      tester,
    ) async {
      final act = await open(
        tester,
        ready(list: [...members(), m(7, '최임원', group: 2, admin: true)]),
      );
      await pick(tester, '최임원');
      expect(inSheet(find.text('지금 소속: 화 3-5시')), findsOneWidget);
      expect(
        inSheet(find.text('옮기면 회비 금액과 계좌, 활동 횟수가 이 조 기준으로 바뀌어요.')),
        findsOneWidget,
      );
      await tester.tap(inSheet(button('다른 임원 고르기')));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('이임원')));
      await tester.pump();
      await tester.tap(inSheet(button('지정하기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('지금 소속: 조 없음')), findsOneWidget);
      expect(act.calls, isEmpty);
      await tester.tap(inSheet(button('이 조로 옮기고 지정')));
      await tester.pumpAndSettle();
      expect(act.calls, ['setLeaderAndMove 1 3']);
      expect(find.text('이 조로 옮기고 조장으로 지정했어요.'), findsOneWidget);
    });

    for (final (done, message) in [
      (LeaderMoveDone.assigned, '조장으로 지정했지만 이 조로 옮기지 못했어요. 소속은 그대로예요.'),
      (LeaderMoveDone.moved, '이 조로 옮겼지만 조장으로 지정하지 못했어요. 다시 지정해 주세요.'),
    ]) {
      testWidgets('하나만 됐으면($done) 무엇이 됐는지 알리고 시트는 열려 있다', (tester) async {
        await open(
          tester,
          ready(),
          actions: FakeGroupActions(
            result: GroupActionResult.partly(GroupErrorKind.failed, done),
          ),
        );
        await pick(tester, '이임원');
        await tester.tap(inSheet(button('이 조로 옮기고 지정')));
        await tester.pumpAndSettle();
        expect(inSheet(find.text(message)), findsOneWidget);
        expect(find.textContaining('지정했어요.'), findsNothing);
      });
    }

    testWidgets('부조장 지정은 부조장 호출을 쓴다', (tester) async {
      final act = await open(tester, ready(vice: null));
      await tester.tap(icon('부조장 지정'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('이임원')));
      await tester.pump();
      await tester.tap(inSheet(button('지정하기')));
      await tester.pumpAndSettle();
      expect(act.calls, isEmpty, reason: '이 조 소속이 아니면 먼저 묻는다');
      await tester.tap(inSheet(button('지정만 하기')));
      await tester.pumpAndSettle();
      expect(act.calls, ['setViceLeader 1 3']);
    });

    testWidgets('이미 맡고 있는 사람만 고른 상태에서는 지정하기가 꺼져 있다', (tester) async {
      await open(tester, ready());
      await tester.tap(icon('조장 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('김임원')));
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('지정하기'))).onPressed,
        isNull,
      );
    });

    testWidgets('임원이 한 명도 없으면 안내만 있고 지정하기 단추가 없다', (tester) async {
      await open(
        tester,
        ready(list: [m(4, '강하준', group: 1)], leader: null, vice: null),
      );
      await tester.tap(icon('조장 지정'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('고를 수 있는 임원이 없어요')), findsOneWidget);
      expect(inSheet(button('지정하기')), findsNothing);
    });

    for (final (kind, text) in [
      (GroupErrorKind.notActive, '활동 중인 부원만 지정할 수 있어요.'),
      (GroupErrorKind.invalid, '임원이 아니거나 같은 사람이에요. 다른 임원을 골라 주세요.'),
      (GroupErrorKind.notFound, '부원이나 조를 찾을 수 없어요. 새로고침해 주세요.'),
      (GroupErrorKind.failed, '저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
      (GroupErrorKind.unknownOutcome, '저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.'),
    ]) {
      testWidgets('오류 $kind: 시트 안에 "$text"가 보이고 시트는 열려 있다', (tester) async {
        await open(
          tester,
          ready(),
          actions: FakeGroupActions(result: FakeGroupActions.error(kind)),
        );
        await tester.tap(icon('조장 바꾸기'));
        await tester.pumpAndSettle();
        await tester.tap(inSheet(find.text('이임원')));
        await tester.pump();
        await tester.tap(inSheet(button('지정하기')));
        await tester.pumpAndSettle();
        await tester.tap(inSheet(button('지정만 하기')));
        await tester.pumpAndSettle();
        expect(inSheet(find.text(text)), findsOneWidget);
        expect(find.byType(SmashSheetFrame), findsOneWidget);
        // 화면 안 문구와 함께 토스트(검정 알림)로도 보인다
        expect(snackText(text), findsOneWidget);
      });
    }
  });

  group('해제와 조에서 빼기', () {
    testWidgets('조장 해제는 확인 시트를 거친다: 돌아가기는 호출하지 않고, 확인하면 호출한다', (tester) async {
      final act = await open(tester, ready());
      await tester.tap(icon('조장 해제'));
      await tester.pumpAndSettle();
      expect(find.text('월 1-3시 조장 자리를 비울까요?'), findsOneWidget);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(act.calls, isEmpty);
      await tester.tap(icon('조장 해제'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('조장 자리 비우기')));
      await tester.pumpAndSettle();
      expect(act.calls, ['clearLeader 1']);
      expect(find.text('조장 자리를 비웠어요.'), findsOneWidget);
    });

    testWidgets('부조장 해제', (tester) async {
      final act = await open(tester, ready());
      await tester.tap(icon('부조장 해제'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('부조장 자리 비우기')));
      await tester.pumpAndSettle();
      expect(act.calls, ['clearViceLeader 1']);
    });

    testWidgets('조에서 빼기: 확인 문구를 보이고, 확인해야 호출한다', (tester) async {
      final act = await open(tester, ready());
      await tester.tap(icon('강하준님을 조에서 빼기'));
      await tester.pumpAndSettle();
      expect(find.text('강하준님을 월 1-3시에서 뺄까요?'), findsOneWidget);
      expect(
        find.text('이 조에서 빠지고 조가 없는 상태가 돼요. 가능 요일을 다시 내면 자동 배정 대상이 돼요.'),
        findsOneWidget,
      );
      expect(find.textContaining('자리도 함께 비워져요'), findsNothing);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(act.calls, isEmpty);
      await tester.tap(icon('강하준님을 조에서 빼기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('조에서 빼기')));
      await tester.pumpAndSettle();
      expect(act.calls, ['releaseMember 4']);
      expect(find.text('강하준님을 조에서 뺐어요.'), findsOneWidget);
    });

    testWidgets('조장인 조원을 빼면 확인 문구에 조장 자리도 비워진다고 적고, 부조장이면 부조장 자리라고 적는다', (
      tester,
    ) async {
      await open(tester, ready());
      await tester.tap(icon('김임원님을 조에서 빼기'));
      await tester.pumpAndSettle();
      expect(find.text('조장 자리도 함께 비워져요.'), findsOneWidget);
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      await tester.tap(icon('박임원님을 조에서 빼기'));
      await tester.pumpAndSettle();
      expect(find.text('부조장 자리도 함께 비워져요.'), findsOneWidget);
    });

    testWidgets('빼기 오류는 코드별 문구로 알린다 (404)', (tester) async {
      await open(
        tester,
        ready(),
        actions: FakeGroupActions(
          result: FakeGroupActions.error(GroupErrorKind.notFound),
        ),
      );
      await tester.tap(icon('강하준님을 조에서 빼기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('조에서 빼기')));
      await tester.pumpAndSettle();
      expect(find.text('부원이나 조를 찾을 수 없어요. 새로고침해 주세요.'), findsOneWidget);
    });

    testWidgets('접근성: 조에서 빼기 아이콘은 터치 영역 44 이상이고 툴팁이 있다', (tester) async {
      await open(tester, ready());
      final size = tester.getSize(find.byType(SmashIconButton).last);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(find.byTooltip('강하준님을 조에서 빼기'), findsOneWidget);
    });
  });
}
