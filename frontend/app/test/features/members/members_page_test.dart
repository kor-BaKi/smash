import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_page.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 부원 목록: 활동 중인 사람만, 검색과 필터 조합, 요약, 로딩/오류/빈 상태, 새로고침, 상세로 이동
void main() {
  setUpAll(loadPretendard);

  const groups = [
    MemberGroup(id: 1, label: '월요일 오후 조'),
    MemberGroup(id: 2, label: '화요일 저녁 조'),
  ];

  MemberSummary m(
    int id,
    String name,
    String no, {
    int? group,
    bool admin = false,
    String status = 'ACTIVE',
  }) => MemberSummary(
    id: id,
    name: name,
    studentNo: no,
    status: status,
    isAdmin: admin,
    groupId: group,
  );

  List<MemberSummary> members() => [
    m(1, '김서연', '2026001', group: 1, admin: true),
    m(2, '박지후', '2026002', group: 2),
    m(3, '김민수', '2025003'),
    m(4, '가입전씨', '2026004', status: 'PENDING'),
    m(5, '불합격씨', '2026005', status: 'REJECTED'),
  ];

  MembersState ready(List<MemberSummary> list) => MembersState(
    phase: MembersPhase.ready,
    members: list,
    groups: groups,
    unknownStatusCount: list.where((x) => !x.hasKnownStatus).length,
  );

  Future<FakeMembersNotifier> open(
    WidgetTester tester,
    MembersState state, {
    double height = 2400,
    bool settle = true,
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeMembersNotifier(initial: state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith((r) => fake),
          memberDetailProvider.overrideWith(
            (r, id) => FakeMemberDetailNotifier(
              id,
              initial: MemberDetailState(
                phase: MemberDetailPhase.ready,
                detail: MemberDetail(
                  id: id,
                  name: '상세 $id',
                  studentNo: '1',
                  isAdmin: false,
                  status: 'ACTIVE',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: MembersPage()),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 300));
    }
    fake.calls.clear();
    return fake;
  }

  Future<void> tapChip(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(SmashChip, label);
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();
  }

  Finder row(String name) => find.widgetWithText(SmashPanel, name);

  group('목록', () {
    testWidgets('활동 중인 사람만 보이고 가입 전과 불합격은 보이지 않는다', (tester) async {
      await open(tester, ready(members()));
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('박지후'), findsOneWidget);
      expect(find.text('김민수'), findsOneWidget);
      expect(find.text('가입전씨'), findsNothing);
      expect(find.text('불합격씨'), findsNothing);
      expect(find.text('전체 3명'), findsOneWidget);
    });

    testWidgets('줄에는 이름, 학번, 조 칩이 있고 임원은 표시가, 미배정은 노란 칩이 있다', (tester) async {
      await open(tester, ready(members()));
      expect(
        find.descendant(of: row('김서연'), matching: find.text('임원')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row('박지후'), matching: find.text('임원')),
        findsNothing,
      );
      expect(
        find.descendant(of: row('김서연'), matching: find.text('월요일 오후 조')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row('김민수'), matching: find.text('미배정')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row('김민수'), matching: find.text('2025003')),
        findsOneWidget,
      );
    });

    testWidgets('검색은 입력하는 즉시 이름 또는 학번으로 거르고, 요약이 "N명 · 전체 M명"으로 바뀐다', (
      tester,
    ) async {
      await open(tester, ready(members()));
      await tester.enterText(find.byType(TextField), '김');
      await tester.pump();
      expect(find.text('박지후'), findsNothing);
      expect(find.text('2명 · 전체 3명'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '2026002');
      await tester.pump();
      expect(find.text('박지후'), findsOneWidget);
      expect(find.text('김서연'), findsNothing);
      expect(find.text('1명 · 전체 3명'), findsOneWidget);
    });

    testWidgets('필터 칩: 임원, 미배정, 조별. 검색과 함께 적용된다', (tester) async {
      await open(tester, ready(members()));
      await tapChip(tester, '임원');
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('박지후'), findsNothing);
      await tapChip(tester, '미배정');
      expect(find.text('김민수'), findsOneWidget);
      expect(find.text('김서연'), findsNothing);
      await tapChip(tester, '화요일 저녁 조');
      expect(find.text('박지후'), findsOneWidget);
      expect(find.text('김민수'), findsNothing);
      await tester.enterText(find.byType(TextField), '없는이름');
      await tester.pump();
      expect(find.text('찾는 부원이 없어요'), findsOneWidget);
      await tapChip(tester, '전체');
      await tester.enterText(find.byType(TextField), '김');
      await tester.pump();
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('김민수'), findsOneWidget);
    });

    testWidgets('목록은 이름순으로 보인다 (받은 순서와 무관)', (tester) async {
      await open(
        tester,
        ready([
          m(1, '하하', '2026001'),
          m(2, 'bob', '2026002'),
          m(3, '가가', '2026003'),
          m(4, 'Alice', '2026004'),
        ]),
      );
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(
        [top('Alice'), top('bob'), top('가가'), top('하하')],
        [
          ...[top('Alice'), top('bob'), top('가가'), top('하하')],
        ]..sort(),
      );
      expect(top('Alice'), lessThan(top('bob')));
      expect(top('bob'), lessThan(top('가가')));
      expect(top('가가'), lessThan(top('하하')));
    });

    testWidgets('필터 칩 순서: 전체, 임원, 조별(받은 조 순서), 미배정이 맨 끝이다', (tester) async {
      await open(tester, ready(members()));
      double left(String label) =>
          tester.getTopLeft(find.widgetWithText(SmashChip, label)).dx;
      final labels = ['전체', '임원', '월요일 오후 조', '화요일 저녁 조', '미배정'];
      final lefts = [for (final l in labels) left(l)];
      expect(lefts, [...lefts]..sort());
      expect(lefts.toSet().length, labels.length);
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView).first,
          matching: find.byType(SmashChip),
        ),
        findsNWidgets(5),
      );
    });

    testWidgets('검색과 필터 결과가 없으면 안내와 지우기 단추가 있고, 누르면 전체가 돌아온다', (tester) async {
      await open(tester, ready(members()));
      await tester.enterText(find.byType(TextField), '없는이름');
      await tester.pump();
      expect(find.text('찾는 부원이 없어요'), findsOneWidget);
      expect(find.text('활동 중인 부원이 없어요'), findsNothing);
      await tester.tap(find.widgetWithText(SmashButton, '검색과 필터 지우기'));
      await tester.pump();
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('전체 3명'), findsOneWidget);
    });

    testWidgets('부원이 아예 없으면 다른 빈 상태를 보인다 (활동 중이 아닌 사람만 있어도)', (tester) async {
      await open(tester, ready([m(4, '가입전씨', '1', status: 'PENDING')]));
      expect(find.text('활동 중인 부원이 없어요'), findsOneWidget);
      expect(find.text('찾는 부원이 없어요'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('모르는 상태의 계정은 목록에 넣지 않고 몇 개가 빠졌는지 알린다', (tester) async {
      await open(
        tester,
        ready([...members(), m(9, '새상태', '9', status: 'SUSPENDED')]),
      );
      expect(find.text('새상태'), findsNothing);
      expect(find.text('상태를 알 수 없는 계정 1개는 목록에 넣지 않았어요.'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 로딩 표시만, 실패하면 이유와 "다시 시도"가 있고 누르면 다시 받는다', (
      tester,
    ) async {
      await open(tester, const MembersState(), settle: false);
      expect(find.bySemanticsLabel('부원 목록을 불러오고 있어요'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('불러오기 실패: 다시 시도', (tester) async {
      final fake = await open(
        tester,
        MembersState(
          phase: MembersPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(find.text('부원 목록을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
      await tester.pump();
      expect(fake.calls, ['load']);
    });

    testWidgets('당겨서 새로고침하면 서버 값을 다시 받고, 실패하면 이전 목록이라고 알린다', (tester) async {
      final fake = await open(tester, ready(members()));
      fake.refreshResult = false;
      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await indicator.onRefresh();
      await tester.pumpAndSettle();
      expect(fake.calls, ['refresh']);
      expect(find.textContaining('새로고침하지 못했어요'), findsOneWidget);
      expect(find.text('김서연'), findsOneWidget, reason: '보이던 목록 유지');
    });

    testWidgets('부원이 많아도 보이는 줄만 만든다 (300명)', (tester) async {
      final many = [
        for (var i = 0; i < 300; i++)
          m(100 + i, '부원$i', '2026${1000 + i}', group: i.isEven ? 1 : null),
      ];
      await open(tester, ready(many), height: 844);
      expect(find.text('전체 300명'), findsOneWidget);
      expect(find.byType(SmashPanel).evaluate().length, lessThan(40));
    });

    testWidgets('줄을 누르면 상세 페이지로 가고 뒤로 가면 목록이다', (tester) async {
      await open(tester, ready(members()));
      await tester.tap(row('박지후'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsNothing);
      expect(find.byType(MembersPage), findsOneWidget);
    });

    testWidgets('상세에서 삭제하고 돌아오면 안내하고 목록을 다시 받는다', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeMembersNotifier(initial: ready(members()));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            membersProvider.overrideWith((r) => fake),
            memberDetailProvider.overrideWith(
              (r, id) => FakeMemberDetailNotifier(
                id,
                initial: MemberDetailState(
                  phase: MemberDetailPhase.ready,
                  detail: MemberDetail(
                    id: id,
                    name: '박지후',
                    studentNo: '1',
                    isAdmin: false,
                    status: 'ACTIVE',
                  ),
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: MembersPage()),
        ),
      );
      await tester.pumpAndSettle();
      fake.calls.clear();
      await tester.tap(row('박지후'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '부원 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.widgetWithText(SmashButton, '부원 삭제하기'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsNothing);
      expect(find.text('박지후님을 삭제했어요.'), findsOneWidget);
      expect(fake.calls, contains('refresh'));
    });
  });
}
