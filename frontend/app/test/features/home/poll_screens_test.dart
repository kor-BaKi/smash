import 'package:app/core/design/smash_theme.dart';
import 'dart:io';

import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/core/error/error_messages.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/home/page/poll_result_sheet.dart';
import 'package:app/features/home/page/poll_widgets.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 투표 화면(S4): 목록, 상세, 결과 시트, 만들기. 서버 없이 가짜 투표 상태로 본다 (서버 호출은 `poll_screens_server_test`).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  final member = galleryMemberWithGroup;
  final admin = galleryAdminWithGroup;

  PollInfo open({
    int id = 1,
    int? voted,
    bool anonymous = false,
    String title = '',
    String createdAt = '2026-12-01T10:00:00',
    String? closedAt = '2026-12-20T14:00:00',
    List<String> options = const ['토요일', '일요일'],
    List<int> counts = const [],
    List<List<String>> voters = const [],
    String? description,
  }) => galleryPoll(
    id: id,
    title: title.isEmpty ? '투표 $id' : title,
    voted: voted,
    anonymous: anonymous,
    createdAt: createdAt,
    closedAt: closedAt,
    options: options,
    voteCounts: counts,
    voters: voters,
    description: description,
  );
  PollInfo expired({int id = 2, int? voted}) => galleryPoll(
    id: id,
    title: '마감된 투표 $id',
    voted: voted,
    createdAt: '2026-11-20T09:00:00',
    closedAt: '2026-11-25T18:00:00',
    expired: true,
  );
  PollInfo ended({int id = 3, int? voted}) => galleryPoll(
    id: id,
    title: '종료된 투표 $id',
    voted: voted,
    createdAt: '2026-11-18T09:00:00',
    closedAt: null,
    ended: true,
  );

  late FakePollNotifier polls;

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    required PollState state,
    UserInfo? user,
    double width = 360,
    double scale = 1.0,
    bool settle = true,
    void Function(FakePollNotifier)? tweak,
  }) async {
    polls = FakePollNotifier(state);
    tweak?.call(polls);
    tester.view.physicalSize = Size(width, 1600);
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
          home: page,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);

  test('새 투표 화면 소스에 어두운 옛 팔레트와 옛 위젯이 없다', () {
    for (final path in [
      'lib/features/home/page/poll_list_page.dart',
      'lib/features/home/page/poll_detail_page.dart',
      'lib/features/home/page/poll_create_page.dart',
      'lib/features/home/page/poll_result_sheet.dart',
      'lib/features/home/page/poll_widgets.dart',
    ]) {
      final code = File(path)
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code, isNot(contains('AppColors')), reason: path);
      expect(code, isNot(contains('app_theme')), reason: path);
      expect(
        code,
        isNot(contains('SmashColors.success')),
        reason: '$path: 투표에는 성공 초록을 쓰지 않는다',
      );
      expect(code, isNot(contains('AlertDialog')), reason: path);
      expect(
        RegExp(r'(?<!Smash)SnackBar\(').hasMatch(code),
        isFalse,
        reason: '$path: 새 스낵바는 showSmashSnackBar',
      );
    }
    expect(
      File('lib/features/home/page/poll_result_dialog.dart').existsSync(),
      isFalse,
    );
  });

  group('투표 상태 표시 (PollPhase)', () {
    test('서버가 준 isClosed와 isExpired로만 정한다', () {
      expect(pollPhaseOf(open()), PollPhase.open);
      expect(pollPhaseOf(expired()), PollPhase.deadlinePassed);
      expect(pollPhaseOf(ended()), PollPhase.ended);
    });
    test('배지의 글자와 아이콘과 색이 상태마다 다르다', () {
      final labels = {
        for (final p in PollPhase.values) PollPhaseBadge.labelOf(p),
      };
      final icons = {
        for (final p in PollPhase.values) PollPhaseBadge.iconOf(p),
      };
      final colors = {
        for (final p in PollPhase.values) PollPhaseBadge.colorsOf(p),
      };
      expect(labels, {'진행 중', '마감', '종료'});
      expect(icons.length, 3);
      expect(colors.length, 3);
      for (final p in PollPhase.values) {
        final (bg, fg) = PollPhaseBadge.colorsOf(p);
        expect(bg, isNot(SmashColors.successBg));
        expect(fg, isNot(SmashColors.success));
        expect(fg, isNot(SmashColors.poll));
      }
    });
    test('마감 줄: 시각이 있으면 "12월 20일 14:00 마감", 없으면 임원이 직접 종료', () {
      expect(pollDeadlineText(open()), '12월 20일 14:00 마감');
      expect(pollDeadlineText(open(closedAt: null)), '마감 시각 없이 임원이 직접 종료해요');
    });
  });

  group('투표 목록', () {
    Future<void> openList(
      WidgetTester tester,
      PollState state, {
      UserInfo? user,
      double width = 360,
      double scale = 1.0,
      bool settle = true,
    }) => pump(
      tester,
      const PollListPage(),
      state: state,
      user: user,
      width: width,
      scale: scale,
      settle: settle,
    );

    testWidgets('열면 전체 목록을 한 번 불러온다 (예전과 같은 loadPolls)', (tester) async {
      await openList(tester, PollState(polls: [open()]));
      expect(polls.listLoadCalls.length, 1);
    });

    testWidgets('진행 중인 투표와 마감된 투표가 구역으로 나뉜다', (tester) async {
      await openList(tester, PollState(polls: [open(), expired(), ended()]));
      expect(text('진행 중인 투표'), findsOneWidget);
      expect(text('마감된 투표'), findsOneWidget);
      expect(
        tester.getTopLeft(text('진행 중인 투표')).dy,
        lessThan(tester.getTopLeft(text('마감된 투표')).dy),
      );
      expect(find.byType(PollListCard), findsNWidgets(3));
    });

    testWidgets('진행 중만 있으면 마감된 투표 구역 제목이 없다, 마감만 있으면 진행 중 구역 제목이 없다', (
      tester,
    ) async {
      await openList(tester, PollState(polls: [open()]));
      expect(text('마감된 투표'), findsNothing);
      await openList(tester, PollState(polls: [expired()]));
      expect(text('진행 중인 투표'), findsNothing);
      expect(text('마감된 투표'), findsOneWidget);
    });

    testWidgets('진행 중: 투표하지 않은 것이 위에 오고 "투표해 주세요" 표시가 붙는다, 투표한 것은 "투표했어요"', (
      tester,
    ) async {
      await openList(
        tester,
        PollState(
          polls: [
            open(
              id: 1,
              voted: 0,
              title: '투표한 것',
              createdAt: '2026-12-05T10:00:00',
            ),
            open(id: 2, title: '안 한 것 오래됨', createdAt: '2026-12-01T10:00:00'),
            open(id: 3, title: '안 한 것 최신', createdAt: '2026-12-04T10:00:00'),
          ],
        ),
      );
      double top(String t) => tester.getTopLeft(text(t)).dy;
      expect(top('안 한 것 최신'), lessThan(top('안 한 것 오래됨')));
      expect(top('안 한 것 오래됨'), lessThan(top('투표한 것')));
      expect(text('투표해 주세요'), findsNWidgets(2));
      expect(text('투표했어요'), findsOneWidget);
    });

    testWidgets('마감된 카드는 "투표해 주세요"가 없다 (마감과 종료 배지가 다르다)', (tester) async {
      await openList(tester, PollState(polls: [expired(), ended()]));
      expect(text('투표해 주세요'), findsNothing);
      expect(text('마감'), findsOneWidget);
      expect(text('종료'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_bottom), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    });

    testWidgets('카드: 투표 배지, 기명 또는 익명, 마감 시각, 참여 수', (tester) async {
      await openList(
        tester,
        PollState(
          polls: [
            open(anonymous: true, counts: const [3, 2]),
          ],
        ),
      );
      expect(text('투표'), findsWidgets);
      expect(text('익명 투표'), findsOneWidget);
      expect(text('12월 20일 14:00 마감'), findsOneWidget);
      expect(text('5명 참여'), findsOneWidget);
    });

    testWidgets('카드 전체가 하나의 버튼이고 스크린리더가 제목, 상태, 마감, 참여, 내 투표를 한 번에 읽는다', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openList(
        tester,
        PollState(
          polls: [
            open(title: 'MT 날짜', counts: const [3, 2]),
          ],
        ),
      );
      expect(
        find.bySemanticsLabel(
          'MT 날짜, 진행 중, 기명 투표, 12월 20일 14:00 마감, 5명 참여, 아직 투표하지 않았어요',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('카드를 누르면 투표 상세가 열린다', (tester) async {
      await openList(tester, PollState(polls: [open(id: 7)]));
      await tester.tap(find.byType(PollListCard));
      await tester.pumpAndSettle();
      expect(find.byType(PollDetailPage), findsOneWidget);
      expect(polls.detailLoadCalls, [7]);
    });

    testWidgets('상세에서 돌아오면 목록을 다시 받는다', (tester) async {
      await openList(tester, PollState(polls: [open(id: 7)]));
      expect(polls.listLoadCalls.length, 1);
      await tester.tap(find.byType(PollListCard));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(polls.listLoadCalls.length, 2);
    });

    testWidgets('투표가 하나도 없으면 빈 상태 안내 (부원과 임원 문구가 다르다)', (tester) async {
      await openList(tester, const PollState());
      expect(text('아직 투표가 없어요'), findsOneWidget);
      expect(text('새 투표가 열리면 여기에서 볼 수 있어요.'), findsOneWidget);
      await openList(tester, const PollState(), user: admin);
      expect(text('"투표 만들기"로 첫 투표를 열어 보세요.'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 자리 표시 (스크린리더는 불러오는 중이라고 읽는다)', (tester) async {
      final handle = tester.ensureSemantics();
      await openList(tester, const PollState(isLoading: true), settle: false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.bySemanticsLabel('투표를 불러오고 있어요'), findsOneWidget);
      expect(text('아직 투표가 없어요'), findsNothing);
      handle.dispose();
    });

    testWidgets('불러오기 실패: 안내와 다시 시도, 다시 시도하면 다시 부른다', (tester) async {
      await openList(tester, const PollState(errorMessage: '실패'));
      expect(text('투표를 불러오지 못했어요'), findsOneWidget);
      expect(polls.listLoadCalls.length, 1);
      await tester.tap(text('다시 시도'));
      await tester.pumpAndSettle();
      expect(polls.listLoadCalls.length, 2);
    });

    testWidgets('이미 보이는 목록은 새로고침이 실패해도 그대로다 (오류 안내로 바뀌지 않는다)', (tester) async {
      await openList(tester, PollState(polls: [open()], errorMessage: '실패'));
      expect(find.byType(PollListCard), findsOneWidget);
      expect(text('투표를 불러오지 못했어요'), findsNothing);
    });

    testWidgets('당겨서 새로고침하면 다시 받는다', (tester) async {
      await openList(tester, PollState(polls: [open()]));
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(polls.listLoadCalls.length, 2);
    });

    testWidgets('임원에게만 "투표 만들기"가 있고 누르면 만들기 화면이 열린다', (tester) async {
      await openList(tester, PollState(polls: [open()]));
      expect(find.widgetWithText(SmashButton, '투표 만들기'), findsNothing);
      await openList(tester, PollState(polls: [open()]), user: admin);
      await tester.tap(find.widgetWithText(SmashButton, '투표 만들기'));
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsOneWidget);
    });

    testWidgets('긴 제목은 세 줄까지 보이고 넘치지 않는다 (폭 320, 글자 2.0)', (tester) async {
      await openList(
        tester,
        PollState(
          polls: [
            open(
              title: '다음 달 정기 모임의 장소와 시간을 함께 정해 봐요 모두 꼭 참여해 주세요',
              description: '장소와 시간을 정하는 투표예요. 가능한 날짜를 모두 골라 주세요 꼭 참여해 주세요.',
            ),
          ],
        ),
        width: 320,
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('투표 상세', () {
    Future<void> openDetail(
      WidgetTester tester,
      PollInfo poll, {
      UserInfo? user,
      PollDetailPreset? preset,
      double width = 360,
      double scale = 1.0,
    }) => pump(
      tester,
      PollDetailPage(pollId: poll.id, preset: preset),
      state: PollState(selectedPoll: poll, polls: [poll]),
      user: user,
      width: width,
      scale: scale,
    );

    testWidgets('열면 이 투표의 상세를 불러온다', (tester) async {
      await openDetail(tester, open(id: 4));
      expect(polls.detailLoadCalls, [4]);
    });

    testWidgets('진행 중, 투표 전: "하나만 고를 수 있어요" 안내와 선택 줄, 결과 숫자는 숨김', (
      tester,
    ) async {
      await openDetail(tester, open(counts: const [3, 1]));
      expect(text('하나만 고를 수 있어요'), findsOneWidget);
      expect(find.byType(SmashPollOptionRow), findsNWidgets(2));
      expect(text('75%'), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(2));
      expect(text('진행 중'), findsOneWidget);
    });

    testWidgets('선택지를 누르면 vote가 불리고 결과(비율, 득표 수, 내 선택 체크)가 보인다', (
      tester,
    ) async {
      await openDetail(tester, open(counts: const [3, 1]));
      await tester.tap(text('토요일'));
      await tester.pumpAndSettle();
      expect(polls.voteCalls, [(1, 10)]);
      expect(text('하나만 고를 수 있어요'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(text('4명'), findsOneWidget);
    });

    testWidgets('투표 후: 선택지마다 비율과 득표 수, 내 선택은 체크, 더 눌러도 투표하지 않는다', (
      tester,
    ) async {
      await openDetail(tester, open(voted: 0, counts: const [3, 1]));
      expect(text('75%'), findsOneWidget);
      expect(text('25%'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(text('일요일'), warnIfMissed: false);
      await tester.pump();
      expect(polls.voteCalls, isEmpty);
    });

    testWidgets('마감: 안내(모래시계, 주황)와 결과만, 선택 불가', (tester) async {
      await openDetail(tester, expired(id: 5));
      expect(text('마감 시각이 지나 투표가 닫혔어요. 결과만 볼 수 있어요'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_bottom), findsOneWidget);
      expect(text('하나만 고를 수 있어요'), findsNothing);
      await tester.tap(
        find.byType(SmashPollOptionRow).first,
        warnIfMissed: false,
      );
      await tester.pump();
      expect(polls.voteCalls, isEmpty);
    });

    testWidgets('종료: 안내(자물쇠, 중립)와 결과만 — 마감과 문구가 다르다', (tester) async {
      await openDetail(tester, ended(id: 6));
      expect(text('임원이 투표를 종료했어요. 결과만 볼 수 있어요'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_bottom), findsNothing);
      expect(text('마감 시각이 지나 투표가 닫혔어요. 결과만 볼 수 있어요'), findsNothing);
    });

    testWidgets('기명: 선택지 줄에는 이름이 없고 "투표자 보기" 단추가 투표 전에도 있다 (공개 범위는 예전과 같다)', (
      tester,
    ) async {
      await openDetail(
        tester,
        open(
          voters: const [
            ['김하늘', '박바다'],
            ['이구름'],
          ],
        ),
      );
      expect(text('김하늘, 박바다'), findsNothing);
      expect(text('이구름'), findsNothing);
      final button = find.widgetWithText(SmashButton, '투표자 보기');
      expect(button, findsOneWidget);
      expect(
        tester.widget<SmashButton>(button).variant,
        SmashButtonVariant.secondary,
      );
      expect(
        tester.getTopLeft(button).dy,
        greaterThan(tester.getBottomLeft(text('일요일')).dy),
        reason: '선택지 목록 아래',
      );
    });

    testWidgets('기명인데 투표한 사람이 한 명도 없으면 단추 대신 안내만 보인다', (tester) async {
      await openDetail(tester, open());
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
      expect(text('아직 투표한 사람이 없어요'), findsOneWidget);
    });

    testWidgets('익명: 이름이 없다', (tester) async {
      await openDetail(
        tester,
        open(
          voted: 0,
          anonymous: true,
          voters: const [
            ['김하늘'],
            [],
          ],
        ),
      );
      expect(text('김하늘'), findsNothing);
      expect(text('익명 투표'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
      expect(text('아직 투표한 사람이 없어요'), findsNothing);
    });

    testWidgets('처리 중: 고른 선택지에 진행 표시가 있고 다른 선택지는 눌러지지 않는다', (tester) async {
      await pump(
        tester,
        const PollDetailPage(
          pollId: 1,
          preset: PollDetailPreset(pendingOptionId: 10),
        ),
        state: PollState(selectedPoll: open(), polls: [open()]),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // 처리 중에는 다른 선택지를 눌러도 투표가 또 나가지 않는다
      await tester.tap(text('일요일'), warnIfMissed: false);
      await tester.pump();
      expect(polls.voteCalls, isEmpty);
    });

    testWidgets('부원에게는 임원 기능이 없고, 임원에게는 진행 중인 투표에만 "투표 종료하기"가 있다', (
      tester,
    ) async {
      await openDetail(tester, open());
      expect(text('투표 종료하기'), findsNothing);
      expect(text('임원 기능'), findsNothing);
      await openDetail(tester, open(), user: admin);
      expect(text('투표 종료하기'), findsOneWidget);
      await openDetail(tester, expired(id: 1), user: admin);
      expect(text('투표 종료하기'), findsNothing, reason: '이미 닫힌 투표');
    });

    testWidgets('투표 종료하기: 확인 대화상자(해요체, 위험 버튼)를 거치고, 취소하면 종료하지 않는다', (
      tester,
    ) async {
      await openDetail(tester, open(), user: admin);
      await tester.ensureVisible(text('투표 종료하기'));
      await tester.tap(text('투표 종료하기'));
      await tester.pumpAndSettle();
      expect(text('투표를 종료할까요?\n종료한 뒤에는 되돌릴 수 없어요.'), findsOneWidget);
      final confirm = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '종료'),
      );
      expect(confirm.variant, SmashButtonVariant.danger);
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(polls.closeCalls, isEmpty);
    });

    testWidgets('확인하면 close가 불리고 투표가 종료로 바뀐다', (tester) async {
      await openDetail(tester, open(), user: admin);
      await tester.ensureVisible(text('투표 종료하기'));
      await tester.tap(text('투표 종료하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '종료'));
      await tester.pumpAndSettle();
      expect(polls.closeCalls, [1]);
      expect(text('임원이 투표를 종료했어요. 결과만 볼 수 있어요'), findsOneWidget);
      expect(text('투표 종료하기'), findsNothing);
    });

    testWidgets('투표가 실패하면 알림이 뜨고 선택은 그대로다', (tester) async {
      await openDetail(tester, open());
      polls.onVote = (self, id, option) async =>
          self.setState(self.state.copyWith(errorMessage: '투표에 실패했습니다.'));
      await tester.tap(text('토요일'));
      await tester.pumpAndSettle();
      expect(text('투표를 처리하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(text('하나만 고를 수 있어요'), findsOneWidget);
    });

    testWidgets('불러오기 실패: 안내와 다시 시도, 다시 시도하면 다시 부른다', (tester) async {
      await pump(
        tester,
        const PollDetailPage(pollId: 1),
        state: const PollState(errorMessage: '실패'),
      );
      expect(text('투표를 불러오지 못했어요'), findsOneWidget);
      expect(polls.detailLoadCalls.length, 1);
      await tester.tap(text('다시 시도'));
      await tester.pumpAndSettle();
      expect(polls.detailLoadCalls.length, 2);
    });

    testWidgets('다른 투표를 보다 온 값이 남아 있어도 이 투표가 아니면 보이지 않는다', (tester) async {
      await pump(
        tester,
        const PollDetailPage(pollId: 1),
        state: PollState(selectedPoll: open(id: 99, title: '남은 다른 투표')),
      );
      expect(text('남은 다른 투표'), findsNothing);
    });

    testWidgets('불러오는 중에는 자리 표시 (스크린리더는 불러오는 중이라고 읽는다)', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        const PollDetailPage(pollId: 1),
        state: const PollState(isLoading: true),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.bySemanticsLabel('투표를 불러오고 있어요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('긴 선택지 이름과 많은 선택지: 넘치지 않고 줄은 높이 48 이상 (폭 320, 글자 2.0)', (
      tester,
    ) async {
      await openDetail(
        tester,
        open(
          title: '다음 달 정기 모임의 장소와 시간을 함께 정해 봐요 모두 꼭 참여해 주세요',
          options: [
            '학교 앞 체육관에서 오후 일곱 시에 모여서 같이 운동해요',
            '시청 근처 체육관에서 오후 여섯 시',
            for (var i = 3; i <= 9; i++) '선택지 $i',
          ],
        ),
        width: 320,
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
      for (final e in find.byType(SmashPollOptionRow).evaluate()) {
        expect(
          tester.getSize(find.byWidget(e.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  });

  group('투표 결과 시트', () {
    Future<void> openSheet(
      WidgetTester tester,
      PollInfo poll, {
      UserInfo? user,
      PollState? state,
    }) async {
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPollResultSheet(context, pollId: poll.id),
              child: const Text('열기'),
            ),
          ),
        ),
        state: state ?? PollState(selectedPoll: poll, polls: [poll]),
        user: user,
      );
      await tester.tap(text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('열면 상세를 불러오고 결과(비율, 득표 수)를 투표 전에도 보인다', (tester) async {
      await openSheet(tester, open(counts: const [3, 1]));
      expect(polls.detailLoadCalls, [1]);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(text('투표 결과'), findsOneWidget);
      expect(text('75%'), findsOneWidget);
      expect(text('3명'), findsOneWidget);
    });

    testWidgets('내 선택은 체크, 마감과 종료는 안내가 다르다', (tester) async {
      await openSheet(tester, open(voted: 1, counts: const [3, 1]));
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await openSheet(tester, ended(id: 1));
      expect(text('임원이 투표를 종료했어요. 결과만 볼 수 있어요'), findsOneWidget);
    });

    testWidgets('기명: 선택지 줄에는 이름이 없고 "투표자 보기" 단추가 있다', (tester) async {
      await openSheet(
        tester,
        open(
          voted: 0,
          counts: const [2, 1],
          voters: const [
            ['김하늘', '박바다'],
            ['이구름'],
          ],
        ),
      );
      expect(text('김하늘'), findsNothing);
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsOneWidget);
    });

    testWidgets('익명: 이름이 없다', (tester) async {
      await openSheet(
        tester,
        open(
          voted: 0,
          anonymous: true,
          voters: const [
            ['김하늘'],
            [],
          ],
        ),
      );
      expect(text('김하늘'), findsNothing);
      expect(find.widgetWithText(SmashButton, '투표자 보기'), findsNothing);
    });

    testWidgets('부원에게는 투표 종료하기가 없고, 임원에게는 진행 중인 투표에만 있다', (tester) async {
      await openSheet(tester, open());
      expect(text('투표 종료하기'), findsNothing);
      await openSheet(tester, open(), user: admin);
      expect(text('투표 종료하기'), findsOneWidget);
    });

    testWidgets('임원이 종료를 확인하면 close가 불리고 시트가 닫힌다 (예전 대화상자와 같다)', (
      tester,
    ) async {
      await openSheet(tester, open(), user: admin);
      await tester.ensureVisible(text('투표 종료하기'));
      await tester.tap(text('투표 종료하기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '종료'));
      await tester.pumpAndSettle();
      expect(polls.closeCalls, [1]);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('불러오기 실패: 안내와 다시 시도', (tester) async {
      await openSheet(
        tester,
        open(),
        state: const PollState(errorMessage: '실패'),
      );
      expect(text('결과를 불러오지 못했어요'), findsOneWidget);
      await tester.tap(text('다시 시도'));
      await tester.pumpAndSettle();
      expect(polls.detailLoadCalls.length, 2);
    });
  });

  group('투표 만들기', () {
    Future<void> openCreate(
      WidgetTester tester, {
      PollCreatePreset? preset,
      PollState state = const PollState(),
      double width = 360,
      double scale = 1.0,
      bool settle = true,
    }) => pump(
      tester,
      PollCreatePage(preset: preset),
      state: state,
      user: admin,
      width: width,
      scale: scale,
      settle: settle,
    );

    testWidgets('구성: 제목, 설명(선택), 선택지 2개, 선택지 추가, 익명 투표, 마감 시간 설정, 알림 보내기, 등록', (
      tester,
    ) async {
      await openCreate(tester);
      for (final t in ['제목', '설명 (선택)', '선택지 1', '선택지 2']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.widgetWithText(SmashButton, '선택지 추가'), findsOneWidget);
      for (final t in ['익명 투표', '마감 시간 설정', '알림 보내기']) {
        expect(text(t), findsOneWidget, reason: t);
      }
      expect(find.widgetWithText(SmashButton, '등록'), findsOneWidget);
      expect(
        find.byIcon(Icons.close),
        findsNothing,
        reason: '선택지는 2개까지 지울 수 없다',
      );
    });

    testWidgets('제목이 비면 제목 칸 아래에, 선택지가 2개 미만이면 선택지 아래에 알리고 서버를 부르지 않는다', (
      tester,
    ) async {
      await openCreate(tester);
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(text('제목을 입력해 주세요.'), findsOneWidget);
      expect(text('선택지를 2개 이상 입력해 주세요.'), findsOneWidget);
      expect(polls.createCalls, isEmpty);
    });

    testWidgets('입력하면 오류 문구가 사라진다', (tester) async {
      await openCreate(tester);
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'MT');
      await tester.pump();
      expect(text('제목을 입력해 주세요.'), findsNothing);
    });

    testWidgets('빈 선택지는 세지 않는다 (비어 있지 않은 선택지가 2개 이상이어야 한다)', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['토요일', '', '  ']),
      );
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(text('선택지를 2개 이상 입력해 주세요.'), findsOneWidget);
      expect(polls.createCalls, isEmpty);
    });

    testWidgets('선택지를 추가하면 3번째부터 지우기 버튼이 생기고, 지우면 줄어든다 (2개 아래로는 안 된다)', (
      tester,
    ) async {
      await openCreate(tester);
      await tester.tap(find.widgetWithText(SmashButton, '선택지 추가'));
      await tester.pumpAndSettle();
      expect(find.text('선택지 3'), findsWidgets);
      expect(find.byIcon(Icons.close), findsNWidgets(3));
      await tester.tap(find.bySemanticsLabel('선택지 3 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('선택지 3'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('등록: 입력한 값을 그대로 보낸다 (제목, 설명 없으면 null, 기명, 마감 없음, 선택지, 알림 켜짐)', (
      tester,
    ) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(
          title: '  MT 날짜 정하기  ',
          options: [' 토요일 ', '일요일', ''],
        ),
      );
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(polls.createCalls.length, 1);
      final c = polls.createCalls.single;
      expect(c.title, 'MT 날짜 정하기');
      expect(c.description, isNull);
      expect(c.isAnonymous, isFalse);
      expect(c.closedAt, isNull);
      expect(c.options, ['토요일', '일요일']);
      expect(c.sendNotification, isTrue);
    });

    testWidgets('설명, 익명, 마감 시각, 알림 끔도 그대로 보낸다 (마감 시각은 로컬 ISO 문자열)', (
      tester,
    ) async {
      await openCreate(
        tester,
        preset: PollCreatePreset(
          title: '신입 환영회',
          description: '시간을 정해요',
          options: const ['금요일', '토요일'],
          anonymous: true,
          hasDeadline: true,
          closedAt: DateTime(2026, 12, 20, 23, 59),
          sendNotification: false,
        ),
      );
      await tester.ensureVisible(find.widgetWithText(SmashButton, '등록'));
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      final c = polls.createCalls.single;
      expect(c.description, '시간을 정해요');
      expect(c.isAnonymous, isTrue);
      expect(c.closedAt, DateTime(2026, 12, 20, 23, 59).toIso8601String());
      expect(c.sendNotification, isFalse);
    });

    testWidgets('마감 시간 설정을 끄면 고른 시각이 있어도 보내지 않는다 (임원이 직접 종료)', (tester) async {
      await openCreate(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: false,
          closedAt: DateTime(2026, 12, 20, 23, 59),
        ),
      );
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(polls.createCalls.single.closedAt, isNull);
    });

    testWidgets('성공하면 화면이 닫힌다', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PollCreatePage(
                    preset: PollCreatePreset(title: 'MT', options: ['가', '나']),
                  ),
                ),
              ),
              child: const Text('열기'),
            ),
          ),
        ),
        state: const PollState(),
        user: admin,
      );
      await tester.tap(text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '등록'));
      await tester.pumpAndSettle();
      expect(find.byType(PollCreatePage), findsNothing);
    });

    testWidgets('서버가 실패하면 화면에 남고 안내가 뜬다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
        state: const PollState(errorMessage: '투표 생성에 실패했습니다.'),
      );
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('다른 요청과 겹치면 그렇게 알리고 쓴 내용은 그대로이다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
        state: const PollState(errorMessage: ErrorMessages.concurrent),
      );
      expect(text('다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(text('MT'), findsOneWidget);
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
    });

    testWidgets('등록 중에는 버튼에 처리 중 표시가 뜨고 눌러지지 않는다', (tester) async {
      await openCreate(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
        state: const PollState(isSubmitting: true),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester
            .widget<SmashButton>(find.widgetWithText(SmashButton, '등록'))
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      '입력 중 보호가 있다 (S2c): 나갈 때 확인은 SmashLeaveGuard가 한다 (자세한 동작은 input_protection_test)',
      (tester) async {
        final source = File(
          'lib/features/home/page/poll_create_page.dart',
        ).readAsStringSync();
        expect(source.contains('SmashLeaveGuard('), isTrue);
        expect(source.contains('isDirty'), isTrue);
      },
    );

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('폭 $width, 글자 2.0, 선택지 많음: 넘치지 않고 누르는 것은 높이 48 이상이다', (
        tester,
      ) async {
        await openCreate(
          tester,
          preset: PollCreatePreset(
            title: '회식 메뉴 정하기',
            options: [for (var i = 1; i <= 8; i++) '메뉴 $i'],
            hasDeadline: true,
          ),
          width: width,
          scale: 2.0,
        );
        expect(tester.takeException(), isNull);
        for (final e in find.byType(SmashPressable).evaluate()) {
          final size = tester.getSize(find.byWidget(e.widget));
          expect(size.height, greaterThanOrEqualTo(48));
        }
      });
    }
  });
}
