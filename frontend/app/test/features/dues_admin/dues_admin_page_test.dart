import 'package:app/core/design/smash_theme.dart';
import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/core/storage/dues_filter_storage.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_free_period.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_accounts_page.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_page.dart';
import 'package:app/features/dues_admin/dues_admin_remote.dart';
import 'package:app/features/dues_admin/dues_round_form.dart';
import 'package:app/features/dues_admin/dues_round_form_page.dart';
import 'package:app/features/dues_admin/dues_round_page.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/free_period_admin/free_period_models.dart';
import 'package:app/features/free_period_admin/free_period_page.dart';
import 'package:app/features/free_period_admin/free_period_remote.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/semester_admin/semester_admin_models.dart';
import 'package:app/features/semester_admin/semester_admin_page.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';
import 'dues_admin_models_test.dart' show http;
import 'dues_admin_provider_test.dart' show timeout;

typedef M = DuesAdminMessages;
DateTime d(int y, int m, int day) => DateTime(y, m, day);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  /// 첫 화면을 바닥에 두고 (있으면) [push]를 그 위에 쌓는다
  Future<void> open(
    WidgetTester t,
    FakeDuesAdminRemote remote, {
    Widget? push,
    int? myGroupId,
    List<AdminSemester>? semesters,
  }) async {
    t.view.physicalSize = const Size(402, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          duesAdminRemoteProvider.overrideWithValue(remote),
          semesterAdminRemoteProvider.overrideWithValue(
            FakeSemesterAdminRemote(semesters: semesters),
          ),
          freePeriodRemoteProvider.overrideWithValue(FakeFreePeriodRemote()),
          duesFilterStorageProvider.overrideWithValue(FakeDuesFilterStorage()),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: UserInfo(
                  id: 1,
                  name: '가나다',
                  role: 'ADMIN',
                  studentNo: '00000000',
                  groupId: myGroupId,
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp(
          navigatorKey: nav,
          theme: SmashTheme.light(),
          home: const DuesAdminPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    if (push != null) {
      unawaited(
        nav.currentState!.push<void>(MaterialPageRoute(builder: (_) => push)),
      );
      await t.pumpAndSettle();
    }
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(button(label).last);
    await t.pumpAndSettle();
  }

  bool enabled(WidgetTester t, String label) =>
      t.widget<SmashButton>(button(label).last).onPressed != null;

  Widget create({
    int step = 0,
    DateTime? start,
    DateTime? end,
    Map<DuesDay, int> overrides = const {},
  }) => DuesRoundFormPage(
    today: fakeDuesToday,
    preset: DuesFormPreset(
      step: step,
      start: start ?? d(2027, 4, 1),
      end: end ?? d(2027, 4, 30),
      due: d(2027, 4, 9),
      overrides: overrides,
    ),
  );

  group('첫 화면', () {
    testWidgets('세 구역이 서버의 오늘로 나뉘고, 누르면 상세가 열린다', (t) async {
      await open(t, FakeDuesAdminRemote());
      double y(String s) => t.getTopLeft(find.text(s)).dy;
      expect(y('진행 중') < y('12월 회비'), isTrue);
      expect(y('12월 회비') < y('예정'), isTrue);
      expect(y('예정') < y('3월 회비'), isTrue);
      expect(y('3월 회비') < y('지난 회차'), isTrue);
      expect(y('지난 회차') < y('11월 회비'), isTrue);
      expect(find.text(M.missingAccounts(0)), findsNothing);
      await t.tap(
        find.bySemanticsLabel(
          '12월 회비, 걷는 중, 활동 기간 12월 1일 (화)부터 12월 31일 (목)까지, 납부 기간 12월 1일 (화)부터 12월 28일 (월)까지',
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(DuesRoundPage), findsOneWidget);
    });

    testWidgets('서버의 오늘이 바뀌면 구역도 바뀐다 (앱 시계가 아니다)', (t) async {
      await open(t, FakeDuesAdminRemote(today: d(2028, 1, 1)));
      expect(find.text('지난 회차'), findsOneWidget);
      expect(find.text('진행 중'), findsNothing);
      expect(find.text('예정'), findsNothing);
    });

    testWidgets('계좌가 없는 조를 알리고 조 계좌로 보낸다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 7)),
      );
      expect(find.text('계좌를 등록하지 않은 조가 3개 있어요.'), findsOneWidget);
      await tap(t, M.openAccounts);
      expect(find.byType(DuesAccountsPage), findsOneWidget);
    });

    testWidgets('실패하면 다시 시도할 수 있고, 계좌만 실패하면 회차는 그대로 보인다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(
          fetchErrors: [timeout],
          accountFetchErrors: [timeout],
        ),
      );
      expect(find.text(M.loadFailedTitle), findsOneWidget);
      expect(button(M.createLabel), findsNothing);
      await tap(t, M.retry);
      expect(find.text('12월 회비'), findsOneWidget);
      expect(find.textContaining('등록하지 않은 조'), findsNothing);
    });

    testWidgets('당겨서 새로고침하면 회차와 계좌를 다시 받는다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(t, r);
      await t.fling(find.text('12월 회비'), const Offset(0, 1200), 2000);
      await t.pumpAndSettle();
      expect(r.count('rounds'), 2);
      expect(r.count('accounts'), 2);
    });
  });

  group('만들기', () {
    testWidgets('빈 칸으로 다음을 누르면 이유를 보이고 넘어가지 않는다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(),
        push: DuesRoundFormPage(today: fakeDuesToday),
      );
      await tap(t, M.nextLabel);
      expect(find.text(M.dateRequired), findsNWidgets(3));
      expect(find.text(M.nameRequired), findsOneWidget);
      expect(find.text(M.freeQuestion), findsNothing);
    });

    testWidgets('겹치면 겹치는 회차를 보이고 다음이 막힌다', (t) async {
      await open(t, FakeDuesAdminRemote(), push: create(start: d(2027, 3, 29)));
      expect(find.text(M.overlapTitle), findsOneWidget);
      expect(find.textContaining('3월 회비 ('), findsOneWidget);
      expect(enabled(t, M.nextLabel), isFalse);
    });

    testWidgets('마지막 단계에서도 겹치면 만들 수 없다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(),
        push: create(step: 2, start: d(2027, 3, 29)),
      );
      expect(enabled(t, M.createLabel), isFalse);
    });

    testWidgets('빠진 활동일은 날짜와 함께 알리고 막지 않는다', (t) async {
      await open(t, FakeDuesAdminRemote(), push: create(start: d(2027, 4, 5)));
      expect(find.text(M.gapTitle), findsOneWidget);
      expect(
        find.textContaining(periodDateText(d(2027, 4, 2), fakeDuesToday)),
        findsOneWidget,
      );
      expect(enabled(t, M.nextLabel), isTrue);
    });

    testWidgets('학기 밖이면 막고 학기 일정으로 보낸다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(),
        push: create(start: d(2027, 6, 1), end: d(2027, 6, 30)),
      );
      expect(find.text(M.outsideTitle), findsOneWidget);
      expect(enabled(t, M.nextLabel), isFalse);
      await tap(t, M.openSemesters);
      expect(find.byType(SemesterAdminPage), findsOneWidget);
    });

    testWidgets('학기가 하나도 없으면 알리고 막지 않는다 (서버와 같다)', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(semesters: const []),
        semesters: const [],
        push: create(),
      );
      expect(find.text(M.noSemesterTitle), findsOneWidget);
      expect(enabled(t, M.nextLabel), isTrue);
    });

    testWidgets('자유활동을 고치고 돌아오면 입력값은 그대로이고 목록과 횟수를 새로 받는다', (t) async {
      final r = FakeDuesAdminRemote(freePeriods: const []);
      await open(t, r, push: create(step: 1));
      expect(find.text(M.freeEmpty), findsOneWidget);
      final before = r.count('preview');
      await tap(t, M.openFreePeriods);
      expect(find.byType(FreePeriodAdminPage), findsOneWidget);
      r.freePeriods = FakeDuesAdminRemote().freePeriods;
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await t.pumpAndSettle();
      expect(r.count('preview'), before + 1);
      expect(find.text(M.freeEmpty), findsNothing);
      await tap(t, M.freeConfirm);
      expect(find.text('3회'), findsNWidgets(3));
      await tap(t, M.prevLabel);
      await tap(t, M.prevLabel);
      expect(find.text('4월 회비'), findsOneWidget);
    });

    testWidgets('금액을 직접 고치면 표시와 되돌리기가 생기고, 요금이 바뀌면 지웠다고 알린다', (t) async {
      await open(t, FakeDuesAdminRemote(), push: create(step: 2));
      await t.tap(find.bySemanticsLabel('수요일 금액 고치기'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '10000');
      await t.pump();
      await tap(t, M.amountApply);
      expect(find.text(M.customBadge), findsOneWidget);
      expect(find.text('10,000원'), findsOneWidget);
      expect(find.text(M.computed(11000)), findsOneWidget);
      await tap(t, M.revertAmount);
      expect(find.text(M.customBadge), findsNothing);

      await t.tap(find.bySemanticsLabel('수요일 금액 고치기'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '10000');
      await t.pump();
      await tap(t, M.amountApply);
      await t.enterText(find.byType(TextField).first, '6000');
      await t.pump(DuesRoundForm.debounce);
      await t.pumpAndSettle();
      expect(find.text(M.overridesCleared), findsOneWidget);
      expect(find.text(M.customBadge), findsNothing);
      expect(find.text('12,000원'), findsNWidgets(3));
    });

    testWidgets('날짜를 펼치면 활동일과 자유활동이라 뺀 날이 보인다', (t) async {
      await open(t, FakeDuesAdminRemote(), push: create(step: 2));
      expect(
        find.text(periodDateText(d(2027, 4, 5), fakeDuesToday)),
        findsNothing,
      );
      final edit = t.getRect(find.bySemanticsLabel('월요일 금액 고치기'));
      final dates = t.getRect(find.bySemanticsLabel('월요일 날짜 보기'));
      expect(dates.left - edit.right, 8, reason: '글자 단추 사이 간격');
      await t.tap(find.bySemanticsLabel('월요일 날짜 보기'));
      await t.pumpAndSettle();
      expect(
        find.text(periodDateText(d(2027, 4, 5), fakeDuesToday)),
        findsOneWidget,
      );
      expect(find.text(M.freeDatesLabel), findsOneWidget);
      expect(
        find.text(periodDateText(d(2027, 4, 19), fakeDuesToday)),
        findsOneWidget,
      );
    });

    testWidgets('확인 시트가 내용과 알림을 다시 보이고, 확인해야 한 번만 보낸다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(
        t,
        r,
        push: create(step: 2, overrides: const {DuesDay.wed: 10000}),
      );
      await tap(t, M.createLabel);
      expect(r.count('create'), 0);
      expect(find.text(M.confirmCreateTitle), findsOneWidget);
      expect(find.text(M.createPush), findsOneWidget);
      final sheet = find.byType(SmashSheetFrame);
      for (final text in ['4월 회비', '10,000원', M.customBadge]) {
        expect(
          find.descendant(of: sheet, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      r.writeGate = Completer();
      await t.tap(button(M.createSubmit).last);
      await t.pump();
      await t.tap(
        find.descendant(of: sheet, matching: find.byType(SmashButton)).first,
        warnIfMissed: false,
      );
      await t.pump();
      r.writeGate!.complete();
      await t.pumpAndSettle();
      expect(r.count('create'), 1);
      expect(r.drafts.single.amounts, {DuesDay.wed: 10000});
      expect(find.text(M.created), findsOneWidget);
      expect(find.byType(DuesRoundFormPage), findsNothing);
      expect(find.text('4월 회비'), findsOneWidget);
    });

    testWidgets('만들어졌는지 모르면 시트에 남고 다시 보내는 단추가 없다', (t) async {
      final r = FakeDuesAdminRemote(writeErrors: [timeout]);
      await open(t, r, push: create(step: 2));
      await tap(t, M.createLabel);
      r.fetchErrors.add(timeout);
      await tap(t, M.createSubmit);
      expect(
        find.text(M.forError(DuesErrorKind.unknownOutcome, DuesOp.create)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button(M.createSubmit),
        ),
        findsNothing,
      );
      expect(r.count('create'), 1);
    });

    testWidgets('입력 중 나가려면 확인을 받는다', (t) async {
      await open(t, FakeDuesAdminRemote(), push: create());
      await t.tap(find.bySemanticsLabel('뒤로').last);
      await t.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      expect(find.byType(DuesRoundFormPage), findsOneWidget);
    });
  });

  group('상세, 수정, 삭제', () {
    testWidgets('예정 회차는 지울 수 있고, 확인해야 지운다. 납부 표시가 있으면 알린다', (t) async {
      final r = FakeDuesAdminRemote(checked: 12);
      await open(t, r, push: const DuesRoundPage(roundId: 3));
      await tap(t, M.deleteLabel);
      expect(r.count('delete'), 0);
      expect(find.text(M.deletePayments(12)), findsOneWidget);
      await tap(t, M.deleteCancel);
      expect(r.count('delete'), 0);
      await tap(t, M.deleteLabel);
      await tap(t, M.deleteConfirm);
      expect(r.count('delete'), 1);
      expect(find.byType(DuesRoundPage), findsNothing);
      expect(find.text('3월 회비'), findsNothing);
      expect(find.text(M.deleted), findsOneWidget);
    });

    testWidgets('진행 중과 지난 회차에는 삭제가 없고 이유가 보인다', (t) async {
      for (final id in [2, 1]) {
        await open(
          t,
          FakeDuesAdminRemote(),
          push: DuesRoundPage(key: ValueKey(id), roundId: id),
        );
        expect(button(M.deleteLabel), findsNothing);
        expect(find.text(M.startedNoDelete), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('지우려는 사이 시작했으면 알리고 최신 상태로 다시 보인다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(t, r, push: const DuesRoundPage(roundId: 3));
      await tap(t, M.deleteLabel);
      r
        ..today = d(2027, 3, 2)
        ..writeErrors.add(http(400, 'INVALID_INPUT'));
      await tap(t, M.deleteConfirm);
      expect(
        find.text(M.forError(DuesErrorKind.started, DuesOp.delete)),
        findsOneWidget,
      );
      expect(button(M.deleteLabel), findsNothing);
      expect(find.text(M.startedNoDelete), findsOneWidget);
    });

    testWidgets('진행 중 회차 수정: 기간 칸이 잠기고, 고친 금액과 원래 기간을 보낸다', (t) async {
      final r = FakeDuesAdminRemote();
      await open(t, r, push: const DuesRoundPage(roundId: 2));
      await tap(t, M.editLabel);
      expect(find.text(M.periodLocked), findsOneWidget);
      final fields = {
        for (final f in t.widgetList<SmashDateField>(
          find.byType(SmashDateField),
        ))
          f.label: f.enabled,
      };
      expect(fields, {
        M.startLabel: false,
        M.endLabel: false,
        M.payStartLabel: false,
        M.dueLabel: true,
      });
      expect(find.text(M.baseFeeLabel), findsNothing);
      await t.tap(find.bySemanticsLabel('월요일 금액 고치기'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '9000');
      await t.pump();
      await tap(t, M.amountApply);
      await tap(t, M.saveLabel);
      expect(r.count('update'), 0);
      expect(find.text(M.saveNoPush), findsOneWidget);
      expect(find.text(M.createPush), findsNothing);
      await tap(t, M.saveLabel);
      final draft = r.drafts.single;
      expect(draft.start, d(2026, 12, 1));
      expect(draft.end, d(2026, 12, 31));
      expect(draft.amounts[DuesDay.mon], 9000);
      expect(find.byType(DuesRoundPage), findsOneWidget);
      expect(find.text('9,000원'), findsOneWidget, reason: '상세를 다시 받았다');
    });

    testWidgets('없어진 회차는 알리고 목록으로 보낸다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(detailErrors: [http(404, 'RESOURCE_NOT_FOUND')]),
        push: const DuesRoundPage(roundId: 3),
      );
      expect(find.text(M.detailGoneTitle), findsOneWidget);
      await tap(t, M.backToList);
      expect(find.byType(DuesRoundPage), findsNothing);
    });
  });

  group('조 계좌', () {
    testWidgets('내 조가 맨 위이고, 모르면 요일 순서다', (t) async {
      await open(
        t,
        FakeDuesAdminRemote(),
        push: const DuesAccountsPage(),
        myGroupId: 6,
      );
      expect(find.text(M.accountsIntro), findsOneWidget);
      expect(find.text(M.myGroup), findsOneWidget);
      expect(
        t.getTopLeft(find.text('수 3-5시')).dy,
        lessThan(t.getTopLeft(find.text('월 1-3시')).dy),
      );
    });

    testWidgets('잘못된 값은 막고, 한 번 더 보인 뒤에만 저장한다', (t) async {
      final r = FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 0));
      await open(t, r, push: const DuesAccountsPage());
      await t.tap(find.bySemanticsLabel(RegExp('^월요일 1-3시')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '000-00');
      await tap(t, M.accountReview);
      expect(find.text(M.bankRequired), findsOneWidget);
      expect(find.text(M.numberInvalid), findsOneWidget);
      expect(find.text(M.holderRequired), findsOneWidget);

      await t.tap(find.bySemanticsLabel(RegExp('^은행, ')));
      await t.pumpAndSettle();
      await t.tap(find.text('신한은행'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, fakeDuesNumber);
      await t.enterText(find.byType(TextField).last, ' $fakeDuesHolder ');
      await tap(t, M.accountReview);
      expect(r.savedAccounts, isEmpty);
      expect(find.text(M.accountReviewTitle), findsOneWidget);
      final sheet = find.byType(SmashSheetFrame);
      expect(
        find.descendant(of: sheet, matching: find.text('신한은행')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.bySemanticsLabel(RegExp(fakeDuesNumber)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text(fakeDuesHolder)),
        findsOneWidget,
      );
      await tap(t, M.accountSubmit);
      expect(r.savedAccounts.single.toBody(), {
        'bankName': '신한은행',
        'accountNumber': fakeDuesNumber,
        'accountHolder': fakeDuesHolder,
      });
      expect(r.count('account 1'), 1);
      expect(find.text(M.accountSaved), findsOneWidget);
    });

    testWidgets('목록에 없는 은행은 그대로 보이고, 고칠 때 다시 고르게 한다', (t) async {
      final r = FakeDuesAdminRemote(
        accounts: fakeDuesAccounts(registered: 1, bank: '없는 은행'),
      );
      await open(t, r, push: const DuesAccountsPage());
      expect(find.text('없는 은행'), findsOneWidget);
      expect(find.text(M.unknownBank), findsOneWidget);
      await t.tap(find.bySemanticsLabel(RegExp('^월요일 1-3시')));
      await t.pumpAndSettle();
      expect(find.text(M.bankAgain('없는 은행')), findsOneWidget);
      await tap(t, M.accountReview);
      expect(find.text(M.bankRequired), findsOneWidget);
      expect(find.text(M.accountReviewTitle), findsNothing);
    });

    testWidgets('저장 실패는 시트에 남고 서버 문구를 보이지 않는다', (t) async {
      final r = FakeDuesAdminRemote(writeErrors: [http(400, 'INVALID_INPUT')]);
      await open(t, r, push: const DuesAccountsPage());
      await t.tap(find.bySemanticsLabel(RegExp('^월요일 1-3시')));
      await t.pumpAndSettle();
      await tap(t, M.accountReview);
      await tap(t, M.accountSubmit);
      expect(find.text(M.accountError(DuesErrorKind.invalid)), findsOneWidget);
      expect(find.textContaining('서버 문구'), findsNothing);
    });
  });
}
