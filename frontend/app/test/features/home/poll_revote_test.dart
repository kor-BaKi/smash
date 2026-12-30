import 'package:app/core/design/smash_theme.dart';
import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 투표 상세의 "다시 투표": 단추가 보이는 조건, 다시 고르는 상태, 바꾸기, 실패별 안내, 연타 (가짜 투표 상태).
/// 서버 호출 순서와 실패 처리는 `poll_change_vote_test`가 진짜 notifier로 본다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  PollInfo open({int? voted, bool anonymous = false}) => galleryPoll(
    id: 1,
    title: '투표 1',
    voted: voted,
    anonymous: anonymous,
    voteCounts: const [3, 1],
  );
  PollInfo expired({int? voted}) => galleryPoll(
    id: 1,
    title: '투표 1',
    voted: voted,
    expired: true,
    voteCounts: const [3, 1],
  );
  PollInfo ended({int? voted}) => galleryPoll(
    id: 1,
    title: '투표 1',
    voted: voted,
    ended: true,
    voteCounts: const [3, 1],
  );

  late FakePollNotifier polls;

  Future<void> pump(
    WidgetTester tester,
    PollInfo poll, {
    UserInfo? user,
    PollDetailPreset? preset,
    void Function(FakePollNotifier)? tweak,
  }) async {
    polls = FakePollNotifier(PollState(selectedPoll: poll, polls: [poll]));
    tweak?.call(polls);
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          pollProvider.overrideWith((r) => polls),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: PollDetailPage(pollId: 1, preset: preset),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder row(String label) => find.widgetWithText(SmashPollOptionRow, label);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<SmashButton>(button(label)).onPressed != null;
  SmashPollOptionRow rowWidget(WidgetTester tester, String label) =>
      tester.widget<SmashPollOptionRow>(row(label));

  Future<void> startRevote(WidgetTester tester) async {
    await tester.tap(button('다시 투표'));
    await tester.pumpAndSettle();
  }

  group('"다시 투표" 단추가 보이는 조건 (서버 값 기준)', () {
    testWidgets('투표했고 열려 있으면 보인다', (tester) async {
      await pump(tester, open(voted: 0));
      expect(button('다시 투표'), findsOneWidget);
    });

    testWidgets('투표하지 않았으면 없다 (선택지를 눌러 투표한다)', (tester) async {
      await pump(tester, open());
      expect(button('다시 투표'), findsNothing);
    });

    testWidgets('마감되면 없다 (투표했어도)', (tester) async {
      await pump(tester, expired(voted: 0));
      expect(button('다시 투표'), findsNothing);
    });

    testWidgets('종료되면 없다 (투표했어도)', (tester) async {
      await pump(tester, ended(voted: 1));
      expect(button('다시 투표'), findsNothing);
    });

    testWidgets('임원에게도 같다: 진행 중에 투표했으면 있고, 마감이면 없다', (tester) async {
      await pump(tester, open(voted: 0), user: galleryAdminWithGroup);
      expect(button('다시 투표'), findsOneWidget);
      await pump(tester, expired(voted: 0), user: galleryAdminWithGroup);
      expect(button('다시 투표'), findsNothing);
    });

    testWidgets('기명과 익명 모두 보인다', (tester) async {
      await pump(tester, open(voted: 0, anonymous: true));
      expect(button('다시 투표'), findsOneWidget);
      await pump(tester, open(voted: 0));
      expect(button('다시 투표'), findsOneWidget);
    });

    testWidgets('아직 아무 호출도 만들지 않는다', (tester) async {
      await pump(tester, open(voted: 0));
      expect(polls.changeCalls, isEmpty);
      expect(polls.cancelCalls, isEmpty);
      expect(polls.voteCalls, isEmpty);
    });
  });

  group('다시 고르는 상태', () {
    testWidgets('누르면 선택지를 다시 고른다: 처음에는 내 선택지가 골라져 있고 바꾸기는 꺼져 있다', (
      tester,
    ) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      expect(button('다시 투표'), findsNothing);
      expect(text('다른 선택지를 고르면 투표를 바꿀 수 있어요'), findsOneWidget);
      expect(rowWidget(tester, '토요일').isChosen, isTrue);
      expect(rowWidget(tester, '토요일').isMine, isTrue);
      expect(rowWidget(tester, '일요일').isChosen, isFalse);
      expect(enabled(tester, '투표 바꾸기'), isFalse);
      expect(button('취소'), findsOneWidget);
      expect(polls.changeCalls, isEmpty);
    });

    testWidgets('다른 선택지를 고르면 투표 바꾸기가 켜지고 고른 줄이 바뀐다', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      expect(rowWidget(tester, '일요일').isChosen, isTrue);
      expect(rowWidget(tester, '토요일').isChosen, isFalse);
      expect(
        rowWidget(tester, '토요일').isMine,
        isTrue,
        reason: '내 지금 투표는 그대로 체크',
      );
      expect(enabled(tester, '투표 바꾸기'), isTrue);
    });

    testWidgets('원래 선택지로 되돌리면 다시 꺼지고, 눌러도 아무 호출도 없다', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(row('토요일'));
      await tester.pumpAndSettle();
      expect(enabled(tester, '투표 바꾸기'), isFalse);
      await tester.tap(button('투표 바꾸기'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(polls.changeCalls, isEmpty);
    });

    testWidgets('취소하면 아무 호출 없이 원래 화면으로 돌아온다', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(button('다시 투표'), findsOneWidget);
      expect(button('투표 바꾸기'), findsNothing);
      expect(polls.changeCalls, isEmpty);
      expect(rowWidget(tester, '토요일').isMine, isTrue);
      expect(rowWidget(tester, '일요일').isChosen, isFalse);
    });

    testWidgets('다시 열면 다시 내 선택지에서 시작한다 (취소 전의 선택이 남지 않는다)', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      await startRevote(tester);
      expect(rowWidget(tester, '토요일').isChosen, isTrue);
      expect(enabled(tester, '투표 바꾸기'), isFalse);
    });

    testWidgets('서버 값이 마감으로 바뀌면 다시 고르는 상태가 풀린다', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      polls.replacePoll(expired(voted: 0));
      await tester.pumpAndSettle();
      expect(button('투표 바꾸기'), findsNothing);
      expect(button('다시 투표'), findsNothing);
    });

    testWidgets('스크린리더: 내 투표와 새로 고른 선택지가 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('토요일, 내가 투표함')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('일요일, 선택함')), findsOneWidget);
      handle.dispose();
    });
  });

  group('바꾸기', () {
    testWidgets('투표 바꾸기를 누르면 새 선택지로 한 번 부르고, 결과가 바뀌어 보이고 알린다', (tester) async {
      await pump(tester, open(voted: 0));
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(polls.changeCalls, [(1, 11)]);
      expect(text('투표를 바꿨어요.'), findsOneWidget);
      expect(button('투표 바꾸기'), findsNothing);
      expect(button('다시 투표'), findsOneWidget);
      expect(rowWidget(tester, '일요일').isMine, isTrue);
      expect(rowWidget(tester, '토요일').isMine, isFalse);
      expect(text('2명'), findsNWidgets(2), reason: '토요일 3→2, 일요일 1→2');
    });

    testWidgets('바꾸는 중에는 내 기존 투표가 그대로 보이고(깜박임 없음) 모든 단추가 잠긴다', (tester) async {
      final gate = Completer<PollChangeResult>();
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) => gate.future,
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pump();
      // 호출이 끝나기 전: 결과 화면이 그대로이고 투표 안 한 상태의 안내가 보이지 않는다
      expect(text('하나만 고를 수 있어요'), findsNothing);
      expect(rowWidget(tester, '토요일').isMine, isTrue);
      expect(rowWidget(tester, '일요일').isLoading, isTrue);
      expect(tester.widget<SmashButton>(button('투표 바꾸기')).isLoading, isTrue);
      expect(tester.widget<SmashButton>(button('취소')).onPressed, isNull);
      expect(rowWidget(tester, '토요일').onSelect, isNull);
      gate.complete(PollChangeResult.success);
      await tester.pumpAndSettle();
    });

    testWidgets('연타해도 한 번만 부른다', (tester) async {
      final gate = Completer<PollChangeResult>();
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) => gate.future,
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pump();
      await tester.tap(button('투표 바꾸기'), warnIfMissed: false);
      await tester.tap(button('취소'), warnIfMissed: false);
      await tester.tap(row('토요일'), warnIfMissed: false);
      await tester.pump();
      expect(polls.changeCalls, hasLength(1));
      gate.complete(PollChangeResult.success);
      await tester.pumpAndSettle();
    });
  });

  group('실패', () {
    testWidgets('내 투표를 지우지 못하면: 내 투표는 그대로라고 안내하고 다시 고르는 상태에 남아 다시 시도할 수 있다', (
      tester,
    ) async {
      var fail = true;
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) async {
          if (fail) return PollChangeResult.deleteFailed;
          return PollChangeResult.success;
        },
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        text('투표를 바꾸지 못했어요. 내 투표는 그대로예요. 잠시 후 다시 시도해 주세요.'),
        findsOneWidget,
      );
      expect(rowWidget(tester, '토요일').isMine, isTrue);
      expect(rowWidget(tester, '일요일').isChosen, isTrue, reason: '고른 것이 남아 있다');
      expect(enabled(tester, '투표 바꾸기'), isTrue);
      expect(tester.widget<SmashButton>(button('투표 바꾸기')).isLoading, isFalse);

      fail = false;
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(polls.changeCalls, hasLength(2));
      expect(text('투표를 바꾸지 못했어요. 내 투표는 그대로예요. 잠시 후 다시 시도해 주세요.'), findsNothing);
    });

    testWidgets('지우지 못했을 때 취소하면 안내가 사라지고 원래 화면이다', (tester) async {
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) =>
            p.onChangeVote = (self, id, option) async =>
                PollChangeResult.deleteFailed,
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.textContaining('내 투표는 그대로예요'), findsNothing);
      expect(button('다시 투표'), findsOneWidget);
    });

    testWidgets('지운 뒤 새 투표가 실패하면: 투표하지 않은 상태로 보이고 다시 투표하라고 안내한다', (
      tester,
    ) async {
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) async {
          self.replacePoll(open()); // 서버에서 다시 받은 모습: 내 투표가 없다
          return PollChangeResult.voteFailed;
        },
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        text('투표를 바꾸지 못했어요. 지금은 투표하지 않은 상태예요. 다시 투표해 주세요.'),
        findsOneWidget,
      );
      expect(text('하나만 고를 수 있어요'), findsOneWidget);
      expect(button('투표 바꾸기'), findsNothing);
      expect(button('다시 투표'), findsNothing);
      // 선택지를 눌러 다시 투표할 수 있다
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      expect(polls.voteCalls, [(1, 11)]);
      expect(find.textContaining('투표하지 않은 상태예요'), findsNothing);
    });

    testWidgets('바꾸다가 다른 요청과 겹치면: 지우기 전이면 겹쳤다고, 지운 뒤면 투표하지 않은 상태도 알린다', (
      tester,
    ) async {
      var result = PollChangeResult.deleteConcurrent;
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) async {
          if (result == PollChangeResult.voteConcurrent) {
            self.replacePoll(open());
          }
          return result;
        },
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(text('다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(button('투표 바꾸기'), findsOneWidget, reason: '고른 것이 남아 있다');
      result = PollChangeResult.voteConcurrent;
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        text('다른 요청과 겹쳐서 투표를 바꾸지 못했어요. 지금은 투표하지 않은 상태예요. 잠시 후 다시 투표해 주세요.'),
        findsOneWidget,
      );
    });

    testWidgets('바꾸는 중 마감되어 지운 뒤 거절되면: 마감 안내와 결과만 보인다', (tester) async {
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) async {
          self.replacePoll(expired());
          return PollChangeResult.voteFailedClosed;
        },
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(
        text('투표가 마감되어 바꾸지 못했어요. 바꾸는 중에 마감되어 지금은 투표하지 않은 상태예요.'),
        findsOneWidget,
      );
      expect(button('다시 투표'), findsNothing);
      expect(button('투표 바꾸기'), findsNothing);
      expect(rowWidget(tester, '토요일').onSelect, isNull);
    });

    testWidgets('지우기를 서버가 마감으로 거절하면: 알리고 내 투표는 그대로, 마감 화면이 된다', (tester) async {
      await pump(
        tester,
        open(voted: 0),
        tweak: (p) => p.onChangeVote = (self, id, option) async {
          self.replacePoll(expired(voted: 0));
          return PollChangeResult.closed;
        },
      );
      await startRevote(tester);
      await tester.tap(row('일요일'));
      await tester.pumpAndSettle();
      await tester.tap(button('투표 바꾸기'));
      await tester.pumpAndSettle();
      expect(text('투표가 마감되어 바꿀 수 없어요. 내 투표는 그대로예요.'), findsOneWidget);
      expect(button('투표 바꾸기'), findsNothing);
      expect(button('다시 투표'), findsNothing);
      expect(rowWidget(tester, '토요일').isMine, isTrue);
    });
  });

  group('갤러리 미리 넣는 값', () {
    testWidgets('revoting 미리 값은 열자마자 다시 고르는 상태이다', (tester) async {
      await pump(
        tester,
        open(voted: 0),
        preset: const PollDetailPreset(revoting: true, choiceOptionId: 11),
      );
      expect(rowWidget(tester, '일요일').isChosen, isTrue);
      expect(enabled(tester, '투표 바꾸기'), isTrue);
    });

    testWidgets('lostVoteNotice 미리 값은 투표 없는 상태의 안내를 보인다', (tester) async {
      await pump(
        tester,
        open(),
        preset: const PollDetailPreset(lostVoteNotice: false),
      );
      expect(find.textContaining('지금은 투표하지 않은 상태예요'), findsOneWidget);
    });
  });
}
