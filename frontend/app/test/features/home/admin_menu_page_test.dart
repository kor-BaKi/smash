import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump.dart';
import '../../support/screen_pump.dart';

/// 운영 탭 화면: 업무 5묶음(활동과 사진 / 출석 / 부원과 조 / 모집 / 학기와 재정), 기능 10개, 누르면 화면이 위에 쌓인다.
/// 예전 왼쪽 위 메뉴(Drawer)의 10개 기능이 하나도 빠지지 않고 이름도 같다 ("정규활동 일정"만 "정규활동 요일"로 바꿨다).
void main() {
  setUpAll(loadPretendard);

  /// 새 5묶음: 묶음 이름 → 항목 이름 (순서가 업무 빈도순이다)
  const expectedSections = {
    '활동과 사진': ['날짜별 활동 관리'],
    '출석': ['출석 현황'],
    '부원과 조': ['부원 관리', '조 편성 관리'],
    '모집': ['지원서 관리', '지원 폼 관리', '가입코드 관리'],
    '학기와 재정': ['정규활동 요일', '자유활동 기간 설정', '회비 관리'],
  };

  /// 예전 Drawer의 항목 10개 (home_page.dart의 _AdminDrawer): 이름이 바뀐 것은 이름 바꿈 표로 따로 적는다
  const oldDrawerItems = [
    '부원 관리',
    '조 편성 관리',
    '지원서 관리',
    '지원 폼 관리',
    '가입코드 관리',
    '정규활동 일정',
    '날짜별 활동 관리',
    '출석 현황',
    '자유활동 기간 설정',
    '회비 관리',
  ];
  const renamed = {'정규활동 일정': '정규활동 요일'};

  /// 항목마다 확정한 설명 (각 화면의 실제 기능을 코드에서 확인해서 적었다. 근거는 admin_menu_page.dart의 항목별 주석)
  const descriptions = {
    '날짜별 활동 관리': '날짜를 골라 활동을 바꾸고 사진을 올려요',
    '출석 현황': '조별 출석과 미달자, 타조참을 달마다 확인해요',
    '부원 관리': '부원의 조를 바꾸고 자동으로 배정해요',
    '조 편성 관리': '조를 만들고 조장과 부조장을 정해요',
    '지원서 관리': '받은 지원서를 보고 합격과 불합격을 정해요',
    '지원 폼 관리': '지원서 질문과 지원 기간을 정해요',
    '가입코드 관리': '가입코드를 발급하고 켜고 꺼요',
    '정규활동 요일': '활동이 생기는 요일과 시간을 켜고 꺼요',
    '자유활동 기간 설정': '자유활동 기간을 추가하고 지워요',
    '회비 관리': '조별로 회비 납부를 확인해요',
  };

  test('5묶음의 이름, 순서, 항목 이름과 순서가 확정한 대로다 (기능 10개)', () {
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
    expect(adminMenuSections.expand((s) => s.items).length, 10);
  });

  test('예전 Drawer의 기능 10개가 하나도 빠지지 않았다 (이름이 바뀐 것은 정규활동 요일뿐)', () {
    final now = adminMenuSections
        .expand((s) => s.items)
        .map((i) => i.label)
        .toList();
    expect(now.toSet().length, now.length, reason: '중복 없음');
    final expected = [for (final name in oldDrawerItems) renamed[name] ?? name];
    expect(now.toSet(), expected.toSet());
    expect(renamed.length, 1);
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
    expect(descriptions.length, 10);
  });

  test('항목마다 아이콘이 있고 이전 Drawer와 같은 아이콘이다 (묶음 순서대로)', () {
    final icons = adminMenuSections
        .expand((s) => s.items)
        .map((i) => i.icon)
        .toList();
    expect(icons, [
      Icons.event_note_outlined,
      Icons.fact_check_outlined,
      Icons.person_outline,
      Icons.groups_outlined,
      Icons.assignment_outlined,
      Icons.edit_document,
      Icons.key_outlined,
      Icons.calendar_month_outlined,
      Icons.sports_tennis_outlined,
      Icons.wallet_outlined,
    ]);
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

  testWidgets('큰 제목 "운영" 아래에 구역 이름과 항목이 순서대로 보인다', (
    tester,
  ) async {
    await show(tester, sections: stub);
    final big = find.descendant(
      of: find.byType(SmashLargeTitle),
      matching: find.text('운영'),
    );
    expect(big, findsOneWidget);
    expect(
      tester.getBottomLeft(big).dy,
      lessThan(tester.getTopLeft(find.text('가 구역')).dy),
    );
    expect(find.text('가 구역'), findsOneWidget);
    final first = tester.getTopLeft(find.text('첫째')).dy;
    final second = tester.getTopLeft(find.text('둘째')).dy;
    expect(first, lessThan(second));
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

  testWidgets('항목 줄은 높이 56 이상이고 글자 2.0배, 폭 320에서도 넘치지 않는다', (tester) async {
    await show(tester, width: 320, scale: 2.0);
    for (final row in find.byType(SmashListRow).evaluate()) {
      final rect = tester.getRect(find.byWidget(row.widget));
      expect(rect.height, greaterThanOrEqualTo(56));
      expect(rect.right, lessThanOrEqualTo(320.5));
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
          data: AppTheme.dark(),
          child: AdminMenuPage(customSections: stub),
        ),
        width: 360,
      ),
    );
    await tester.pumpAndSettle();

    final inner = tester.element(find.byType(SmashListRow).first);
    expect(Theme.of(inner).brightness, Brightness.light);
    expect(Theme.of(inner).colorScheme.primary, SmashColors.brand);
  });

  testWidgets('항목 10개가 모두 스크롤로 닿는다', (tester) async {
    await show(tester);
    for (final label in expectedSections.values.expand((l) => l)) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      expect(find.text(label), findsOneWidget);
    }
  });
}
