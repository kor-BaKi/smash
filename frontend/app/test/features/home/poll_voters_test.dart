import 'package:app/core/design/smash_theme.dart';
import 'dart:ui' show Tristate;

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_result_sheet.dart';
import 'package:app/features/home/page/poll_voters_sheet.dart';
import 'package:app/features/home/page/poll_widgets.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 투표자 시트("투표자 보기"): 선택지 칩, 선택한 선택지의 투표자 목록(지연 생성), 내 이름 표시, 열고 닫기.
/// 이미 받은 응답의 이름 데이터만 쓰고 서버를 부르지 않는다.
void main() {
  setUpAll(loadPretendard);

  final member = galleryMemberWithGroup; // 이름 "테스트"

  PollInfo poll({
    List<String> options = const ['토요일', '일요일', '아직 모르겠어요'],
    List<List<String>> voters = const [],
    int? voted,
    bool anonymous = false,
  }) => galleryPoll(
    id: 1,
    title: '정기 모임',
    anonymous: anonymous,
    options: options,
    voters: voters,
    voted: voted,
    voteCounts: [
      for (var i = 0; i < options.length; i++)
        i < voters.length ? voters[i].length : 0,
    ],
  );

  late FakePollNotifier polls;

  Future<void> openFrom(
    WidgetTester tester,
    PollInfo p, {
    required Widget Function(BuildContext) opener,
    double width = 360,
    double scale = 1.0,
    UserInfo? user,
  }) async {
    polls = FakePollNotifier(PollState(selectedPoll: p, polls: [p]));
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(initial: AuthState(user: user ?? member)),
          ),
          pollProvider.overrideWith((r) => polls),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(body: Builder(builder: opener)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget sheetOpener(PollInfo p, {int? initial}) => Center(
    child: Builder(
      builder: (context) => TextButton(
        onPressed: () =>
            showPollVotersSheet(context, poll: p, initialOptionId: initial),
        child: const Text('열기'),
      ),
    ),
  );

  Future<void> openVoters(
    WidgetTester tester,
    PollInfo p, {
    int? initial,
    double width = 360,
    double scale = 1.0,
    UserInfo? user,
  }) async {
    await openFrom(
      tester,
      p,
      opener: (_) => sheetOpener(p, initial: initial),
      width: width,
      scale: scale,
      user: user,
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  Finder chip(String label) => find.widgetWithText(SmashChip, label);
  bool selected(WidgetTester tester, String label) =>
      tester.widget<SmashChip>(chip(label)).selected;

  final names = [
    ['김하늘', '박바다', '테스트'],
    ['이구름'],
    <String>[],
  ];

  group('투표자 시트', () {
    testWidgets('제목, 선택지 칩(선택지 이름과 인원), 닫기가 있다', (tester) async {
      await openVoters(tester, poll(voters: names));
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('투표자 보기'), findsOneWidget);
      expect(chip('토요일 3명'), findsOneWidget);
      expect(chip('일요일 1명'), findsOneWidget);
      expect(chip('아직 모르겠어요 0명'), findsOneWidget);
      expect(find.bySemanticsLabel('닫기'), findsOneWidget);
    });

    testWidgets('처음 선택은 내가 투표한 선택지, 없으면 첫 선택지다', (tester) async {
      await openVoters(tester, poll(voters: names));
      expect(selected(tester, '토요일 3명'), isTrue);
      await openVoters(tester, poll(voters: names, voted: 1));
      expect(selected(tester, '일요일 1명'), isTrue);
      expect(selected(tester, '토요일 3명'), isFalse);
      expect(text('이구름'), findsOneWidget);
    });

    testWidgets('칩을 누르면 그 선택지의 투표자만 보인다', (tester) async {
      await openVoters(tester, poll(voters: names));
      expect(text('김하늘'), findsOneWidget);
      expect(text('이구름'), findsNothing);
      await tester.tap(chip('일요일 1명'));
      await tester.pumpAndSettle();
      expect(text('이구름'), findsOneWidget);
      expect(text('김하늘'), findsNothing);
      expect(selected(tester, '일요일 1명'), isTrue);
      expect(selected(tester, '토요일 3명'), isFalse);
    });

    testWidgets('투표자가 없는 선택지는 "아직 투표한 사람이 없어요"를 보인다', (tester) async {
      await openVoters(tester, poll(voters: names));
      await tester.ensureVisible(chip('아직 모르겠어요 0명'));
      await tester.pumpAndSettle();
      await tester.tap(chip('아직 모르겠어요 0명'));
      await tester.pumpAndSettle();
      expect(text('아직 투표한 사람이 없어요'), findsOneWidget);
    });

    testWidgets('내가 투표한 선택지에서만 그렇다고 알리고, 이름이 나와 같은 줄에도 "나"를 붙이지 않는다', (
      tester,
    ) async {
      await openVoters(tester, poll(voters: names, voted: 0));
      expect(text(pollMyOptionLabel), findsOneWidget);
      expect(text('테스트'), findsOneWidget);
      expect(text('나'), findsNothing, reason: '이름만으로는 나인지 알 수 없다');
      await tester.tap(chip('일요일 1명'));
      await tester.pumpAndSettle();
      expect(text(pollMyOptionLabel), findsNothing);
    });

    testWidgets('서버가 나를 알려 주면 그 줄에만 "나"가 붙고 "$pollMyOptionLabel"은 없다', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      PollOptionResult option(int id, List<bool> me) =>
          PollOptionResult.fromJson({
            'id': id,
            'content': '선택지$id',
            'orderIndex': id,
            'voteCount': me.length,
            'voters': [for (final _ in me) '테스트'],
            'voterDetails': [
              for (final m in me)
                {'name': '테스트', 'distinctName': m ? '키 큰' : null, 'isMe': m},
            ],
          });
      await openVoters(
        tester,
        PollInfo(
          id: 1,
          title: '정기 모임',
          isAnonymous: false,
          isClosed: false,
          isExpired: false,
          createdAt: '2026-12-01T10:00:00',
          myVotedOptionId: 1,
          options: [
            option(1, [false, true]),
            option(2, [false]),
          ],
        ),
      );
      expect(find.bySemanticsLabel('테스트 (키 큰), 나'), findsOneWidget);
      expect(find.bySemanticsLabel('테스트'), findsOneWidget);
      expect(text('나'), findsOneWidget);
      expect(text(pollMyOptionLabel), findsNothing);
      await tester.tap(chip('선택지2 1명'));
      await tester.pumpAndSettle();
      expect(text('나'), findsNothing);
      handle.dispose();
    });

    testWidgets('내가 투표하지 않았으면 아무 표시도 없다', (tester) async {
      await openVoters(tester, poll(voters: names));
      expect(text(pollMyOptionLabel), findsNothing);
      expect(text('나'), findsNothing);
    });

    testWidgets('스크린리더: 칩은 "선택지 이름 N명, 선택됨"으로, 투표자는 이름으로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await openVoters(tester, poll(voters: names, voted: 0));
      final selectedChip = tester
          .getSemantics(find.bySemanticsLabel('토요일 3명'))
          .getSemanticsData();
      expect(selectedChip.label, contains('토요일 3명'));
      expect(selectedChip.flagsCollection.isSelected, Tristate.isTrue);
      final other = tester
          .getSemantics(find.bySemanticsLabel('일요일 1명'))
          .getSemanticsData();
      expect(other.flagsCollection.isSelected, isNot(Tristate.isTrue));
      expect(find.bySemanticsLabel('테스트'), findsOneWidget);
      expect(find.bySemanticsLabel('김하늘'), findsOneWidget);
      expect(find.bySemanticsLabel('토요일에 투표한 사람 3명'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('투표자 100명: 보이는 줄만 만들고(지연 생성) 끝까지 스크롤하면 마지막 사람이 보인다', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 100; i++) '부원 ${i.toString().padLeft(3, '0')}',
      ];
      await openVoters(tester, poll(voters: [many, const []]).let((p) => p));
      final built = find.textContaining('부원 ').evaluate().length;
      expect(built, lessThan(30), reason: '100명을 한꺼번에 만들지 않는다 ($built)');
      expect(find.text('부원 001'), findsOneWidget);
      expect(find.text('부원 100'), findsNothing);
      await tester.dragUntilVisible(
        find.text('부원 100'),
        find.byKey(const ValueKey('voters-10')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(find.text('부원 100'), findsOneWidget);
    });

    testWidgets('투표자가 1000명이어도 만들어지는 줄 수는 보이는 만큼이다 (인원에 비례해 느려지지 않는다)', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 1000; i++) '사람 ${i.toString().padLeft(4, '0')}',
      ];
      await openVoters(tester, poll(voters: [many, const [], const []]));
      expect(find.textContaining('사람 ').evaluate().length, lessThan(30));
      expect(find.text('사람 1000'), findsNothing);
    });

    testWidgets('칩이 많으면 가로로 스크롤되고, 고른 칩이 보이는 자리로 온다', (tester) async {
      final options = [
        for (var i = 1; i <= 14; i++) '선택지 번호 $i번',
      ]; // 칩이 화면보다 넓다
      final voters = [
        for (var i = 0; i < 14; i++) ['사람 $i'],
      ];
      await openVoters(
        tester,
        poll(options: options, voters: voters, voted: 13),
        width: 360,
      );
      final selectedChip = chip('선택지 번호 14번 1명');
      expect(selectedChip, findsOneWidget);
      final rect = tester.getRect(selectedChip);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(
        rect.right,
        lessThanOrEqualTo(360 + 0.5),
        reason: '내가 투표한 칩이 보이는 자리에 있다',
      );
      // 맨 앞 칩은 가로 스크롤로 밀려나 있다
      expect(tester.getRect(chip('선택지 번호 1번 1명')).right, lessThan(0));
      // 다른 칩을 고르면 그 칩이 보인다
      // 앞쪽 칩을 가로로 밀어 보이게 한 뒤 고른다
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('선택지 번호 12번 1명'));
      await tester.pumpAndSettle();
      expect(selected(tester, '선택지 번호 12번 1명'), isTrue);
      final r12 = tester.getRect(chip('선택지 번호 12번 1명'));
      expect(r12.left, greaterThanOrEqualTo(0));
      expect(r12.right, lessThanOrEqualTo(360 + 0.5));
    });

    testWidgets('긴 이름은 줄바꿈되어 잘리지 않는다', (tester) async {
      const long = '아주아주긴이름을가진부원입니다정말로길어서한줄에안들어가요정말로요';
      await openVoters(
        tester,
        poll(
          voters: [
            const [long],
            const [],
            const [],
          ],
        ),
        width: 320,
        scale: 2.0,
      );
      final p = tester.renderObject<RenderParagraph>(
        find.descendant(of: text(long), matching: find.byType(RichText)).first,
      );
      expect(p.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('서버를 부르지 않는다 (이미 받은 이름만 쓴다)', (tester) async {
      await openVoters(tester, poll(voters: names));
      expect(polls.detailLoadCalls, isEmpty);
      expect(polls.listLoadCalls, isEmpty);
      expect(polls.openLoadCalls, isEmpty);
    });
  });

  group('투표 상세에서 열기', () {
    Future<void> openDetail(
      WidgetTester tester,
      PollInfo p, {
      UserInfo? user,
    }) async {
      await openFrom(
        tester,
        p,
        opener: (_) => PollDetailPage(pollId: p.id),
        user: user,
      );
    }

    testWidgets('"투표자 보기"를 누르면 시트가 열리고 닫으면 상세로 돌아온다 (투표 전에도 열린다)', (
      tester,
    ) async {
      await openDetail(tester, poll(voters: names));
      await tester.tap(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(polls.voteCalls, isEmpty);
    });

    testWidgets('익명 투표에는 단추가 없다', (tester) async {
      await openDetail(
        tester,
        poll(anonymous: true, voters: const [[], [], []]),
      );
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
    });

    testWidgets('투표 후 선택지 줄에는 비율과 득표 수만 있고 이름은 없다', (tester) async {
      await openDetail(tester, poll(voters: names, voted: 0));
      expect(text('김하늘'), findsNothing);
      expect(find.byType(SmashPollOptionRow), findsNWidgets(3));
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsOneWidget);
    });
  });

  group('결과 시트에서 열기', () {
    Future<void> openResult(WidgetTester tester, PollInfo p) async {
      await openFrom(
        tester,
        p,
        opener: (_) => Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPollResultSheet(context, pollId: p.id),
              child: const Text('결과'),
            ),
          ),
        ),
      );
      await tester.tap(text('결과'));
      await tester.pumpAndSettle();
    }

    testWidgets('투표자 시트는 결과 시트 위에 한 겹 더 열리고, 닫으면 결과 시트가 그대로 남는다', (
      tester,
    ) async {
      await openResult(tester, poll(voters: names, voted: 0));
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNWidgets(2));
      await tester.tap(find.bySemanticsLabel('닫기').last);
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('투표 결과'), findsOneWidget);
    });

    testWidgets('뒤로 가기는 맨 위 시트(투표자 시트)부터 닫는다', (tester) async {
      await openResult(tester, poll(voters: names));
      await tester.tap(find.widgetWithText(SmashButton, '투표자 보기'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('투표 결과'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('익명 투표에는 단추가 없다', (tester) async {
      await openResult(
        tester,
        poll(anonymous: true, voters: const [[], [], []]),
      );
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
    });
  });

  group('투표 종료 단추 (줄인 크기)', () {
    final admin = galleryAdminWithGroup;

    testWidgets('눈에 보이는 높이는 44이고 터치 영역은 48 이상이다 (상세와 결과 시트 모두)', (
      tester,
    ) async {
      await openFrom(
        tester,
        poll(),
        opener: (_) => const PollDetailPage(pollId: 1),
        user: admin,
      );
      final detailVisible = tester.getSize(
        find
            .descendant(
              of: find.byType(PollCloseButton),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(detailVisible.height, PollCloseButton.visibleHeight);
      final detailTouch = tester.getSize(
        find.descendant(
          of: find.byType(PollCloseButton),
          matching: find.byType(SmashPressable),
        ),
      );
      expect(detailTouch.height, greaterThanOrEqualTo(48));
      expect(PollCloseButton.visibleHeight, 44);

      await openFrom(
        tester,
        poll(),
        opener: (_) => Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPollResultSheet(context, pollId: 1),
              child: const Text('결과'),
            ),
          ),
        ),
        user: admin,
      );
      await tester.tap(text('결과'));
      await tester.pumpAndSettle();
      final sheetVisible = tester.getSize(
        find
            .descendant(
              of: find.byType(PollCloseButton),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(sheetVisible.height, PollCloseButton.visibleHeight);
    });

    testWidgets('위험색이고 누르면 확인 대화상자를 거친다 (바로 종료하지 않는다)', (tester) async {
      await openFrom(
        tester,
        poll(),
        opener: (_) => const PollDetailPage(pollId: 1),
        user: admin,
      );
      await tester.ensureVisible(find.byType(PollCloseButton));
      await tester.tap(find.byType(PollCloseButton));
      await tester.pumpAndSettle();
      expect(text('투표를 종료할까요?\n종료한 뒤에는 되돌릴 수 없어요.'), findsOneWidget);
      expect(polls.closeCalls, isEmpty);
    });

    testWidgets('글자 2.0에서는 글자에 맞춰 커져도 넘치지 않는다', (tester) async {
      await openFrom(
        tester,
        poll(),
        opener: (_) => const PollDetailPage(pollId: 1),
        user: admin,
        width: 320,
        scale: 2.0,
      );
      await tester.ensureVisible(find.byType(PollCloseButton));
      expect(tester.takeException(), isNull);
      final h = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(PollCloseButton),
                  matching: find.byType(Container),
                )
                .first,
          )
          .height;
      expect(h, greaterThanOrEqualTo(44));
    });

    testWidgets('공용 SmashButton의 크기는 그대로다 (이 단추만 따로 줄였다)', (tester) async {
      expect(SmashButtonSize.values, [
        SmashButtonSize.large,
        SmashButtonSize.medium,
      ]);
    });
  });
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
