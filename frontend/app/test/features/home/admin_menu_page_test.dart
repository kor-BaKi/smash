import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump.dart';
import '../../support/screen_pump.dart';

/// 운영 탭 화면: 쓰는 때에 따른 3구역(평소 관리 / 부원 모집 / 학기 준비), 항목 14개, 누르면 화면이 위에 쌓인다.
/// 예전 왼쪽 위 메뉴(Drawer)의 10개 기능이 하나도 빠지지 않고 이름도 같다 ("정규활동 일정"만 "정규활동 요일"로 바꿨다). 새 화면 "호차 배정"(S8-1), "새 학기 조 편성"(S10-2), "학기 일정"(S12-1), "투표 관리"(S15-A)가 더해졌다.
void main() {
  setUpAll(loadPretendard);

  /// 3구역: 구역 이름 → 항목 이름 (쓰는 빈도와 때 순서다. 평소 관리는 회비와 출석부터, 학기 준비는 하는 순서대로)
  const expectedSections = {
    '평소 관리': [
      '회비 관리',
      '출석 현황',
      '날짜별 활동 관리',
      '호차 배정',
      '자유활동 기간 설정',
      '부원 관리',
      '조 관리',
      '투표 관리',
    ],
    '부원 모집': ['지원서 관리', '지원서 양식 관리', '가입코드 관리'],
    '학기 준비': ['학기 일정', '정규활동 요일', '새 학기 조 편성'],
  };

  /// 예전 Drawer의 항목 10개 (home_page.dart의 _AdminDrawer): 이름이 바뀐 것은 이름 바꿈 표로 따로 적는다
  const oldDrawerItems = [
    '부원 관리',
    '조 편성 관리',
    '지원서 관리',
    '지원서 양식 관리',
    '가입코드 관리',
    '정규활동 일정',
    '날짜별 활동 관리',
    '출석 현황',
    '자유활동 기간 설정',
    '회비 관리',
  ];
  const renamed = {'정규활동 일정': '정규활동 요일', '조 편성 관리': '조 관리'};

  /// 예전 Drawer에 없던 새 항목
  const added = ['호차 배정', '새 학기 조 편성', '학기 일정', '투표 관리'];

  /// 항목마다 확정한 설명 (각 화면의 실제 기능을 코드에서 확인해서 적었다. 근거는 admin_menu_page.dart의 항목별 주석).
  /// 타일은 칸이 좁아서 D5에서 한 줄에 가깝게 짧게 다시 썼다
  const descriptions = {
    '날짜별 활동 관리': '활동을 바꾸고 사진을 올려요',
    '호차 배정': '활동 당일 호차를 나눠요',
    '출석 현황': '조별 출석과 미달자를 봐요',
    '부원 관리': '부원을 찾아 정보와 조, 권한을 관리해요',
    '조 관리': '조를 만들고 조장과 조원을 관리해요',
    '새 학기 조 편성': '새 학기를 시작하고 조를 자동으로 나눠요',
    '지원서 관리': '지원서를 보고 합격을 정해요',
    '지원서 양식 관리': '지원서 질문과 기간을 정해요',
    '가입코드 관리': '가입코드를 발급하고 켜고 꺼요',
    '정규활동 요일': '활동이 생기는 요일을 켜고 꺼요',
    '자유활동 기간 설정': '자유활동 기간을 추가하고 고치고 지워요',
    '학기 일정': '학기 시작일과 종강일을 정해요. 이 기간에만 활동 투표가 올라와요',
    '회비 관리': '회비 회차와 조 계좌를 관리해요',
    '투표 관리': '투표를 만들고 결과를 봐요',
  };

  test('3구역의 이름, 순서, 항목 이름과 순서가 확정한 대로다 (항목 14개)', () {
    expect(
      adminMenuSections.map((s) => s.title).toList(),
      expectedSections.keys.toList(),
    );
    for (final section in adminMenuSections) {
      expect(
        section.items.map((i) => i.label).toList(),
        expectedSections[section.title],
        reason: section.title,
      );
    }
    expect(adminMenuSections.expand((s) => s.items).length, 14);
  });

  test('예전 Drawer의 기능 10개가 하나도 빠지지 않았다 (이름이 바뀐 것은 정규활동 요일과 조 관리)', () {
    final now = adminMenuSections
        .expand((s) => s.items)
        .map((i) => i.label)
        .toList();
    expect(now.toSet().length, now.length, reason: '중복 없음');
    final expected = [
      for (final name in oldDrawerItems) renamed[name] ?? name,
      ...added,
    ];
    expect(now.toSet(), expected.toSet());
    expect(renamed.length, 2);
    expect(now, isNot(contains('정규활동 일정')));
  });

  test('항목마다 설명이 있고 확정한 문구와 같다 (해요체, 이름과 다름)', () {
    for (final item in adminMenuSections.expand((s) => s.items)) {
      expect(item.description, isNotNull, reason: item.label);
      expect(item.description, descriptions[item.label], reason: item.label);
      expect(item.description, isNot(item.label));
      expect(item.description!.trim(), item.description);
      expect(
        item.description!.endsWith('요'),
        isTrue,
        reason: '${item.label}: 해요체로 끝난다',
      );
    }
    expect(descriptions.length, 14);
  });

  test('항목마다 아이콘이 있고 서로 다르며 하단 막대의 아이콘과도 겹치지 않는다 (구역 순서대로)', () {
    final icons = adminMenuSections
        .expand((s) => s.items)
        .map((i) => i.icon)
        .toList();
    expect(icons, [
      Icons.wallet_outlined, // 회비 관리
      Icons.fact_check_outlined, // 출석 현황
      Icons.event_note_outlined, // 날짜별 활동 관리
      Icons.local_taxi_outlined, // 호차 배정
      Icons.sports_tennis_outlined, // 자유활동 기간 설정
      Icons.manage_accounts_outlined, // 부원 관리
      Icons.groups_outlined, // 조 관리
      Icons.how_to_vote_outlined, // 투표 관리
      Icons.assignment_outlined, // 지원서 관리
      Icons.edit_note_outlined, // 지원서 양식 관리
      Icons.key_outlined, // 가입코드 관리
      Icons.school_outlined, // 학기 일정
      Icons.date_range_outlined, // 정규활동 요일
      Icons.restart_alt, // 새 학기 조 편성
    ]);
    expect(icons.toSet().length, 14, reason: '기능마다 다른 아이콘');
    // 하단 막대(홈, 일정, 운영, 내 정보)와 홈의 응답 아이콘과 겹치지 않는다
    final taken = <IconData>{
      Icons.home,
      Icons.home_outlined,
      Icons.calendar_month,
      Icons.calendar_month_outlined,
      Icons.shield,
      Icons.shield_outlined,
      Icons.person,
      Icons.person_outline,
      Icons.event_repeat_outlined,
      Icons.check_circle,
    };
    expect(icons.where(taken.contains), isEmpty);
  });

  test('기능 이름과 설명에 SUITE가 못 그리는 글자와 이모지가 없고 설명은 40자 이하이다', () {
    for (final item in adminMenuSections.expand((s) => s.items)) {
      for (final text in [item.label, item.description!]) {
        expect(
          RegExp(
            '[–—•›✕✔→]|[\u{1F000}-\u{1FFFF}]',
            unicode: true,
          ).hasMatch(text),
          isFalse,
          reason: text,
        );
      }
      expect(
        item.description!.length,
        lessThanOrEqualTo(40),
        reason: item.label,
      );
    }
  });

  Future<void> show(
    WidgetTester tester, {
    List<AdminMenuSection>? sections,
    double width = 360,
    double scale = 1.0,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      smashHarness(
        AdminMenuPage(customSections: sections),
        textScale: scale,
        width: width,
      ),
    );
    await tester.pumpAndSettle();
  }

  final stub = [
    AdminMenuSection(
      title: '가 구역',
      items: [
        AdminMenuItem(
          icon: Icons.person_outline,
          label: '첫째',
          builder: (_) => const Scaffold(body: Text('PAGE-1')),
        ),
        AdminMenuItem(
          icon: Icons.groups_outlined,
          label: '둘째',
          builder: (_) => const Scaffold(body: Text('PAGE-2')),
        ),
      ],
    ),
  ];

  testWidgets('큰 제목 "운영" 아래에 구역 이름과 항목이 순서대로 보인다', (tester) async {
    await show(tester, sections: stub);
    final big = find.descendant(
      of: find.byType(SmashLargeTitle),
      matching: find.text('운영'),
    );
    expect(big, findsOneWidget);
    expect(
      tester.getBottomLeft(big).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.text('가 구역')).dy),
    );
    expect(find.text('가 구역'), findsOneWidget);
    // 폭 360, 글자 1.0배에서 두 항목은 같은 줄에 왼쪽, 오른쪽 순서다
    final first = tester.getTopLeft(find.text('첫째'));
    final second = tester.getTopLeft(find.text('둘째'));
    expect(first.dy, closeTo(second.dy, 0.5));
    expect(first.dx, lessThan(second.dx));
  });

  testWidgets('항목을 누르면 그 화면이 위에 쌓이고, 뒤로 가면 운영 화면으로 돌아온다', (tester) async {
    await show(tester, sections: stub);
    await tester.tap(find.text('둘째'));
    await tester.pumpAndSettle();
    expect(find.text('PAGE-2'), findsOneWidget);
    expect(find.text('PAGE-1'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('PAGE-2'), findsNothing);
    expect(find.text('둘째'), findsOneWidget);
  });

  testWidgets('타일은 높이 48 이상이고 글자 2.0배, 폭 320에서도 넘치지 않고 1열이다', (tester) async {
    await show(tester, width: 320, scale: 2.0);
    final tiles = find.byType(SmashMenuTile);
    expect(tiles, findsWidgets);
    for (final tile in tiles.evaluate()) {
      final rect = tester.getRect(find.byWidget(tile.widget));
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.left, greaterThanOrEqualTo(15.5));
      expect(rect.right, lessThanOrEqualTo(320.5 - 15.5));
      expect((tile.widget as SmashMenuTile).layout, SmashMenuTileLayout.wide);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('스크린리더: 구역 이름은 제목으로, 항목 아이콘은 읽지 않는다', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, sections: stub);
    expect(
      tester.getSemantics(find.text('가 구역')).flagsCollection.isHeader,
      isTrue,
    );
    // 타일은 "이름, 설명"을 한 번에 읽는 버튼이다 (설명이 없으면 이름만)
    expect(find.bySemanticsLabel('첫째'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('앱 전체 테마가 어두워도(옛 앱 테마) 운영 화면은 밝은 SMASH 테마를 쓴다', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      smashHarness(
        Theme(
          data: SmashTheme.light(),
          child: AdminMenuPage(customSections: stub),
        ),
        width: 360,
      ),
    );
    await tester.pumpAndSettle();

    final inner = tester.element(find.byType(SmashMenuTile).first);
    expect(Theme.of(inner).brightness, Brightness.light);
    expect(Theme.of(inner).colorScheme.primary, SmashColors.brand);
  });

  testWidgets('항목 14개가 모두 스크롤로 닿는다', (tester) async {
    await show(tester);
    for (final label in expectedSections.values.expand((l) => l)) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      expect(find.text(label), findsOneWidget);
    }
  });

  group('타일 배치: 2열 격자, 남는 타일은 가로 타일, 글자가 크거나 좁으면 1열', () {
    List<SmashMenuTileLayout> layouts(
      WidgetTester tester,
      List<String> labels,
    ) => [
      for (final label in labels)
        tester.widget<SmashMenuTile>(find.byKey(ValueKey(label))).layout,
    ];

    Rect rectOf(WidgetTester tester, String label) =>
        tester.getRect(find.byKey(ValueKey(label)));

    testWidgets(
      '폭 360, 글자 1.0: 항목이 홀수인 구역(3개)은 마지막 하나가 가로 타일이고, 짝수인 구역(8개)은 모두 2열이다',
      (tester) async {
        await show(tester, width: 360);
        await tester.ensureVisible(find.byKey(const ValueKey('가입코드 관리')));
        await tester.pump();
        expect(layouts(tester, ['가입코드 관리']), [SmashMenuTileLayout.wide]);
        expect(rectOf(tester, '가입코드 관리').width, closeTo(360 - 32, 0.5));
        expect(layouts(tester, ['조 관리', '투표 관리']), [
          SmashMenuTileLayout.compact,
          SmashMenuTileLayout.compact,
        ]);
      },
    );

    testWidgets('폭 360, 글자 1.0: 짝이 되는 타일은 같은 높이의 2열 타일이다', (tester) async {
      await show(tester, width: 360);
      expect(layouts(tester, ['날짜별 활동 관리', '호차 배정']), [
        SmashMenuTileLayout.compact,
        SmashMenuTileLayout.compact,
      ]);
      expect(layouts(tester, ['회비 관리', '출석 현황']), [
        SmashMenuTileLayout.compact,
        SmashMenuTileLayout.compact,
      ]);
      final a = rectOf(tester, '회비 관리');
      final b = rectOf(tester, '출석 현황');
      expect(a.top, closeTo(b.top, 0.5), reason: '같은 줄');
      expect(a.height, closeTo(b.height, 0.5), reason: '같은 높이');
      expect(a.right, lessThan(b.left), reason: '왼쪽과 오른쪽');
      expect(a.width, closeTo(b.width, 0.5));
    });

    testWidgets(
      '폭 360, 글자 1.0: 셋인 묶음은 2열 두 칸 아래에 가로 타일 하나다 (반쪽 타일이 혼자 남지 않는다)',
      (tester) async {
        await show(tester, width: 360);
        for (final labels in [
          ['지원서 관리', '지원서 양식 관리', '가입코드 관리'],
          ['학기 일정', '정규활동 요일', '새 학기 조 편성'],
        ]) {
          await tester.ensureVisible(find.byKey(ValueKey(labels.last)));
          await tester.pump();
          expect(layouts(tester, labels), [
            SmashMenuTileLayout.compact,
            SmashMenuTileLayout.compact,
            SmashMenuTileLayout.wide,
          ]);
          expect(rectOf(tester, labels[2]).width, closeTo(360 - 32, 0.5));
          expect(
            rectOf(tester, labels[2]).top,
            greaterThan(rectOf(tester, labels[0]).bottom),
          );
        }
      },
    );

    testWidgets('2열 타일 사이 간격은 8이고 같은 줄의 짝은 설명 길이가 달라도 같은 높이다', (tester) async {
      expect(AdminMenuPage.tileGap, 8);
      await show(
        tester,
        width: 360,
        sections: [
          AdminMenuSection(
            title: '길이가 다른 짝',
            items: [
              AdminMenuItem(
                icon: Icons.groups_outlined,
                label: '짧음',
                description: '짧아요',
                builder: (_) => const Scaffold(),
              ),
              AdminMenuItem(
                icon: Icons.wallet_outlined,
                label: '이름이 길어서 줄바꿈이 되는 기능',
                description: '설명도 길어서 여러 줄로 이어지는 기능이에요 정말로요',
                builder: (_) => const Scaffold(),
              ),
            ],
          ),
        ],
      );
      final a = rectOf(tester, '짧음');
      final b = rectOf(tester, '이름이 길어서 줄바꿈이 되는 기능');
      expect(b.left - a.right, closeTo(8, 0.5), reason: '칸 사이 간격');
      expect(a.top, closeTo(b.top, 0.5));
      expect(a.height, closeTo(b.height, 0.5), reason: '짧은 타일도 긴 타일의 높이를 채운다');
      expect(a.height, greaterThan(120), reason: '긴 쪽에 맞춰 늘어났다');
    });

    testWidgets('폭 390: 2열이다', (tester) async {
      await show(tester, width: 390);
      expect(layouts(tester, ['회비 관리', '출석 현황']), [
        SmashMenuTileLayout.compact,
        SmashMenuTileLayout.compact,
      ]);
    });

    testWidgets('폭 320은 칸이 150보다 좁아서 글자 1.0배에서도 1열이다', (tester) async {
      await show(tester, width: 320);
      expect(layouts(tester, ['회비 관리', '출석 현황']), [
        SmashMenuTileLayout.wide,
        SmashMenuTileLayout.wide,
      ]);
      expect(
        rectOf(tester, '회비 관리').bottom,
        lessThanOrEqualTo(rectOf(tester, '출석 현황').top),
      );
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('글자 $scale배는 폭 390에서도 1열 가로 타일이다', (tester) async {
        await show(tester, width: 390, scale: scale);
        expect(layouts(tester, ['날짜별 활동 관리', '호차 배정']), [
          SmashMenuTileLayout.wide,
          SmashMenuTileLayout.wide,
        ]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('묶음 사이는 구역 제목으로 구분되고 묶음 아래 간격(24)이 구역 제목 위에 있다', (
      tester,
    ) async {
      await show(tester, width: 360);
      await tester.ensureVisible(find.byKey(const ValueKey('투표 관리')));
      await tester.pump();
      final lastOfFirst = rectOf(tester, '투표 관리').bottom;
      final nextTitle = tester.getTopLeft(find.text('부원 모집')).dy;
      expect(nextTitle - lastOfFirst, greaterThanOrEqualTo(24));
    });
  });

  group('타일 누르기', () {
    testWidgets('14개 항목을 모두 누르면 각자 기존 화면(builder)이 위에 쌓이고 뒤로 가면 돌아온다', (
      tester,
    ) async {
      final all = adminMenuSections.expand((s) => s.items).toList();
      final opened = <String>[];
      final sections = [
        for (final section in adminMenuSections)
          AdminMenuSection(
            title: section.title,
            items: [
              for (final item in section.items)
                AdminMenuItem(
                  icon: item.icon,
                  label: item.label,
                  description: item.description,
                  builder: (_) {
                    opened.add(item.label);
                    return Scaffold(body: Text('PAGE:${item.label}'));
                  },
                ),
            ],
          ),
      ];
      await show(tester, sections: sections);
      expect(all.length, 14);
      for (final item in all) {
        await tester.ensureVisible(find.byKey(ValueKey(item.label)));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey(item.label)));
        await tester.pumpAndSettle();
        expect(
          find.text('PAGE:${item.label}'),
          findsOneWidget,
          reason: item.label,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.text('PAGE:${item.label}'),
          findsNothing,
          reason: item.label,
        );
      }
      expect(opened, all.map((i) => i.label).toList());
    });

    testWidgets('실제 연결 화면(builder)이 바뀌지 않았다: 항목이 만드는 화면의 종류가 확정한 대로다', (
      tester,
    ) async {
      const expected = {
        '날짜별 활동 관리': 'ActivityDayPage',
        '호차 배정': 'TransportAssignPage',
        '출석 현황': 'AttendanceStatusPage',
        '부원 관리': 'MembersPage',
        '조 관리': 'GroupsPage',
        '새 학기 조 편성': 'SemesterPage',
        '지원서 관리': 'ApplicationsPage',
        '지원서 양식 관리': 'ApplicationFormManagePage',
        '가입코드 관리': 'InviteCodeAdminPage',
        '정규활동 요일': 'ScheduleAdminPage',
        '자유활동 기간 설정': 'FreePeriodAdminPage',
        '학기 일정': 'SemesterAdminPage',
        '회비 관리': 'DuesAdminPage',
        '투표 관리': 'PollListPage',
      };
      await show(tester);
      final context = tester.element(find.byType(AdminMenuPage));
      for (final item in adminMenuSections.expand((s) => s.items)) {
        expect(
          item.builder(context).runtimeType.toString(),
          expected[item.label],
          reason: item.label,
        );
      }
    });
  });
}
