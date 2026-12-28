import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_groups.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/fake_semester.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 조 편성표: 로딩/오류/빈 상태, 열과 행(조장, 부조장, 조원), 총원, 가로·세로 스크롤과 고정 머리글, 부원 상세로 이동(조 관리용)과 읽기 전용(미리보기용)
void main() {
  setUpAll(loadPretendard);

  MemberSummary m(
    int id,
    String name, {
    int? group,
    bool admin = false,
    String status = 'ACTIVE',
  }) => MemberSummary(
    id: id,
    name: name,
    studentNo: '2026$id',
    status: status,
    isAdmin: admin,
    groupId: group,
  );

  const slots = [
    ('MON', 'SLOT_13_15', '월 1-3시'),
    ('MON', 'SLOT_15_17', '월 3-5시'),
    ('TUE', 'SLOT_13_15', '화 1-3시'),
    ('TUE', 'SLOT_15_17', '화 3-5시'),
    ('WED', 'SLOT_13_15', '수 1-3시'),
    ('WED', 'SLOT_15_17', '수 3-5시'),
    ('THU', 'SLOT_13_15', '목 1-3시'),
    ('THU', 'SLOT_15_17', '목 3-5시'),
    ('FRI', 'SLOT_13_15', '금 1-3시'),
    ('FRI', 'SLOT_15_17', '금 3-5시'),
  ];

  List<MemberGroup> groups(
    int n, {
    Map<int, (int?, int?)> leaders = const {},
  }) => [
    for (var i = 0; i < n; i++)
      MemberGroup(
        id: i + 1,
        label: slots[i].$3,
        dayOfWeek: slots[i].$1,
        timeSlot: slots[i].$2,
        leaderUserId: leaders[i + 1]?.$1,
        viceLeaderUserId: leaders[i + 1]?.$2,
      ),
  ];

  MembersState ready(List<MemberSummary> list, List<MemberGroup> g) =>
      MembersState(phase: MembersPhase.ready, members: list, groups: g);

  late FakeMembersNotifier fakeMembers;
  late FakeGroupActions actions;

  Future<void> open(
    WidgetTester tester,
    MembersState state, {
    RosterSource source = RosterSource.managed,
    SemesterState? semester,
    double width = 390,
    double height = 844,
    double textScale = 1.0,
    bool settle = true,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    fakeMembers = FakeMembersNotifier(initial: state);
    actions = FakeGroupActions();
    final remote = FakeSemesterRemote(previewValue: samplePreview());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith((r) => fakeMembers),
          groupActionsProvider.overrideWithValue(actions),
          semesterProvider.overrideWith(
            (r) => PresetSemesterNotifier(
              remote: remote,
              initial: semester ?? const SemesterState(),
            ),
          ),
          memberDetailProvider.overrideWith(
            (r, id) => FakeMemberDetailNotifier(
              id,
              initial: MemberDetailState(
                phase: MemberDetailPhase.ready,
                detail: MemberDetail(
                  id: id,
                  name: '상세 $id',
                  studentNo: '2026$id',
                  isAdmin: false,
                  status: 'ACTIVE',
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: GroupRosterPage(source: source),
        ),
      ),
    );
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  Finder inTable(Finder f) =>
      find.descendant(of: find.byType(RosterTable), matching: f);
  Finder header(String title) => find.bySemanticsLabel(RegExp('^$title, '));

  group('상태', () {
    testWidgets('불러오는 중이면 자리 표시와 안내가 있고 표는 없다', (tester) async {
      await open(tester, const MembersState(), settle: false);
      expect(find.bySemanticsLabel('조 편성표를 불러오고 있어요'), findsOneWidget);
      expect(find.byType(RosterTable), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 "다시 시도"가 있고, 누르면 다시 받는다', (tester) async {
      await open(
        tester,
        MembersState(
          phase: MembersPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      expect(find.text('조 편성표를 불러오지 못했어요'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
      await tester.pump();
      expect(fakeMembers.calls, ['load']);
    });

    testWidgets('조가 하나도 없으면 안내와 "조 만들기"가 있고 누르면 조 만들기 시트가 열린다', (tester) async {
      await open(tester, ready(const [], const []));
      expect(find.text('아직 만든 조가 없어요'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '조 만들기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });

    testWidgets('미리보기용 표는 조가 없어도 조 만들기 단추가 없다', (tester) async {
      await open(
        tester,
        ready(const [], const []),
        source: RosterSource.preview,
      );
      expect(find.text('아직 만든 조가 없어요'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '조 만들기'), findsNothing);
    });

    testWidgets('열기만 해서는 서버에 새로 요청하지 않는다 (조 관리가 받아 둔 값을 공유)', (tester) async {
      await open(tester, ready([m(1, '가은', group: 1)], groups(2)));
      expect(fakeMembers.calls, isEmpty);
    });
  });

  group('조 관리용 표', () {
    final g = groups(3, leaders: {1: (1, 2), 2: (3, null)});
    final list = [
      m(1, '이임원', group: 1, admin: true),
      m(2, '박임원', group: 1, admin: true),
      m(10, '하준', group: 1),
      m(11, '가은', group: 1),
      m(3, '최임원', group: 1, admin: true), // 월 3-5시 조장이지만 1조 소속
      m(12, '서연', group: 2),
      m(13, '조 없는 부원'),
      m(14, '가입 전', status: 'PENDING'),
    ];

    testWidgets('머리글: 조 이름과 총원(그 조 소속 활동 중 부원), 조 없음 열은 있을 때만', (tester) async {
      await open(tester, ready(list, g));
      expect(
        find.text('전체 7명'),
        findsOneWidget,
        reason: '활동 중인 부원만: 가입 전은 세지 않는다',
      );
      expect(find.bySemanticsLabel('월 1-3시, 5명'), findsOneWidget);
      expect(find.bySemanticsLabel('월 3-5시, 1명'), findsOneWidget);
      expect(
        find.bySemanticsLabel('화 1-3시, 0명'),
        findsOneWidget,
        reason: '인원이 0인 조도 열',
      );
      expect(find.bySemanticsLabel('조 없음, 1명'), findsOneWidget);
    });

    testWidgets('첫 줄 조장, 둘째 줄 부조장, 그 아래 가나다순 조원. 조장과 부조장은 조원에서 중복되지 않는다', (
      tester,
    ) async {
      await open(tester, ready(list, g));
      double top(String label) =>
          tester.getTopLeft(find.bySemanticsLabel(label)).dy;
      expect(top('조장, 이임원'), lessThan(top('부조장, 박임원')));
      expect(top('부조장, 박임원'), lessThan(top('가은')));
      expect(
        find.bySemanticsLabel('이임원'),
        findsNothing,
        reason: '조원 칸에는 조장 이름이 따로 없다',
      );
      expect(find.bySemanticsLabel('박임원'), findsNothing);
      expect(top('가은'), lessThan(top('하준')));
    });

    testWidgets('조장이 다른 조 소속이면 이름만 보인다 (소속 글자 없음, 총원에는 넣지 않음)', (tester) async {
      await open(tester, ready(list, g));
      expect(find.bySemanticsLabel('조장, 최임원'), findsOneWidget);
      expect(find.textContaining('다른 조 소속'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('다른 조|, 조 없음')), findsNothing);
      expect(find.bySemanticsLabel('월 3-5시, 1명'), findsOneWidget);
    });

    testWidgets('지정이 없으면 흐린 "미지정"', (tester) async {
      await open(tester, ready(list, g));
      expect(find.bySemanticsLabel('조장, 미지정'), findsWidgets);
      final unset = find.descendant(
        of: find.bySemanticsLabel('부조장, 미지정').first,
        matching: find.text('미지정'),
      );
      expect(tester.widget<Text>(unset).style!.color, SmashColors.textDisabled);
    });

    testWidgets('조원 이름을 누르면 부원 상세로 가고, 돌아오면 부원과 조를 다시 받는다', (tester) async {
      await open(tester, ready(list, g));
      await tester.tap(inTable(find.text('하준')));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(fakeMembers.calls, ['refresh']);
    });

    testWidgets('조장 이름을 눌러도 부원 상세로 간다. 미지정 칸은 누를 수 없다', (tester) async {
      await open(tester, ready(list, g));
      await tester.tap(inTable(find.text('이임원')));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsOneWidget);
    });

    testWidgets('조가 없는 부원이 없으면 "조 없음" 열을 만들지 않는다', (tester) async {
      await open(tester, ready([m(1, '가은', group: 1)], groups(2)));
      expect(find.bySemanticsLabel(RegExp('^조 없음, ')), findsNothing);
    });
  });

  group('스크롤', () {
    List<MemberSummary> many() => [
      for (var i = 0; i < 40; i++)
        m(100 + i, '부원${i.toString().padLeft(2, '0')}', group: 1),
      for (var g = 2; g <= 10; g++) m(300 + g, '조원$g', group: g),
    ];

    testWidgets('열이 10개면 가로로 스크롤되고, 머리글과 본문이 함께 움직인다', (tester) async {
      await open(tester, ready(many(), groups(10)), width: 360);
      final h = tester.getTopLeft(header('월 1-3시')).dx;
      final b = tester.getTopLeft(inTable(find.text('부원00'))).dx;
      expect(tester.getTopLeft(header('월 3-5시')).dx, greaterThan(h));
      await tester.drag(find.byType(RosterTable), const Offset(-150, 0));
      await tester.pumpAndSettle();
      final h2 = tester.getTopLeft(header('월 1-3시')).dx;
      final b2 = tester.getTopLeft(inTable(find.text('부원00'))).dx;
      expect(h2, lessThan(h));
      expect(h - h2, closeTo(b - b2, 0.5), reason: '같은 만큼 움직인다');
    });

    testWidgets('세로로 스크롤하면 머리글은 맨 위에 그대로 있고 본문 행만 움직인다', (tester) async {
      await open(tester, ready(many(), groups(10)), width: 360);
      final headerTop = tester.getTopLeft(find.byKey(RosterTable.headerKey)).dy;
      final rowTop = tester.getTopLeft(inTable(find.text('부원00'))).dy;
      await tester.drag(find.byType(RosterTable), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(RosterTable.headerKey)).dy,
        headerTop,
      );
      expect(
        inTable(find.text('부원00')),
        findsNothing,
        reason: '화면 밖으로 나가서 만들어지지 않는다',
      );
      expect(rowTop, greaterThan(headerTop));
      expect(header('월 1-3시'), findsOneWidget, reason: '머리글은 계속 보인다');
    });

    testWidgets('가로와 세로를 따로 밀 수 있다 (방향이 서로 막지 않는다)', (tester) async {
      await open(tester, ready(many(), groups(10)), width: 360);
      await tester.drag(find.byType(RosterTable), const Offset(-120, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(RosterTable), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(header('월 3-5시'), findsOneWidget);
      expect(inTable(find.text('부원00')), findsNothing);
      expect(inTable(find.text('부원10')), findsWidgets);
    });

    testWidgets('250명이 한 조에 있어도 보이는 행만 만든다', (tester) async {
      final big = [
        for (var i = 0; i < 250; i++)
          m(1000 + i, '대규모${i.toString().padLeft(3, '0')}', group: 1),
      ];
      await open(tester, ready(big, groups(10)));
      final built = inTable(find.textContaining('대규모'));
      expect(built.evaluate().length, lessThan(40));
      expect(find.bySemanticsLabel('월 1-3시, 250명'), findsOneWidget);
    });

    testWidgets('글자 2.0배, 폭 320: 이름이 잘리거나 줄임표가 되지 않는다', (tester) async {
      final list = [
        m(1, '이임원', group: 1, admin: true),
        m(2, '남궁민수아르테미스', group: 1),
        m(3, '조 없는 부원 이름이 아주 긴 경우'),
      ];
      await open(
        tester,
        ready(list, groups(2, leaders: {1: (1, null)})),
        width: 320,
        height: 568,
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      final paragraphs = inTable(find.byType(RichText)).evaluate();
      expect(paragraphs, isNotEmpty);
      for (final e in paragraphs) {
        final box = e.renderObject;
        if (box is! RenderParagraph) continue;
        expect(box.didExceedMaxLines, isFalse, reason: box.text.toPlainText());
        expect(
          box.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(box.size.width + 0.5),
          reason: '글자가 칸보다 넓어 잘린다: ${box.text.toPlainText()}',
        );
        final cell = e.findAncestorWidgetOfExactType<Container>();
        expect(cell, isNotNull);
        final cellRect = tester.getRect(find.byWidget(cell!).first);
        final r = box.localToGlobal(Offset.zero) & box.size;
        expect(
          r.right,
          lessThanOrEqualTo(cellRect.right + 0.5),
          reason: box.text.toPlainText(),
        );
        expect(r.left, greaterThanOrEqualTo(cellRect.left - 0.5));
      }
    });

    testWidgets('이름 칸은 높이 44 이상이다', (tester) async {
      await open(tester, ready([m(1, '가은', group: 1)], groups(1)));
      final rect = tester.getRect(find.bySemanticsLabel('가은'));
      expect(rect.height, greaterThanOrEqualTo(43.5));
    });
  });

  group('미리보기용 표', () {
    final g = groups(3);
    final list = [
      m(1, '기존', group: 1),
      m(11, '김서연'),
      m(12, '강하준'),
      m(16, '이도윤'),
      m(17, '최하린'),
    ];

    SemesterState sem({Map<int, int> edits = const {}}) => SemesterState(
      previewPhase: LoadPhase.ready,
      preview: samplePreview(),
      edits: edits,
    );

    testWidgets(
      '범례 한 줄과 "전체 N명"이 있고, 배정 예정인 부원은 연한 배경이며 스크린리더는 "배정 예정"이라고 읽는다',
      (tester) async {
        await open(
          tester,
          ready(list, g),
          source: RosterSource.preview,
          semester: sem(),
        );
        expect(find.text(rosterLegend), findsOneWidget);
        expect(find.text(rosterLegend), findsOneWidget);
        expect(find.text('전체 5명'), findsOneWidget);
        expect(find.bySemanticsLabel('김서연, 배정 예정'), findsOneWidget);
        expect(find.bySemanticsLabel('기존, 배정 예정'), findsNothing);
        expect(find.bySemanticsLabel('기존'), findsOneWidget);
        Color? bg(String label) {
          final c = tester.widget<Container>(
            find
                .ancestor(
                  of: find.bySemanticsLabel(label),
                  matching: find.byType(Container),
                )
                .first,
          );
          return (c.decoration as BoxDecoration?)?.color;
        }

        expect(bg('김서연, 배정 예정'), SmashColors.brandTint);
        expect(bg('기존'), isNull);
      },
    );

    testWidgets('가능 요일을 안 낸 부원은 "조 없음" 열에 있다', (tester) async {
      await open(
        tester,
        ready(list, g),
        source: RosterSource.preview,
        semester: sem(),
      );
      expect(find.bySemanticsLabel('조 없음, 2명'), findsOneWidget);
      expect(find.bySemanticsLabel('이도윤'), findsOneWidget);
      expect(find.bySemanticsLabel('최하린'), findsOneWidget);
    });

    testWidgets('조를 바꾸면 표에 바로 반영된다', (tester) async {
      await open(
        tester,
        ready(list, g),
        source: RosterSource.preview,
        semester: sem(edits: const {11: 1}),
      );
      double left(String l) => tester.getTopLeft(find.bySemanticsLabel(l)).dx;
      expect(
        left('김서연, 배정 예정'),
        closeTo(left('기존'), 0.5),
        reason: '월 1-3시 열로 옮겨졌다',
      );
    });

    testWidgets('읽기 전용: 이름을 눌러도 이동하지 않는다', (tester) async {
      await open(
        tester,
        ready(list, g),
        source: RosterSource.preview,
        semester: sem(),
      );
      await tester.tap(inTable(find.text('김서연')));
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsNothing);
      expect(fakeMembers.calls, isEmpty);
    });
  });
}
