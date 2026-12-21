import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_groups.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/features/groups/group_detail_page.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 조 관리 목록: 요약과 카드, 로딩/오류/빈 상태, 조 만들기 시트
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

  List<MemberSummary> members() => [
    m(1, '김임원', group: 1, admin: true),
    m(2, '강하준', group: 1),
    m(3, '오서윤', group: 2),
    m(4, '이도윤'),
    MemberSummary(
      id: 5,
      name: '가입전',
      studentNo: '1',
      status: 'PENDING',
      isAdmin: false,
      groupId: 1,
    ),
  ];

  const groups = [
    MemberGroup(
      id: 1,
      label: '월 1-3시',
      dayOfWeek: 'MON',
      timeSlot: 'SLOT_13_15',
      leaderUserId: 1,
    ),
    MemberGroup(
      id: 2,
      label: '화 3-5시',
      dayOfWeek: 'TUE',
      timeSlot: 'SLOT_15_17',
    ),
  ];

  MembersState ready({
    List<MemberSummary>? list,
    List<MemberGroup> g = groups,
  }) => MembersState(
    phase: MembersPhase.ready,
    members: list ?? members(),
    groups: g,
  );

  Future<(FakeMembersNotifier, FakeGroupActions)> open(
    WidgetTester tester,
    MembersState state, {
    FakeGroupActions? actions,
    bool settle = true,
    GroupsPreset? preset,
  }) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeMembersNotifier(initial: state);
    final act = actions ?? FakeGroupActions();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith((r) => fake),
          groupActionsProvider.overrideWithValue(act),
        ],
        child: MaterialApp(home: GroupsPage(preset: preset)),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 300));
    }
    fake.calls.clear();
    return (fake, act);
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  group('목록', () {
    testWidgets('요약은 활동 중인 부원 기준이다 (가입 전 계정은 세지 않는다)', (tester) async {
      await open(tester, ready());
      expect(find.text('전체 4명'), findsOneWidget);
    });

    testWidgets('앱바에 "조 편성표 보기" 아이콘이 있고(툴팁, 터치 44 이상) 누르면 표가 열린다', (
      tester,
    ) async {
      await open(tester, ready());
      expect(find.byTooltip('조 편성표 보기'), findsOneWidget);
      final rect = tester.getRect(find.bySemanticsLabel('조 편성표 보기'));
      expect(rect.width, greaterThanOrEqualTo(44));
      expect(rect.height, greaterThanOrEqualTo(44));
      await tester.tap(find.bySemanticsLabel('조 편성표 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupRosterPage), findsOneWidget);
    });

    testWidgets('불러오는 중이거나 실패했을 때는 표 아이콘이 없다', (tester) async {
      await open(tester, const MembersState(), settle: false);
      expect(find.bySemanticsLabel('조 편성표 보기'), findsNothing);
    });

    testWidgets('조 카드: 조 이름, 인원, 조장 이름 또는 "조장 미지정", 부조장 미지정', (tester) async {
      await open(tester, ready());
      final first = find.widgetWithText(SmashPanel, '월 1-3시');
      expect(
        find.descendant(of: first, matching: find.text('2명')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('조장 김임원')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('부조장 미지정')),
        findsOneWidget,
      );
      final second = find.widgetWithText(SmashPanel, '화 3-5시');
      expect(
        find.descendant(of: second, matching: find.text('1명')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('조장 미지정')),
        findsOneWidget,
      );
    });

    testWidgets('조 카드는 받은 조 순서(월→금)대로 보인다', (tester) async {
      await open(tester, ready());
      expect(
        tester.getTopLeft(find.text('월 1-3시')).dy,
        lessThan(tester.getTopLeft(find.text('화 3-5시')).dy),
      );
    });

    testWidgets('조가 하나도 없으면 안내와 "조 만들기" 단추가 있다', (tester) async {
      await open(tester, ready(g: const []));
      expect(find.text('아직 만든 조가 없어요'), findsOneWidget);
      expect(button('조 만들기'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 로딩 표시만 있다', (tester) async {
      await open(tester, const MembersState(), settle: false);
      expect(find.bySemanticsLabel('조 목록을 불러오고 있어요'), findsOneWidget);
      expect(
        find.bySemanticsLabel('조 만들기'),
        findsNothing,
        reason: '불러오기 전에는 + 아이콘도 없다',
      );
    });

    testWidgets('불러오기 실패: 이유와 "다시 시도"가 있고, 누르면 다시 받는다', (tester) async {
      final (fake, _) = await open(
        tester,
        MembersState(
          phase: MembersPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(find.text('조 목록을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pump();
      expect(fake.calls, ['load']);
    });

    testWidgets('당겨서 새로고침하면 서버 값을 다시 받는다', (tester) async {
      final (fake, _) = await open(tester, ready());
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();
      expect(fake.calls, ['refresh']);
    });

    testWidgets('조를 누르면 조 상세로 가고 돌아오면 목록을 다시 받는다', (tester) async {
      final (fake, _) = await open(tester, ready());
      await tester.tap(find.widgetWithText(SmashPanel, '월 1-3시'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupDetailPage), findsOneWidget);
      fake.calls.clear();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupDetailPage), findsNothing);
      expect(fake.calls, contains('refresh'));
    });
  });

  group('조 만들기', () {
    Future<(FakeGroupActions,)> openCreate(
      WidgetTester tester, {
      List<MemberGroup> g = groups,
      GroupActionResult? result,
    }) async {
      final (_, act) = await open(
        tester,
        ready(g: g),
        actions: FakeGroupActions(
          result: result ?? const GroupActionResult.ok(),
        ),
      );
      await tester.tap(find.bySemanticsLabel('조 만들기'));
      await tester.pumpAndSettle();
      return (act,);
    }

    testWidgets(
      '앱바의 + 아이콘으로 시트가 열리고 열 가지 조합이 보인다. 이미 만든 조합은 "만들어짐"이고 고를 수 없다',
      (tester) async {
        await openCreate(tester);
        expect(find.text('조 만들기'), findsWidgets);
        expect(inSheet(find.textContaining('만들어짐')), findsNWidgets(2));
        expect(inSheet(find.byType(SmashChip)), findsNWidgets(10));
        expect(find.textContaining('지울 수 없어요'), findsOneWidget);
        final existing = tester.widget<SmashChip>(
          inSheet(find.widgetWithText(SmashChip, '월 1-3시 만들어짐')),
        );
        expect(existing.onPressed, isNull);
      },
    );

    testWidgets('고르기 전에는 만들기 단추가 꺼져 있고, 고르면 개수와 함께 켜진다', (tester) async {
      await openCreate(tester);
      expect(
        tester.widget<SmashButton>(inSheet(button('만들기'))).onPressed,
        isNull,
      );
      await tester.tap(inSheet(find.widgetWithText(SmashChip, '금 1-3시')));
      await tester.tap(inSheet(find.widgetWithText(SmashChip, '금 3-5시')));
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('만들기 (2개)'))).onPressed,
        isNotNull,
      );
    });

    testWidgets('만들면 고른 요일과 시간대 값으로 호출하고 "조를 만들었어요."를 알린다', (tester) async {
      final (act,) = await openCreate(tester);
      await tester.tap(inSheet(find.widgetWithText(SmashChip, '금 1-3시')));
      await tester.tap(inSheet(find.widgetWithText(SmashChip, '목 3-5시')));
      await tester.pump();
      await tester.tap(inSheet(button('만들기 (2개)')));
      await tester.pumpAndSettle();
      expect(act.calls.length, 1);
      expect(act.calls.single, startsWith('createGroups '));
      expect(act.calls.single, contains('FRI/SLOT_13_15'));
      expect(act.calls.single, contains('THU/SLOT_15_17'));
      expect(find.text('조를 만들었어요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('모두 만들어져 있으면 안내가 있고 만들기 단추는 꺼져 있다', (tester) async {
      await openCreate(
        tester,
        g: [
          for (var i = 0; i < 10; i++)
            MemberGroup(
              id: i + 1,
              label: '$i',
              dayOfWeek: ['MON', 'TUE', 'WED', 'THU', 'FRI'][i ~/ 2],
              timeSlot: i.isEven ? 'SLOT_13_15' : 'SLOT_15_17',
            ),
        ],
      );
      expect(find.text('모든 조가 이미 만들어져 있어요.'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(inSheet(button('만들기'))).onPressed,
        isNull,
      );
    });

    testWidgets('저장이 실패하면 시트 안에 이유가 보이고 시트는 열려 있다', (tester) async {
      await openCreate(
        tester,
        result: FakeGroupActions.error(GroupErrorKind.failed),
      );
      await tester.tap(inSheet(find.widgetWithText(SmashChip, '금 1-3시')));
      await tester.pump();
      await tester.tap(inSheet(button('만들기 (1개)')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text(GroupMessages.saveFailed)), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(GroupMessages.saveFailed),
        ),
        findsOneWidget,
        reason: '화면 안 문구와 함께 토스트로도 보인다',
      );
    });

    testWidgets('조가 없을 때 빈 상태의 단추로도 같은 시트가 열린다', (tester) async {
      await open(tester, ready(g: const []));
      await tester.tap(button('조 만들기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(inSheet(find.byType(SmashChip)), findsNWidgets(10));
    });
  });
}
