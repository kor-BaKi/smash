import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/widget/home_poll_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 투표 걸러내기와 정렬, 투표 카드 한 장, "진행 중인 투표" 구역 (최신 2개와 더 보기).
/// 투표하기와 다시 투표는 기존 동작 그대로 provider가 한다 (카드는 서버와 통신하지 않는다).
class _RecordingPolls extends FakePollNotifier {
  _RecordingPolls(super.initial, {this.fail = false});
  final bool fail;
  final List<(int pollId, int optionId)> votes = [];
  final List<int> cancels = [];

  @override
  Future<void> vote(int pollId, int optionId) async {
    votes.add((pollId, optionId));
    state = state.copyWith(isSubmitting: true, errorMessage: null);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    state = fail
        ? state.copyWith(isSubmitting: false, errorMessage: '투표에 실패했습니다.')
        : state.copyWith(
            isSubmitting: false,
            polls: [
              for (final p in state.polls)
                if (p.id == pollId)
                  galleryPoll(
                    id: p.id,
                    title: p.title,
                    voted: optionId - p.id * 10,
                    createdAt: p.createdAt,
                    anonymous: p.isAnonymous,
                  )
                else
                  p,
            ],
          );
    state = state.copyWith(
      openPolls: state.polls,
      errorMessage: state.errorMessage,
    );
  }

  @override
  Future<void> cancelVote(int pollId) async {
    cancels.add(pollId);
    state = state.copyWith(isSubmitting: true, errorMessage: null);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    state = state.copyWith(
      isSubmitting: false,
      polls: [
        for (final p in state.polls)
          if (p.id == pollId)
            galleryPoll(id: p.id, title: p.title, createdAt: p.createdAt)
          else
            p,
      ],
    );
    state = state.copyWith(
      openPolls: state.polls,
      errorMessage: state.errorMessage,
    );
  }
}

void main() {
  setUpAll(loadPretendard);

  PollInfo expired(int id) => PollInfo(
    id: id,
    title: '끝난 투표 $id',
    isAnonymous: false,
    isClosed: false,
    isExpired: true,
    createdAt: '2026-11-30T10:00:00',
    options: const [],
  );

  group('openPollsNewestFirst', () {
    test('마감된 투표(isExpired)는 빼고, 만든 때가 늦은 것부터 정렬한다', () {
      final sorted = openPollsNewestFirst([
        galleryPoll(id: 1, createdAt: '2026-11-20T10:00:00'),
        expired(5),
        galleryPoll(id: 3, createdAt: '2026-11-25T18:00:00'),
        galleryPoll(id: 2, createdAt: '2026-11-24T09:00:00'),
      ]);
      expect([for (final p in sorted) p.id], [3, 2, 1]);
    });

    test('만든 때가 같으면 번호가 큰 것이 먼저다', () {
      final sorted = openPollsNewestFirst([
        galleryPoll(id: 1),
        galleryPoll(id: 4),
        galleryPoll(id: 2),
      ]);
      expect([for (final p in sorted) p.id], [4, 2, 1]);
    });

    test('원본 목록을 바꾸지 않는다', () {
      final input = [
        galleryPoll(id: 1),
        galleryPoll(id: 2, createdAt: '2026-11-25T10:00:00'),
      ];
      openPollsNewestFirst(input);
      expect([for (final p in input) p.id], [1, 2]);
    });
  });

  group('pollDeadlineLabel', () {
    test('"12월 12일 14:00 마감"', () {
      expect(pollDeadlineLabel('2026-12-12T14:00:00'), '12월 12일 14:00 마감');
      expect(pollDeadlineLabel('2026-01-05T09:05:00'), '1월 5일 09:05 마감');
    });

    test('없거나 읽을 수 없으면 null (줄을 그리지 않는다)', () {
      expect(pollDeadlineLabel(null), isNull);
      expect(pollDeadlineLabel('마감 안 함'), isNull);
    });
  });

  group('HomePollCard 한 장', () {
    Future<void> show(
      WidgetTester tester,
      PollInfo poll, {
      void Function(int)? onVote,
      VoidCallback? onCancel,
      VoidCallback? onResult,
      bool busy = false,
      int? pending,
      double width = 360,
      double scale = 1.0,
    }) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(
            backgroundColor: const Color(0xFFF2F2F7),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: HomePollCard(
                poll: poll,
                busy: busy,
                pendingOptionId: pending,
                onVote: onVote ?? (_) {},
                onCancelVote: onCancel ?? () {},
                onShowResult: onResult ?? () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets(
      '투표 전: 투표 배지(아이콘 있음), 기명 배지, 제목, 마감, 선택지 줄이 있고 줄을 누르면 그 선택지로 투표한다',
      (tester) async {
        final votes = <int>[];
        await show(tester, galleryPoll(), onVote: votes.add);
        expect(find.text('투표'), findsOneWidget);
        expect(
          find.byIcon(Icons.how_to_vote_outlined),
          findsOneWidget,
          reason: '색뿐 아니라 아이콘으로도 투표',
        );
        expect(find.text('기명 투표'), findsOneWidget);
        expect(find.text('MT 날짜 정하기'), findsOneWidget);
        expect(find.text('11월 30일 14:00 마감'), findsOneWidget);
        expect(find.byType(SmashPollOptionRow), findsNWidgets(2));
        expect(
          find.byIcon(Icons.radio_button_unchecked),
          findsNWidgets(2),
          reason: '눌러서 고를 수 있는 줄',
        );
        expect(find.text('결과 보기'), findsOneWidget);
        expect(find.text('다시 투표'), findsNothing);
        await tester.tap(find.text('일요일'));
        expect(votes, [11]);
      },
    );

    testWidgets('익명 투표는 "익명 투표" 배지다', (tester) async {
      await show(tester, galleryPoll(anonymous: true));
      expect(find.text('익명 투표'), findsOneWidget);
      expect(find.text('기명 투표'), findsNothing);
    });

    testWidgets('마감 시각이 없으면 마감 줄을 그리지 않는다', (tester) async {
      await show(tester, galleryPoll(closedAt: null));
      expect(find.textContaining('마감'), findsNothing);
    });

    testWidgets('투표 후: 선택지마다 결과(비율, 득표 수)가 보이고 내 선택은 체크이며 줄은 눌러도 투표되지 않는다', (
      tester,
    ) async {
      final votes = <int>[];
      await show(tester, galleryPoll(voted: 0), onVote: votes.add);
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('3명'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget, reason: '내 선택');
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      expect(find.text('다시 투표'), findsOneWidget);
      await tester.tap(find.text('일요일'));
      expect(votes, isEmpty);
    });

    testWidgets('"다시 투표"와 "결과 보기"가 각자의 동작을 부른다', (tester) async {
      var cancels = 0, results = 0;
      await show(
        tester,
        galleryPoll(voted: 1),
        onCancel: () => cancels++,
        onResult: () => results++,
      );
      await tester.tap(find.text('다시 투표'));
      await tester.tap(find.text('결과 보기'));
      expect([cancels, results], [1, 1]);
    });

    testWidgets('처리 중: 투표하는 선택지는 진행 표시이고 다른 줄과 버튼은 눌러지지 않는다', (tester) async {
      final votes = <int>[];
      await show(
        tester,
        galleryPoll(),
        onVote: votes.add,
        busy: true,
        pending: 10,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('일요일'));
      expect(votes, isEmpty);
    });

    testWidgets('다시 투표 처리 중에는 "다시 투표"가 눌러지지 않는다', (tester) async {
      var cancels = 0;
      await show(
        tester,
        galleryPoll(voted: 0),
        onCancel: () => cancels++,
        busy: true,
      );
      await tester.tap(find.text('다시 투표'), warnIfMissed: false);
      expect(cancels, 0);
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('폭 $width, 글자 2.0배, 긴 이름: 넘치지 않고 모든 조작 요소가 48 이상이다', (
        tester,
      ) async {
        await show(
          tester,
          galleryPoll(
            title: '다음 달 정기 모임의 장소와 시간을 함께 정해 봐요',
            options: const ['학교 앞 체육관 오후 일곱 시', '시청 근처 체육관 오후 여섯 시', '짧게'],
            voted: 0,
          ),
          width: width,
          scale: 2.0,
        );
        expect(tester.takeException(), isNull);
        for (final e in find.byType(SmashPressable).evaluate()) {
          final size = tester.getSize(find.byWidget(e.widget));
          expect(size.height, greaterThanOrEqualTo(48));
          expect(size.width, greaterThanOrEqualTo(48));
        }
      });
    }
  });

  group('HomePollSection (진행 중인 투표 구역)', () {
    late _RecordingPolls polls;

    Future<void> open(
      WidgetTester tester,
      List<PollInfo> list, {
      bool fail = false,
    }) async {
      polls = _RecordingPolls(PollState(polls: list), fail: fail);
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pollProvider.overrideWith((ref) => polls),
            authProvider.overrideWith((ref) => FakeAuthNotifier()),
          ],
          child: MaterialApp(
            theme: SmashTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: HomePollSection()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    List<PollInfo> three() => [
      galleryPoll(id: 1, title: '가장 오래된 투표', createdAt: '2026-11-20T10:00:00'),
      galleryPoll(id: 2, title: '두 번째 투표', createdAt: '2026-11-24T09:00:00'),
      galleryPoll(id: 3, title: '가장 새 투표', createdAt: '2026-11-25T18:00:00'),
    ];

    Future<void> openWith(WidgetTester tester, PollState initial) async {
      polls = _RecordingPolls(initial);
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pollProvider.overrideWith((ref) => polls),
            authProvider.overrideWith((ref) => FakeAuthNotifier()),
          ],
          child: MaterialApp(
            theme: SmashTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: HomePollSection()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('처음 불러오는 중: 구역 제목과 카드 모양의 자리 표시 (스크린리더는 불러오는 중이라고 읽는다)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openWith(tester, const PollState(openLoading: true));
      expect(find.text('진행 중인 투표'), findsOneWidget);
      expect(find.byType(HomePollCard), findsNothing);
      expect(find.bySemanticsLabel('투표를 불러오고 있어요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('불러오는 중 자리 표시는 카드 폭을 가득 채운다 (내용 폭으로 줄지 않는다)', (tester) async {
      await openWith(tester, const PollState(openLoading: true));
      final panel = tester.getSize(
        find.descendant(
          of: find.byType(HomePollSection),
          matching: find.byType(SmashPanel),
        ),
      );
      expect(panel.width, 360 - 2 * 16.0);
      expect(panel.height, greaterThan(100));
      // 막대도 카드 안쪽 폭을 채운다 (폭을 정하지 않은 막대가 0으로 줄지 않는다)
      final bars = find.descendant(
        of: find.byType(HomePollSection),
        matching: find.byType(SmashSkeleton),
      );
      final widths = [
        for (final e in bars.evaluate())
          tester.getSize(find.byWidget(e.widget)).width,
      ];
      final inner = panel.width - 2 * 16.0;
      expect(
        widths.where((w) => w == inner).length,
        3,
        reason: '제목 막대와 선택지 막대 둘',
      );
      expect(widths.where((w) => w == 72).length, 1, reason: '배지 막대는 짧다');
    });

    testWidgets('아직 불러오기를 시작하기 전(처음 상태)에도 자리 표시이다', (tester) async {
      await openWith(tester, const PollState());
      // FakePollNotifier는 열린 투표 정보가 없는 시작 상태를 "받았고 비어 있음"으로 보므로 직접 처음 상태로 둔다
      polls.setState(const PollState());
      polls.setState(const PollState(openLoaded: false));
      await tester.pump();
      expect(find.text('진행 중인 투표'), findsOneWidget);
      expect(find.byType(HomePollCard), findsNothing);
    });

    testWidgets('처음 불러오기 실패: 안내와 "다시 시도" (투표 카드 없음), 다시 시도하면 열린 투표를 다시 부른다', (
      tester,
    ) async {
      await openWith(tester, const PollState(openFailed: true));
      expect(find.text('진행 중인 투표'), findsOneWidget);
      expect(find.text('투표를 불러오지 못했어요'), findsOneWidget);
      expect(find.byType(HomePollCard), findsNothing);
      polls.onLoadOpen = (self, silent) async => self.setState(
        PollState(openPolls: [galleryPoll()], openLoaded: true),
      );
      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      expect(polls.openLoadCalls, [false], reason: '자리 표시를 보이는 불러오기로 다시 부른다');
      expect(find.text('투표를 불러오지 못했어요'), findsNothing);
      expect(find.byType(HomePollCard), findsOneWidget);
    });

    testWidgets('이미 받은 투표는 열린 투표 목록(openPolls)을 보이고 전체 목록(polls)은 보지 않는다', (
      tester,
    ) async {
      await openWith(
        tester,
        PollState(
          polls: [galleryPoll(id: 1, title: '전체 목록에만 있음')],
          openPolls: [galleryPoll(id: 2, title: '열린 투표')],
          openLoaded: true,
        ),
      );
      expect(find.text('열린 투표'), findsOneWidget);
      expect(find.text('전체 목록에만 있음'), findsNothing);
    });

    testWidgets('투표 영역이 실패여도 이미 받은 투표가 있으면 그대로 보인다 (새로고침 실패)', (tester) async {
      await openWith(
        tester,
        PollState(
          openPolls: [galleryPoll()],
          openLoaded: true,
          openFailed: true,
        ),
      );
      expect(find.byType(HomePollCard), findsOneWidget);
      expect(find.text('투표를 불러오지 못했어요'), findsNothing);
    });

    testWidgets('투표가 없으면 아무것도 그리지 않는다 (구역 제목도 없다)', (tester) async {
      await open(tester, const []);
      expect(find.text('진행 중인 투표'), findsNothing);
      expect(find.byType(HomePollCard), findsNothing);
    });

    testWidgets('마감된 투표만 있으면 아무것도 그리지 않는다', (tester) async {
      await open(tester, [expired(1), expired(2)]);
      expect(find.byType(HomePollCard), findsNothing);
      expect(find.text('진행 중인 투표'), findsNothing);
    });

    testWidgets('1개: 카드 하나, 더 보기 없음', (tester) async {
      await open(tester, [galleryPoll()]);
      expect(find.text('진행 중인 투표'), findsOneWidget);
      expect(find.byType(HomePollCard), findsOneWidget);
      expect(find.text('더 보기'), findsNothing);
    });

    testWidgets('2개: 카드 둘(최신이 위), 더 보기 없음', (tester) async {
      await open(tester, three().take(2).toList());
      expect(find.byType(HomePollCard), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('두 번째 투표')).dy,
        lessThan(tester.getTopLeft(find.text('가장 오래된 투표')).dy),
      );
      expect(find.text('더 보기'), findsNothing);
    });

    testWidgets('3개: 최신 2개만 카드로 보이고 가장 오래된 것은 빠지며 "더 보기"가 있다', (tester) async {
      await open(tester, three());
      expect(find.byType(HomePollCard), findsNWidgets(2));
      expect(find.text('가장 새 투표'), findsOneWidget);
      expect(find.text('두 번째 투표'), findsOneWidget);
      expect(find.text('가장 오래된 투표'), findsNothing);
      expect(find.text('더 보기'), findsOneWidget);
      expect(
        find.bySemanticsLabel('투표 더 보기, 진행 중인 투표가 1개 더 있어요'),
        findsOneWidget,
      );
    });

    testWidgets('"더 보기"는 투표 목록 화면으로 간다', (tester) async {
      await open(tester, three());
      await tester.tap(find.text('더 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollListPage), findsOneWidget);
    });

    testWidgets('투표하면 provider의 vote가 불리고 카드가 결과로 바뀐다', (tester) async {
      await open(tester, [galleryPoll()]);
      await tester.tap(find.text('토요일'));
      await tester.pump();
      expect(polls.votes, [(1, 10)]);
      expect(
        find.byType(CircularProgressIndicator),
        findsOneWidget,
        reason: '처리 중',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('다시 투표'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('"다시 투표"는 응답을 삭제하고(cancelVote) 카드가 투표 전으로 돌아간다', (
      tester,
    ) async {
      await open(tester, [galleryPoll(voted: 0)]);
      await tester.tap(find.text('다시 투표'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(polls.cancels, [1]);
      expect(polls.votes, isEmpty, reason: '삭제만 한다. 다시 등록은 사용자가 고르면 한다');
      expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(2));
    });

    testWidgets('투표가 실패하면 알림이 뜨고 카드는 그대로 투표 전이다', (tester) async {
      await open(tester, [galleryPoll()], fail: true);
      await tester.tap(find.text('토요일'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(find.text('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.text('다시 투표'), findsNothing);
    });
  });
}
