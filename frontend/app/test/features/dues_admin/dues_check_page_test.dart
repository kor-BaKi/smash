import 'package:app/core/design/smash_theme.dart';
import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:app/core/design/components/components.dart';
import 'package:app/core/storage/dues_filter_storage.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_remote.dart';
import 'package:app/features/dues_admin/dues_check_page.dart';
import 'package:app/features/dues_admin/dues_next_round_card.dart';
import 'package:app/features/dues_admin/dues_round_form_page.dart';
import 'package:app/features/dues_admin/dues_round_page.dart';
import 'package:app/features/dues_member/dues_member_models.dart'
    show MyDuesLevel;
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/chip_row_checks.dart';
import '../../support/screen_pump.dart';
import 'dues_admin_provider_test.dart' show timeout;

typedef M = DuesAdminMessages;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  Future<void> open(
    WidgetTester t,
    FakeDuesAdminRemote remote,
    Widget page, {
    UserInfo? user,
    FakeDuesFilterStorage? storage,
    FakeSemesterAdminRemote? semesters,
    double height = 2400,
  }) async {
    t.view.physicalSize = Size(402, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          duesAdminRemoteProvider.overrideWithValue(remote),
          semesterAdminRemoteProvider.overrideWithValue(
            semesters ?? FakeSemesterAdminRemote(),
          ),
          duesFilterStorageProvider.overrideWithValue(
            storage ?? FakeDuesFilterStorage(),
          ),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryAdminWithGroup),
            ),
          ),
        ],
        child: MaterialApp(theme: SmashTheme.light(), home: page),
      ),
    );
    await t.pumpAndSettle();
  }

  Widget check({int? groupId, int round = 2}) =>
      DuesCheckPage(roundId: round, today: fakeDuesToday, groupId: groupId);

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// 조 칩 줄에서 고른 칩
  String chosen(WidgetTester t) => t
      .widgetList<SmashChip>(find.byType(SmashChip))
      .singleWhere((c) => c.selected)
      .label;

  Finder rowOf(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(DuesMemberRow));
  bool pillOn(String name) => find
      .descendant(of: rowOf(name), matching: find.text(M.confirmedPill))
      .evaluate()
      .isNotEmpty;
  bool iconOn(WidgetTester t, String name) =>
      t
          .widget<Icon>(
            find.descendant(of: rowOf(name), matching: find.byType(Icon)),
          )
          .icon ==
      Icons.check_box;

  group('납부 확인', () {
    testWidgets('미납은 빈 체크, 1차는 체크, 2차는 체크와 알약이고 스크린리더가 함께 읽는다', (t) async {
      final handle = t.ensureSemantics();
      await open(t, FakeDuesAdminRemote(checked: 45), check());
      // 부원051 미납, 부원001 1차, 부원011 2차
      expect((iconOn(t, '부원051'), pillOn('부원051')), (false, false));
      expect((iconOn(t, '부원001'), pillOn('부원001')), (true, false));
      expect((iconOn(t, '부원011'), pillOn('부원011')), (true, true));
      for (final (label, state) in [
        ('부원051, 00000051', CheckedState.isFalse),
        ('부원001, 00000001', CheckedState.isTrue),
        ('부원011, 송금 확인, 00000011', CheckedState.isTrue),
      ]) {
        final data = t
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData();
        expect(data.flagsCollection.isChecked, state, reason: label);
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
      }
      handle.dispose();
    });

    testWidgets('미납을 누르면 시트 없이 송금 확인이 된다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(t, r, check());
      await tap(t, find.text('부원001'));
      expect(r.calls.last, 'payment 2 1 true');
      expect((iconOn(t, '부원001'), pillOn('부원001')), (true, true));
    });

    testWidgets('1차를 누르면 고르는 시트: 송금 확인은 바로, 되돌리기는 한 번 더 묻는다', (t) async {
      final r = FakeDuesAdminRemote(checked: 45);
      await open(t, r, check());
      await tap(t, find.text('부원001'));
      expect(find.text(M.openedMessage), findsOneWidget);
      expect(r.count('payment'), 0);
      await tap(t, find.text(M.revert));
      expect(find.text(M.revertMessage('부원001')), findsOneWidget);
      expect(r.count('payment'), 0);
      await tap(t, button(M.keep));
      expect(r.count('payment'), 0);

      await tap(t, find.text('부원001'));
      await tap(t, find.text(M.markConfirmed).last);
      expect(r.calls.last, 'payment 2 1 true');
      expect(pillOn('부원001'), isTrue);
    });

    testWidgets('2차를 누르면 되돌리기 확인 시트이고, 확인해야 되돌린다', (t) async {
      final r = FakeDuesAdminRemote(checked: 45);
      await open(t, r, check());
      await tap(t, find.text('부원011'));
      expect(
        find.text('부원011 부원이에요. 부원에게 "입금이 확인되지 않았어요"라고 보여요.'),
        findsOneWidget,
      );
      expect(r.count('payment'), 0);
      await tap(t, find.text(M.revert));
      expect(r.calls.last, 'payment 2 11 false');
      expect((iconOn(t, '부원011'), pillOn('부원011')), (false, false));
    });

    testWidgets('저장 중에는 그 줄만 잠기고, 끝나기 전에는 나가지 못한다', (t) async {
      final r = FakeDuesAdminRemote(paymentGate: Completer());
      await open(
        t,
        r,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => check())),
            child: const Text('열기'),
          ),
        ),
      );
      await tap(t, find.text('열기'));
      await t.tap(find.text('부원001'));
      await t.pump();
      expect(find.textContaining(M.savingRow), findsOneWidget);
      bool locked(String name) =>
          t
              .widget<SmashPressable>(
                find.descendant(
                  of: rowOf(name),
                  matching: find.byType(SmashPressable),
                ),
              )
              .onPressed ==
          null;
      expect(locked('부원001'), isTrue);
      expect(locked('부원011'), isFalse);
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(DuesCheckPage), findsOneWidget);
      r.paymentGate!.complete();
      await t.pumpAndSettle();
      expect(locked('부원001'), isFalse);
      expect(r.count('payment'), 1);
      await tap(t, find.bySemanticsLabel('뒤로').last);
      expect(find.byType(DuesCheckPage), findsNothing);
    });

    testWidgets('실패하면 원래대로 돌리고 알린다', (t) async {
      final r = FakeDuesAdminRemote(
        paymentErrors: [fakeDuesError(500, 'SERVER_ERROR')],
      );
      await open(t, r, check());
      await tap(t, find.text('부원001'));
      expect(iconOn(t, '부원001'), isFalse);
      expect(
        find.text(M.payError(DuesErrorKind.failed, '부원001')),
        findsOneWidget,
      );
    });

    testWidgets('조는 인원 × 금액 = 합계, 전체는 합계만 보이고 조 이름이 줄에 보인다', (t) async {
      final storage = FakeDuesFilterStorage();
      await open(
        t,
        FakeDuesAdminRemote(checked: 45),
        check(),
        storage: storage,
      );
      expect(find.text('5명 × 13,000원 = 65,000원'), findsOneWidget);
      expect(find.text('예상 8명, 104,000원'), findsOneWidget);
      expect(chosen(t), '월 1-3시');
      for (final g in fakeDuesAccounts()) {
        expect(find.widgetWithText(SmashChip, g.groupLabel), findsOneWidget);
      }
      await tap(t, find.widgetWithText(SmashChip, M.allGroups));
      expect(chosen(t), M.allGroups);
      expect(storage.saved, (groupId: null));
      expect(find.text('45명, 합계 585,000원'), findsOneWidget);
      expect(find.text('예상 80명, 1,040,000원'), findsOneWidget);
      expect(find.textContaining('×'), findsNothing);
      expect(find.text('00000046, 수 3-5시'), findsOneWidget);
    });

    testWidgets('줄을 밀어 마지막 조를 고르면 기억하고, 다시 열면 그 조가 보이는 자리에 있다', (t) async {
      final storage = FakeDuesFilterStorage();
      final last = fakeDuesAccounts().last;
      await open(t, FakeDuesAdminRemote(), check(), storage: storage);
      await t.drag(find.byType(SmashChip).first, const Offset(-3000, 0));
      await t.pumpAndSettle();
      await tap(t, find.widgetWithText(SmashChip, last.groupLabel));
      expect(chosen(t), last.groupLabel);
      expect(storage.saved, (groupId: last.groupId));
      await t.pumpWidget(const SizedBox());
      await open(t, FakeDuesAdminRemote(), check(), storage: storage);
      expect(chosen(t), last.groupLabel);
      expectChipRowsFit(t, 402);
    });

    testWidgets('송금 확인 안 된 사람만 보기: 남은 사람이 없으면 알린다', (t) async {
      final r = FakeDuesAdminRemote(checked: 45);
      await open(t, r, check());
      await tap(t, find.text(M.unconfirmedOnly));
      expect(find.byType(DuesMemberRow), findsNWidgets(5));
      r.members = [
        for (final m in r.members) m.withLevel(MyDuesLevel.confirmed),
      ];
      await t.fling(find.text('12월 회비'), const Offset(0, 1400), 3000);
      await t.pumpAndSettle();
      expect(find.text(M.allConfirmedTitle), findsOneWidget);
    });

    testWidgets('전체 100명: 보이는 줄만 만들고, 한 명을 체크해도 끝까지 스크롤된다', (t) async {
      final r = FakeDuesAdminRemote(members: 100);
      await open(t, r, check(), user: FakeAuthNotifier.fakeAdmin, height: 800);
      int built() =>
          find.byType(DuesMemberRow, skipOffstage: false).evaluate().length;
      expect(built(), lessThan(20));
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('부원050'), 300, scrollable: list);
      expect(built(), lessThan(25));
      await t.pumpAndSettle();
      final at = t.getTopLeft(find.text('부원050')).dy;
      await tap(t, find.text('부원050'));
      expect(t.getTopLeft(find.text('부원050')).dy, at, reason: '줄이 튀지 않는다');
      expect(pillOn('부원050'), isTrue);
      await t.scrollUntilVisible(find.text('부원100'), 300, scrollable: list);
      expect(built(), lessThan(25));
      expect(t.takeException(), isNull);
    });

    testWidgets('새로고침이 실패하면 보이던 목록을 두고 알린다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(t, r, check());
      r.detailErrors.add(timeout);
      await t.fling(find.text('12월 회비'), const Offset(0, 1400), 3000);
      await t.pumpAndSettle();
      expect(find.text(M.refreshFailed), findsOneWidget);
      expect(find.byType(DuesMemberRow), findsNWidgets(8));
    });
  });

  group('독촉', () {
    bool enabled(WidgetTester t, int unpaid) =>
        t.widget<SmashButton>(button(M.remindLabel(unpaid))).onPressed != null;

    testWidgets('확인해야 보내고, 보낸 뒤에는 이유와 함께 잠긴다', (t) async {
      final r = FakeDuesAdminRemote(checked: 45);
      await open(t, r, check());
      await tap(t, button(M.remindLabel(3)));
      expect(
        find.text('미납 3명에게 알림을 보내요. 1차로 체크된 부원에게는 가지 않아요. 하루에 한 번만 보낼 수 있어요.'),
        findsOneWidget,
      );
      await tap(t, button(M.remindCancel));
      expect(r.count('remind'), 0);
      await tap(t, button(M.remindLabel(3)));
      await tap(t, button(M.remindConfirm));
      expect(r.calls.last, 'remind 2 1');
      expect(find.text('알림을 보냈어요.'), findsOneWidget);
      expect(find.text(M.remindSentToday), findsOneWidget);
      expect(enabled(t, 3), isFalse);
    });

    testWidgets('오늘 이미 보냈으면(409) 그렇게 알리고 잠근다', (t) async {
      final r = FakeDuesAdminRemote()..reminded.add((2, 1));
      await open(t, r, check());
      await tap(t, button(M.remindLabel(8)));
      await tap(t, button(M.remindConfirm));
      expect(find.text(M.remindSentToday), findsNWidgets(2));
      expect(enabled(t, 8), isFalse);
    });

    testWidgets('결과를 모르면 시트에 남고 다시 보내는 단추가 없다', (t) async {
      final r = FakeDuesAdminRemote(remindErrors: [timeout]);
      await open(t, r, check());
      await tap(t, button(M.remindLabel(8)));
      await tap(t, button(M.remindConfirm));
      expect(
        find.text(M.remindError(DuesErrorKind.unknownOutcome)),
        findsOneWidget,
      );
      expect(button(M.remindConfirm), findsNothing);
      expect(r.count('remind'), 1);
    });

    testWidgets('미납이 없거나 납부 시작 전이면 이유와 함께 잠긴다', (t) async {
      await open(t, FakeDuesAdminRemote(checked: 80), check());
      expect(find.text(M.remindNoUnpaid), findsOneWidget);
      expect(enabled(t, 0), isFalse);
      await t.pumpWidget(const SizedBox());
      await open(t, FakeDuesAdminRemote(), check(round: 3));
      expect(find.text(M.remindNotStarted), findsOneWidget);
      expect(
        find.text('2027년 3월 2일부터 걷어요. 그 전에는 부원에게 보이지 않아요.'),
        findsOneWidget,
      );
      expect(enabled(t, 8), isFalse);
    });
  });

  group('회차 상세의 조별 현황', () {
    testWidgets('전체 예상 회비가 가장 크고, 조마다 인원과 금액이 보이고, 누르면 그 조로 간다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(checked: 45),
        const DuesRoundPage(roundId: 2),
      );
      double size(Finder f) => t.widget<Text>(f).style!.fontSize!;
      final total = size(find.text('1,040,000원'));
      for (final e in find.byWidgetPredicate((w) => w is Text).evaluate()) {
        final text = e.widget as Text;
        if (text.data == '1,040,000원') continue;
        expect(text.style?.fontSize ?? 0, lessThan(total), reason: text.data);
      }
      expect(find.text(M.checkedTotal(45, 585000)), findsOneWidget);
      expect(find.text('5/8명'), findsNWidgets(5));
      expect(find.text('65,000원 / 104,000원'), findsNWidgets(5));
      expect(find.text('활동 진행 중'), findsOneWidget);
      expect(find.text('걷는 중'), findsOneWidget);
      await tap(
        t,
        find.bySemanticsLabel('수 3-5시, 8명 중 4명 체크, 예상 104,000원 중 52,000원'),
      );
      expect(chosen(t), '수 3-5시');
    });

    testWidgets('납부 확인하기는 조를 정하지 않고 연다 (내 조)', (t) async {
      await open(t, FakeDuesAdminRemote(), const DuesRoundPage(roundId: 2));
      await tap(t, button(M.openCheck));
      expect(chosen(t), '월 1-3시');
    });
  });

  group('확인 시트의 알림 안내', () {
    Future<void> confirm(
      WidgetTester t, {
      DateTime? payStart,
      DuesRound? original,
    }) => open(
      t,
      FakeDuesAdminRemote(),
      DuesRoundFormPage(
        today: fakeDuesToday,
        original: original,
        preset: DuesFormPreset(
          step: 2,
          start: original == null ? DateTime(2027, 4, 1) : null,
          end: original == null ? DateTime(2027, 4, 30) : null,
          due: original == null ? DateTime(2027, 4, 9) : null,
          payStart: payStart,
          openConfirm: true,
        ),
      ),
    );
    final later = M.laterPush(DateTime(2027, 4, 1), fakeDuesToday);

    testWidgets('만들기: 오늘이면 바로, 미래면 그날 오전 9시', (t) async {
      await confirm(t);
      expect(find.text('만들면 바로 부원에게 알림이 가요.'), findsOneWidget);
      expect(find.text(later), findsNothing);
      await t.pumpWidget(const SizedBox());
      await confirm(t, payStart: DateTime(2027, 4, 1));
      expect(
        find.text('2027년 4월 1일부터 부원에게 보이고, 오전 9시에 알림이 가요.'),
        findsOneWidget,
      );
      expect(find.text(M.createPush), findsNothing);
    });

    testWidgets('수정: 시작일을 오늘로 바꾸면 바로 간다고 알리고, 이미 시작됐으면 가지 않는다', (t) async {
      await confirm(t, original: fakeDuesRounds()[0], payStart: fakeDuesToday);
      expect(find.text(M.savePush), findsOneWidget);
      expect(find.text(M.saveNoPush), findsNothing);
      await t.pumpWidget(const SizedBox());
      await confirm(t, original: fakeDuesRounds()[0]);
      expect(
        find.text(M.laterPush(DateTime(2027, 3, 2), fakeDuesToday)),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
      await confirm(t, original: fakeDuesRounds()[1]);
      expect(find.text(M.saveNoPush), findsOneWidget);
      expect(find.text(M.payStartLocked), findsOneWidget);
    });
  });

  group('임원 홈 카드', () {
    const card = Scaffold(body: HomeNextRoundCard());
    FakeDuesAdminRemote ending() => FakeDuesAdminRemote(
      rounds: fakeDuesRounds().sublist(1),
      today: DateTime(2026, 12, 24),
    );

    testWidgets('임원에게 보이고 누르면 회차 만들기로 간다', (t) async {
      await open(t, ending(), card);
      expect(
        find.text('12월 회비 활동 기간이 12월 31일에 끝나요. 눌러서 회차를 만들어 주세요.'),
        findsOneWidget,
      );
      await tap(t, find.text(M.nextRoundTitle));
      expect(find.byType(DuesRoundFormPage), findsOneWidget);
    });

    testWidgets('부원에게는 보이지 않고 서버도 부르지 않는다', (t) async {
      final r = ending();
      await open(t, r, card, user: galleryMemberWithGroup);
      expect(find.text(M.nextRoundTitle), findsNothing);
      expect(r.calls, isEmpty);
    });

    testWidgets('회차나 학기를 받지 못하면 카드만 없다', (t) async {
      final r = ending()..fetchErrors.add(timeout);
      await open(t, r, card);
      expect(find.text(M.nextRoundTitle), findsNothing);
      await t.pumpWidget(const SizedBox());
      await open(
        t,
        ending(),
        card,
        semesters: FakeSemesterAdminRemote(fetchErrors: [timeout]),
      );
      expect(find.text(M.nextRoundTitle), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
