import 'dart:io';

import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/tokens.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_participation_sheet.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/model/member_register_model.dart';
import 'package:app/features/home/page/participation_sheet.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/participation_sheet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

ParticipantInfo p(int id, String name, [String? travel]) =>
    ParticipantInfo(userId: id, name: name, travelType: travel);

RegisteredMember m(int id, String name, {String status = 'ACTIVE'}) =>
    RegisteredMember(id: id, name: name, studentNo: '2026$id', status: status);

ActivityDetail detail({
  List<ParticipantInfo> regular = const [],
  List<ParticipantInfo> carryover = const [],
  List<ParticipantInfo> otherGroup = const [],
  List<ParticipantInfo> freeAttend = const [],
  List<ParticipantInfo> absent = const [],
}) => ActivityDetail(
  activityId: 1,
  activityDate: '2026-12-10',
  groupLabel: '목 1-3시',
  activityType: 'REGULAR',
  isCancelled: false,
  summary: ActivitySummary(
    regular: regular.length,
    carryover: carryover.length,
    otherGroup: otherGroup.length,
    freeAttend: freeAttend.length,
    absent: absent.length,
  ),
  participants: ActivityParticipants(
    regular: regular,
    carryover: carryover,
    otherGroup: otherGroup,
    freeAttend: freeAttend,
    absent: absent,
  ),
);

final base = detail(
  regular: [
    p(2, '임원', 'TOGETHER'),
    p(3, '김하늘', 'TOGETHER'),
    p(4, '박바다', 'ALONE'),
    p(5, '이구름'),
  ],
  carryover: [p(6, '한솔', 'TOGETHER')],
  otherGroup: [p(7, '윤서진', 'ALONE')],
  freeAttend: [p(10, '정다온', 'TOGETHER')],
  absent: [p(9, '조은우', 'ALONE'), p(8, '강하준')],
);

ParticipationSheetState ready(
  ActivityDetail d, {
  List<RegisteredMember>? members,
  SheetSideStatus membersStatus = SheetSideStatus.ready,
  bool? hasTransport,
  SheetSideStatus transportStatus = SheetSideStatus.ready,
}) => ParticipationSheetState(
  phase: SheetPhase.ready,
  detail: d,
  members:
      members ??
      [
        m(2, '임원'),
        m(3, '김하늘'),
        m(20, '배도윤'),
        m(21, '남서연'),
        m(22, '대기중', status: 'PENDING'),
      ],
  membersStatus: membersStatus,
  hasTransport: hasTransport,
  transportStatus: transportStatus,
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late FakeParticipationSheetNotifier fake;
  bool? result;

  Future<void> open(
    WidgetTester tester,
    ParticipationSheetState state, {
    bool isAdmin = true,
    SheetFilter? filter,
    Size size = const Size(390, 1800),
    double scale = 1.0,
    bool settle = true,
  }) async {
    result = null;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: UserInfo(
                  id: 2,
                  name: '임원',
                  role: isAdmin ? 'ADMIN' : 'MEMBER',
                  studentNo: '1',
                  groupId: 1,
                ),
              ),
            ),
          ),
          participationSheetProvider.overrideWith(
            (r, key) =>
                fake = FakeParticipationSheetNotifier(key, initial: state),
          ),
        ],
        child: MaterialApp(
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
                  onPressed: () async {
                    result = await showParticipationSheet(
                      context,
                      activityId: 1,
                      groupId: 5,
                      title: '12월 10일 목 1-3시',
                      isAdmin: isAdmin,
                      preset: filter == null
                          ? null
                          : ParticipationSheetPreset(filter: filter),
                    );
                  },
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

  /// 요약 칸 (참여, 불참, 미응답)
  Finder cell(String name) => find.byKey(ValueKey('cell-$name'));
  Finder cellCount(String name, String count) =>
      find.descendant(of: cell(name), matching: text(count));

  /// 화면 위에서 아래로 보이는 이름 순서
  List<String> order(WidgetTester tester, List<String> names) {
    final tops = {for (final n in names) n: tester.getTopLeft(find.text(n)).dy};
    return names.toList()..sort((a, b) => tops[a]!.compareTo(tops[b]!));
  }

  group('요약 칸', () {
    testWidgets('부원에게는 [참여] [불참] 두 칸이고 숫자 뒤에 "명"이 없다. 참여는 네 종류의 이름 수 합이다', (
      tester,
    ) async {
      await open(tester, ready(base), isAdmin: false);
      expect(text('참여 현황'), findsOneWidget);
      expect(text('12월 10일 목 1-3시'), findsOneWidget);
      expect(cell('participating'), findsOneWidget);
      expect(cell('absent'), findsOneWidget);
      expect(cell('noResponse'), findsNothing);
      // 참여 4 + 이월 1 + 타조참 1 + 자유참석 1 = 7, 불참 2
      expect(cellCount('participating', '7'), findsOneWidget);
      expect(cellCount('absent', '2'), findsOneWidget);
      expect(
        find.textContaining('명').evaluate().where((e) {
          final w = e.widget as Text;
          return w.data == '7명' || w.data == '2명';
        }),
        isEmpty,
        reason: '칸 숫자에는 "명"을 붙이지 않는다',
      );
      expect(find.byType(SmashChip), findsNothing, reason: '알약 칩이 아니다');
    });

    testWidgets('임원에게는 셋째로 [미응답] 칸이 붙는다', (tester) async {
      await open(tester, ready(base));
      expect(cell('noResponse'), findsOneWidget);
      expect(cellCount('noResponse', '2'), findsOneWidget);
    });

    testWidgets('칸은 가로로 놓이고 폭이 같고 사이가 8이며 높이가 같다. 바깥을 감싸는 큰 틀이 없다', (
      tester,
    ) async {
      await open(tester, ready(base));
      final a = tester.getRect(cell('participating'));
      final b = tester.getRect(cell('absent'));
      final c = tester.getRect(cell('noResponse'));
      expect(a.top, closeTo(b.top, 0.5));
      expect(b.top, closeTo(c.top, 0.5));
      expect(a.width, closeTo(b.width, 0.5));
      expect(b.width, closeTo(c.width, 0.5));
      expect(b.left - a.right, closeTo(8, 0.5));
      expect(c.left - b.right, closeTo(8, 0.5));
      expect(a.height, closeTo(b.height, 0.5));
      expect(a.height, greaterThanOrEqualTo(44));
      // 칸 셋을 감싸는 장식 상자(바깥 틀)가 없다: 칸들의 조상 중 칸 폭 전체를 테두리로 두른 상자는 없다
      final row = tester.getRect(
        find
            .ancestor(of: cell('participating'), matching: find.byType(Row))
            .first,
      );
      expect(row.left, closeTo(a.left, 0.5));
      expect(row.right, closeTo(c.right, 0.5));
    });

    testWidgets('글자가 아주 크면 칸이 세로로 쌓이고 이름이 글자마다 줄바꿈되지 않는다 (글자 2.0, 폭 320)', (
      tester,
    ) async {
      await open(tester, ready(base), size: const Size(320, 900), scale: 2.0);
      final a = tester.getRect(cell('participating'));
      final b = tester.getRect(cell('absent'));
      final c = tester.getRect(cell('noResponse'));
      expect(a.left, closeTo(b.left, 0.5));
      expect(a.width, closeTo(b.width, 0.5));
      expect(b.top - a.bottom, closeTo(8, 0.5));
      expect(c.top - b.bottom, closeTo(8, 0.5));
      // "미응답"이 한 줄로 보인다 (글자마다 줄바꿈되지 않는다)
      final label = tester.getSize(
        find.descendant(of: cell('noResponse'), matching: text('미응답')),
      );
      expect(label.height, lessThan(40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('칸 모양은 흰 바탕에 얇은 테두리의 작은 둥근 사각형이다 (알약이 아니다)', (tester) async {
      await open(tester, ready(base));
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(of: cell('absent'), matching: find.byType(DecoratedBox))
            .first,
      );
      final deco = box.decoration as BoxDecoration;
      expect(deco.color, SmashColors.surface);
      expect((deco.borderRadius as BorderRadius).topLeft.x, 6);
      expect((deco.border as Border).top.width, 1);
      expect((deco.border as Border).top.color, SmashColors.brandTint);
    });

    testWidgets('숫자는 큰 굵은 숫자이고 참여 칸의 숫자는 주색 deep이다', (tester) async {
      await open(tester, ready(base));
      Text numberIn(String name, String count) => tester.widget<Text>(
        find.descendant(
          of: cell(name),
          matching: find.byWidgetPredicate((w) => w is Text && w.data == count),
        ),
      );
      final p7 = numberIn('participating', '7');
      final a2 = numberIn('absent', '2');
      expect(p7.style?.fontSize, 24);
      expect(p7.style?.fontWeight, FontWeight.w700);
      expect(p7.style?.color, SmashColors.brandDeep);
      expect(a2.style?.color, SmashColors.text);
    });

    testWidgets('칸을 누르면 그 종류만 걸러 보이고 다시 누르면 전체로 돌아온다 (눌린 칸은 굵은 테두리와 꽉 찬 아이콘)', (
      tester,
    ) async {
      await open(tester, ready(base));
      BoxDecoration decoOf(String name) =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: cell(name),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect((decoOf('absent').border as Border).top.width, 1);
      expect(
        find.descendant(
          of: cell('absent'),
          matching: find.byIcon(Icons.person_off_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(cell('absent'));
      await tester.pump();
      expect((decoOf('absent').border as Border).top.width, 2);
      expect((decoOf('absent').border as Border).top.color, SmashColors.brand);
      expect(
        find.descendant(
          of: cell('absent'),
          matching: find.byIcon(Icons.person_off),
        ),
        findsOneWidget,
      );
      expect(text('강하준'), findsOneWidget);
      expect(text('김하늘'), findsNothing);
      expect(text('함께 이동 4명'), findsNothing);

      await tester.tap(cell('absent'));
      await tester.pump();
      expect((decoOf('absent').border as Border).top.width, 1);
      expect(text('김하늘'), findsOneWidget);
    });

    testWidgets('다른 칸을 누르면 그 칸으로 바뀐다', (tester) async {
      await open(tester, ready(base));
      await tester.tap(cell('absent'));
      await tester.pump();
      await tester.tap(cell('participating'));
      await tester.pump();
      expect(text('강하준'), findsNothing);
      expect(text('김하늘'), findsOneWidget);
    });

    testWidgets('스크린리더: "참여 7명"과 눌렸을 때 "참여 7명, 선택됨"으로 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, ready(base));
      expect(find.bySemanticsLabel('참여 7명'), findsOneWidget);
      expect(
        find.bySemanticsLabel('불참 2명'),
        findsWidgets,
        reason: '칸과 묶음 제목이 같은 말이다',
      );
      expect(find.bySemanticsLabel('미응답 2명'), findsOneWidget);
      await tester.tap(cell('participating'));
      await tester.pump();
      expect(find.bySemanticsLabel('참여 7명, 선택됨'), findsOneWidget);
      expect(find.bySemanticsLabel('불참 2명'), findsWidgets);
      handle.dispose();
    });

    testWidgets('응답이 하나도 없으면 칸은 0이고 안내한다', (tester) async {
      await open(
        tester,
        ready(detail(), members: [m(3, '김하늘')]),
        isAdmin: false,
      );
      expect(cellCount('participating', '0'), findsOneWidget);
      expect(cellCount('absent', '0'), findsOneWidget);
      expect(text('아직 응답한 사람이 없어요'), findsOneWidget);
      expect(find.textContaining('명'), findsNothing, reason: '묶음 제목이 없다');
    });

    testWidgets('한 쪽만 0인 칸을 누르면 그 쪽이 비어 있다고 안내한다', (tester) async {
      await open(
        tester,
        ready(detail(regular: [p(3, '김하늘', 'TOGETHER')])),
        isAdmin: false,
      );
      await tester.tap(cell('absent'));
      await tester.pump();
      expect(text('불참한 사람이 없어요'), findsOneWidget);
    });
  });

  group('목록 묶음과 줄', () {
    testWidgets('묶음 순서는 함께 이동, 혼자 이동, 이동 방법 미선택, 불참(맨 밑)이고 제목에 인원이 붙는다', (
      tester,
    ) async {
      await open(tester, ready(base), isAdmin: false);
      final headings = ['함께 이동 4명', '혼자 이동 2명', '이동 방법 미선택 1명', '불참 2명'];
      for (final h in headings) {
        expect(text(h), findsOneWidget, reason: h);
      }
      expect(order(tester, headings), headings);
    });

    testWidgets('묶음 안은 가나다 순이고 서버가 준 순서와 상관없다', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      final names = [
        '김하늘', '임원', '정다온', '한솔', // 함께 이동
        '박바다', '윤서진', // 혼자 이동
        '이구름', // 이동 방법 미선택
        '강하준', '조은우', // 불참
      ];
      expect(order(tester, names.reversed.toList()), names);
    });

    testWidgets('사람이 없는 묶음은 제목도 없다', (tester) async {
      await open(
        tester,
        ready(
          detail(regular: [p(3, '김하늘', 'TOGETHER')], absent: [p(8, '강하준')]),
        ),
        isAdmin: false,
      );
      expect(text('함께 이동 1명'), findsOneWidget);
      expect(text('불참 1명'), findsOneWidget);
      expect(find.textContaining('혼자 이동'), findsNothing);
      expect(find.textContaining('이동 방법 미선택'), findsNothing);
    });

    testWidgets('묶음 제목은 아이콘이 앞에 붙고 스크린리더가 제목으로 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, ready(base), isAdmin: false);
      for (final icon in [
        Icons.groups_outlined,
        Icons.directions_walk,
        Icons.help_outline,
        Icons.remove_circle_outline,
      ]) {
        expect(find.byIcon(icon), findsWidgets, reason: '$icon');
      }
      final node = tester.getSemantics(find.text('혼자 이동 2명'));
      expect(node.flagsCollection.isHeader, isTrue);
      handle.dispose();
    });

    testWidgets('줄마다 응답 종류가 아이콘과 글자로 붙는다 (참여, 이월, 타조참, 자유참석, 불참)', (
      tester,
    ) async {
      await open(tester, ready(base), isAdmin: false);
      Finder tagOf(String name, String kind) => find.descendant(
        of: find.ancestor(of: text(name), matching: find.byType(Row)).at(1),
        matching: text(kind),
      );
      expect(tagOf('김하늘', '참여'), findsOneWidget);
      expect(tagOf('한솔', '이월'), findsOneWidget);
      expect(tagOf('윤서진', '타조참'), findsOneWidget);
      expect(tagOf('정다온', '자유참석'), findsOneWidget);
      expect(tagOf('강하준', '불참'), findsOneWidget);
      for (final icon in [
        Icons.check,
        Icons.update,
        Icons.swap_horiz,
        Icons.sports_tennis_outlined,
        Icons.remove_circle_outline,
      ]) {
        expect(find.byIcon(icon), findsWidgets, reason: '$icon');
      }
    });

    testWidgets('줄 안에는 "함께 이동", "혼자 이동"을 반복하지 않는다 (묶음 제목만)', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      expect(text('함께 이동'), findsNothing);
      expect(text('혼자 이동'), findsNothing);
      expect(
        find.byIcon(Icons.directions_walk),
        findsOneWidget,
        reason: '묶음 제목의 아이콘 하나뿐이다',
      );
      expect(find.text('같이'), findsNothing);
      expect(find.text('따로'), findsNothing);
    });

    testWidgets('불참한 사람의 이름은 글자색이 약하고 참여 쪽 이름은 기본색이다', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      Color? colorOf(String name) => tester
          .widget<Text>(
            find.byWidgetPredicate((w) => w is Text && w.data == name),
          )
          .style
          ?.color;
      expect(colorOf('강하준'), SmashColors.textSecondary);
      expect(colorOf('김하늘'), SmashColors.text);
    });

    testWidgets('참여 쪽 표시는 연한 주색 바탕, 불참은 회색 바탕이다', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      Color? bgOf(String name, String kind) {
        final tag = find.descendant(
          of: find.ancestor(of: text(name), matching: find.byType(Row)).at(1),
          matching: find.ancestor(
            of: text(kind),
            matching: find.byType(DecoratedBox),
          ),
        );
        return ((tester.widget<DecoratedBox>(tag.first)).decoration
                as BoxDecoration)
            .color;
      }

      expect(bgOf('김하늘', '참여'), SmashColors.brandTint);
      expect(bgOf('강하준', '불참'), SmashColors.fillDisabled);
    });

    testWidgets('내 이름에는 "나"가 붙는다', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      expect(
        find.descendant(of: find.byType(SmashBadge), matching: text('나')),
        findsOneWidget,
      );
    });

    testWidgets('이름이 나와 같은 다른 부원에게는 "나"가 붙지 않는다 (id로 본다)', (tester) async {
      await open(
        tester,
        ready(
          detail(regular: [p(2, '임원', 'TOGETHER'), p(30, '임원', 'TOGETHER')]),
        ),
        isAdmin: false,
      );
      expect(text('임원'), findsNWidgets(2));
      expect(
        find.descendant(of: find.byType(SmashBadge), matching: text('나')),
        findsOneWidget,
      );
    });

    testWidgets('참여 칸만 걸러 보면 함께 이동, 혼자 이동, 이동 방법 미선택 묶음이 순서대로 보이고 불참은 없다', (
      tester,
    ) async {
      await open(tester, ready(base), isAdmin: false);
      await tester.tap(cell('participating'));
      await tester.pump();
      expect(order(tester, ['함께 이동 4명', '혼자 이동 2명', '이동 방법 미선택 1명']), [
        '함께 이동 4명',
        '혼자 이동 2명',
        '이동 방법 미선택 1명',
      ]);
      expect(find.textContaining('불참 2명'), findsNothing);
      expect(text('강하준'), findsNothing);
    });

    testWidgets('불참 칸만 걸러 보면 불참 묶음 하나만 보인다', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      await tester.tap(cell('absent'));
      await tester.pump();
      expect(text('불참 2명'), findsOneWidget);
      expect(find.textContaining('함께 이동'), findsNothing);
      expect(find.textContaining('혼자 이동'), findsNothing);
    });

    testWidgets('16명 이상 긴 목록도 묶음별로 모두 나오고 불참이 맨 밑이다', (tester) async {
      final long = detail(
        regular: [
          for (var i = 20; i < 40; i++)
            p(i, '부원$i', i.isEven ? 'TOGETHER' : 'ALONE'),
        ],
        absent: [p(90, '가가'), p(91, '나나')],
      );
      await open(
        tester,
        ready(long),
        size: const Size(390, 6000),
        isAdmin: false,
      );
      for (var i = 20; i < 40; i++) {
        expect(text('부원$i'), findsOneWidget, reason: '부원$i');
      }
      expect(text('함께 이동 10명'), findsOneWidget);
      expect(text('혼자 이동 10명'), findsOneWidget);
      expect(cellCount('participating', '20'), findsOneWidget);
      expect(
        tester.getTopLeft(text('불참 2명')).dy,
        greaterThan(tester.getTopLeft(text('부원39')).dy),
      );
      expect(
        tester.getTopLeft(text('나나')).dy,
        greaterThan(tester.getTopLeft(text('가가')).dy),
      );
    });

    testWidgets('긴 이름도 잘리지 않고 줄바꿈된다 (글자 2.0, 폭 320)', (tester) async {
      await open(
        tester,
        ready(detail(regular: [p(3, '독고탁구공이굴러가는소리처럼긴이름', 'ALONE')])),
        size: const Size(320, 800),
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(text('독고탁구공이굴러가는소리처럼긴이름'), findsOneWidget);
    });
  });

  group('노출 범위: 부원과 임원', () {
    testWidgets('부원에게도 불참한 부원의 이름이 보인다 (불참 묶음, 맨 밑)', (tester) async {
      await open(tester, ready(base), isAdmin: false);
      expect(text('강하준'), findsOneWidget);
      expect(text('조은우'), findsOneWidget);
    });

    testWidgets('부원에게는 미응답 칸도 호차 배정 버튼도 절대 나오지 않는다', (tester) async {
      await open(tester, ready(base, hasTransport: true), isAdmin: false);
      expect(find.textContaining('미응답'), findsNothing);
      expect(find.textContaining('호차 배정'), findsNothing);
      expect(find.byType(SmashButton), findsNothing);
      expect(cell('noResponse'), findsNothing);
    });

    testWidgets('부원에게는 미응답 걸러 보기가 눌려 있어도(잘못된 값) 미응답이 보이지 않는다', (tester) async {
      await open(
        tester,
        ready(base),
        isAdmin: false,
        filter: SheetFilter.noResponse,
      );
      expect(text('배도윤'), findsNothing);
      expect(text('김하늘'), findsOneWidget);
    });

    testWidgets('임원에게는 호차 배정 버튼이 나온다', (tester) async {
      await open(tester, ready(base, hasTransport: false));
      expect(button('호차 배정하기'), findsOneWidget);
    });

    testWidgets('미응답 칸을 눌렀을 때만 미응답 이름이 가나다 순으로 보이고 전체 목록에는 섞이지 않는다', (
      tester,
    ) async {
      await open(tester, ready(base));
      expect(text('배도윤'), findsNothing);
      expect(text('남서연'), findsNothing);
      await tester.tap(cell('noResponse'));
      await tester.pump();
      expect(text('미응답 2명'), findsOneWidget);
      expect(order(tester, ['배도윤', '남서연']), ['남서연', '배도윤']);
      expect(text('김하늘'), findsNothing, reason: '응답한 사람은 이 목록에 없다');
      expect(text('대기중'), findsNothing, reason: '승인 대기는 빠진다');
      await tester.tap(cell('noResponse'));
      await tester.pump();
      expect(text('배도윤'), findsNothing);
      expect(text('김하늘'), findsOneWidget);
    });

    testWidgets('모두 응답했으면 미응답 칸 목록은 "모두 응답했어요"이다', (tester) async {
      await open(
        tester,
        ready(base, members: [m(2, '임원'), m(3, '김하늘')]),
        filter: SheetFilter.noResponse,
      );
      expect(text('모두 응답했어요'), findsOneWidget);
    });

    testWidgets('미응답 계산이 실패하면 그 목록만 안내와 다시 시도이고 칸 숫자는 "-"이며 다른 칸은 그대로이다', (
      tester,
    ) async {
      await open(
        tester,
        ready(base, members: const [], membersStatus: SheetSideStatus.failed),
        filter: SheetFilter.noResponse,
      );
      expect(text('미응답 부원을 불러오지 못했어요'), findsOneWidget);
      expect(cellCount('noResponse', '-'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pump();
      expect(fake.retryNoResponseCalls, 1);
      await tester.tap(cell('participating'));
      await tester.pump();
      expect(text('김하늘'), findsOneWidget);
    });
  });

  group('호차 배정 버튼', () {
    for (final c in <(String, bool?, SheetSideStatus, String)>[
      ('호차 배정이 있으면', true, SheetSideStatus.ready, '호차 배정 보기·수정'),
      ('호차 배정이 없으면', false, SheetSideStatus.ready, '호차 배정하기'),
      ('호차 정보를 못 받았으면', null, SheetSideStatus.failed, '호차 배정'),
      ('호차 정보를 받는 중이면', null, SheetSideStatus.loading, '호차 배정'),
    ]) {
      testWidgets('${c.$1} "${c.$4}"', (tester) async {
        await open(
          tester,
          ready(base, hasTransport: c.$2, transportStatus: c.$3),
        );
        expect(button(c.$4), findsOneWidget);
      });
    }

    testWidgets('누르면 시트가 닫히고 true를 돌려준다 (부르는 쪽이 호차 배정 화면을 연다)', (tester) async {
      await open(tester, ready(base, hasTransport: true));
      await tester.tap(button('호차 배정 보기·수정'));
      await tester.pumpAndSettle();
      expect(find.byType(ParticipationSheetBody), findsNothing);
      expect(result, isTrue);
    });

    testWidgets('닫기만 하면 false이다', (tester) async {
      await open(tester, ready(base));
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('상태와 갱신', () {
    testWidgets('열 때 한 번 받는다', (tester) async {
      await open(tester, ready(base));
      expect(fake.loadCalls, [false]);
    });

    testWidgets('당겨서 새로고침하면 조용히 다시 받는다', (tester) async {
      await open(tester, ready(base));
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(fake.loadCalls.last, isTrue);
    });

    testWidgets('불러오는 중에는 자리 표시가 보인다', (tester) async {
      await open(tester, const ParticipationSheetState(), settle: false);
      expect(find.byType(SmashSkeleton), findsWidgets);
    });

    testWidgets('불러오지 못하면 안내와 다시 시도이고, 활동이 없으면(404) 안내만 있다', (tester) async {
      await open(
        tester,
        ParticipationSheetState(
          phase: SheetPhase.failed,
          loadError: Exception('x'),
        ),
      );
      expect(text('참여 현황을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pump();
      expect(fake.loadCalls.length, 2);
      await open(tester, const ParticipationSheetState(phase: SheetPhase.gone));
      expect(text('활동을 찾을 수 없어요'), findsOneWidget);
    });
  });

  group('스크린리더', () {
    testWidgets('줄은 이름과 나와 응답 종류를 읽고 묶음 제목이 이동 방법을 알려 준다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, ready(base));
      expect(find.bySemanticsLabel('임원, 나, 참여'), findsOneWidget);
      expect(find.bySemanticsLabel('박바다, 참여'), findsOneWidget);
      expect(find.bySemanticsLabel('이구름, 참여'), findsOneWidget);
      expect(find.bySemanticsLabel('한솔, 이월'), findsOneWidget);
      expect(find.bySemanticsLabel('강하준, 불참'), findsOneWidget);
      handle.dispose();
    });
  });

  group('디자인과 말 (소스 확인)', () {
    final files = [
      'lib/features/home/page/participation_sheet.dart',
      'lib/features/home/model/participation_sheet_model.dart',
      'lib/features/home/provider/participation_sheet_provider.dart',
    ];

    test('투표 청록, 성공 초록, 옛 어두운 색과 옛 테마를 쓰지 않는다', () {
      for (final f in files) {
        final s = File(f).readAsStringSync();
        for (final banned in [
          'SmashColors.poll',
          'SmashColors.pollTint',
          'SmashColors.pollBar',
          'SmashColors.success',
          'SmashBadgeTone.success',
          'SmashBadgeTone.poll',
          'SmashNoticeTone.success',
          'AppColors',
          'AppTheme',
          'CircularProgressIndicator',
        ]) {
          expect(s.contains(banned), isFalse, reason: '$f: $banned');
        }
      }
    });

    test('SUITE가 못 그리는 글자와 이모지가 없다', () {
      final glyphs = RegExp('[–—•～✔✕›‹▾]|[\u{1F000}-\u{1FFFF}]', unicode: true);
      for (final f in files) {
        expect(glyphs.hasMatch(File(f).readAsStringSync()), isFalse, reason: f);
      }
    });

    test('"투표"라는 말을 쓰지 않고 이동 방법은 용어 사전의 말이다', () {
      for (final f in files) {
        final s = File(f).readAsStringSync();
        expect(s.contains('투표 결과'), isFalse, reason: f);
        expect(s.contains("'같이'"), isFalse, reason: f);
        expect(s.contains("'따로'"), isFalse, reason: f);
      }
    });

    test('서버 호출은 기존 API 함수를 그대로 쓴다 (새 경로가 없다)', () {
      final s = File(files[2]).readAsStringSync();
      expect(s.contains("'/"), isFalse);
      expect(s.contains('ApiClient'), isFalse);
      expect(s, contains('ActivityApi.getActivityDetail('));
      expect(s, contains('MemberRegisterApi.getGroupMembers('));
      expect(s, contains('TransportApi.getGroups('));
    });
  });
}
