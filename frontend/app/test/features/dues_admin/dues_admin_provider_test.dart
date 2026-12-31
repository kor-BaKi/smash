import 'dart:async';

import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/dues_admin/dues_round_form.dart';
import 'package:app/features/free_period_admin/free_period_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dues_admin_models_test.dart' show http;

DateTime d(int y, int m, int day) => DateTime(y, m, day);

final timeout = DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.receiveTimeout,
);

final april = DuesRoundDraft(
  name: '4월 회비',
  start: d(2027, 4, 1),
  end: d(2027, 4, 30),
  due: d(2027, 4, 9),
  baseFee: 5000,
  perSessionFee: 2000,
);

DuesPreview fakePreview(int amount) => DuesPreview(
  days: [DuesPreviewDay(day: DuesDay.mon, sessionCount: 1, amount: amount)],
);

void main() {
  Future<(DuesAdminNotifier, FakeDuesAdminRemote)> ready(
    FakeDuesAdminRemote remote,
  ) async {
    final n = DuesAdminNotifier(remote);
    addTearDown(n.dispose);
    await n.load();
    return (n, remote);
  }

  group('목록과 쓰기', () {
    test('서버의 오늘을 모르면 앱 시계를 쓰지 않고 실패로 본다', () async {
      final (n, _) = await ready(FakeDuesAdminRemote(noDateHeader: true));
      expect(n.state.phase, DuesPhase.failed);
    });

    test('새로고침이 실패하면 보이던 목록을 둔다', () async {
      final (n, r) = await ready(FakeDuesAdminRemote());
      r.fetchErrors.add(timeout);
      await n.refresh();
      expect(n.state.phase, DuesPhase.ready);
      expect(n.state.rounds.length, 3);
    });

    test('만드는 중에 또 불러도 요청은 한 번이고 결과는 같다', () async {
      final (n, r) = await ready(FakeDuesAdminRemote());
      r.writeGate = Completer();
      final a = n.create(april);
      final b = n.create(april);
      r.writeGate!.complete();
      expect((await a).ok, isTrue);
      expect((await b).ok, isTrue);
      expect(r.count('create'), 1);
    });

    test('시간 초과인데 목록에 같은 기간이 있으면 만들어진 것이다 (다시 보내지 않는다)', () async {
      final (n, r) = await ready(
        FakeDuesAdminRemote(writeErrors: [timeout], applyOnError: true),
      );
      expect((await n.create(april)).ok, isTrue);
      expect(r.count('create'), 1);
      expect(r.count('rounds'), 2);
    });

    test('시간 초과이고 목록에 없으면 실패이고 다시 보내지 않는다', () async {
      final (n, r) = await ready(FakeDuesAdminRemote(writeErrors: [timeout]));
      expect((await n.create(april)).error, DuesErrorKind.failed);
      expect(r.count('create'), 1);
    });

    test('목록까지 못 받으면 모름이고, 다시 만들 때 겹친다고 하면 이미 만들어진 것이다', () async {
      final (n, r) = await ready(
        FakeDuesAdminRemote(writeErrors: [timeout], applyOnError: true),
      );
      r.fetchErrors.add(timeout);
      expect((await n.create(april)).error, DuesErrorKind.unknownOutcome);
      r.applyOnError = false;
      r.writeErrors.add(http(409, 'OVERLAPPING_PERIOD'));
      expect((await n.create(april)).ok, isTrue);
    });

    test('처음부터 겹친다는 응답은 실패다', () async {
      final (n, _) = await ready(
        FakeDuesAdminRemote(writeErrors: [http(409, 'OVERLAPPING_PERIOD')]),
      );
      expect((await n.create(april)).error, DuesErrorKind.overlap);
    });

    test('삭제가 거절됐고 그 사이 시작했으면 이유가 "시작됨"이다', () async {
      final (n, r) = await ready(FakeDuesAdminRemote());
      r
        ..today = d(2027, 3, 2)
        ..writeErrors.add(http(400, 'INVALID_INPUT'));
      expect((await n.delete(3)).error, DuesErrorKind.started);
      expect(n.state.today, d(2027, 3, 2));
    });

    test('수정 시간 초과: 저장된 값이 같으면 성공, 다르면 실패', () async {
      final draft = DuesRoundDraft(
        name: '새 이름',
        start: d(2027, 3, 2),
        end: d(2027, 3, 31),
        due: d(2027, 3, 10),
        baseFee: 5000,
        perSessionFee: 2000,
        amounts: const {DuesDay.mon: 9000},
      );
      final (n, _) = await ready(
        FakeDuesAdminRemote(
          writeErrors: [timeout, timeout],
          applyOnError: true,
        ),
      );
      expect((await n.update(3, draft)).ok, isTrue);
      final (m, _) = await ready(FakeDuesAdminRemote(writeErrors: [timeout]));
      expect((await m.update(3, draft)).error, DuesErrorKind.failed);
    });

    test('계좌: 시간 초과 뒤 목록의 값이 같으면 저장된 것이다', () async {
      const input = DuesAccountInput(
        bankName: '신한은행',
        accountNumber: fakeDuesNumber,
        accountHolder: fakeDuesHolder,
      );
      for (final applied in [true, false]) {
        final r = FakeDuesAdminRemote(
          writeErrors: [timeout],
          applyOnError: applied,
        );
        final n = DuesAccountsNotifier(r);
        await n.load();
        expect((await n.save(1, input)).ok, applied);
        expect(r.count('account 1'), 1);
        n.dispose();
      }
    });
  });

  group('입력값과 미리보기', () {
    DuesRoundForm form(FakeDuesAdminRemote r, {DuesRound? original}) =>
        DuesRoundForm(remote: r, today: fakeDuesToday, original: original);

    Future<void> fill(WidgetTester t, DuesRoundForm f) async {
      f
        ..setStart(april.start)
        ..setEnd(april.end)
        ..setDue(april.due);
      await t.pump(DuesRoundForm.debounce);
    }

    testWidgets('이름은 시작일의 달로 채우고, 직접 고친 뒤에는 바꾸지 않는다', (t) async {
      final f = form(FakeDuesAdminRemote());
      f.setStart(d(2027, 4, 1));
      expect(f.name.text, '4월 회비');
      f.setStart(d(2027, 5, 3));
      expect(f.name.text, '5월 회비');
      f.name.text = '봄 회비';
      f.setStart(d(2027, 4, 1));
      expect(f.name.text, '봄 회비');
      f.dispose();
    });

    testWidgets('요금 입력이 멈춘 뒤에만 한 번 받는다', (t) async {
      final r = FakeDuesAdminRemote();
      final f = form(r);
      await fill(t, f);
      expect(r.count('preview'), 1);
      for (final v in ['1', '10', '100', '1,000']) {
        f.per.text = v;
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(r.count('preview'), 1);
      await t.pump(DuesRoundForm.debounce);
      expect(r.count('preview'), 2);
      expect(r.calls.last, 'preview 5000 1000');
      f.dispose();
    });

    testWidgets('늦게 온 옛 응답은 새 값을 덮지 않는다', (t) async {
      final r = FakeDuesAdminRemote();
      final waiting = <int, Completer<DuesPreview>>{};
      r.onPreview = (base, _) => (waiting[base] = Completer()).future;
      final f = form(r);
      await fill(t, f);
      f.base.text = '7,000';
      await t.pump(DuesRoundForm.debounce);
      waiting[7000]!.complete(fakePreview(7000));
      await t.pump();
      waiting[5000]!.complete(fakePreview(5000));
      await t.pump();
      expect(f.amountOf(DuesDay.mon), 7000);
      f.dispose();
    });

    testWidgets('요금이 바뀐 뒤 아직 받기 전에 온 옛 응답도 버린다', (t) async {
      final r = FakeDuesAdminRemote();
      final first = Completer<DuesPreview>();
      r.onPreview = (_, _) => first.future;
      final f = form(r);
      await fill(t, f);
      f.base.text = '7,000';
      first.complete(fakePreview(5000));
      await t.pump();
      expect(f.preview, isNull);
      f.dispose();
    });

    testWidgets('만들기는 직접 고친 요일만 보내고, 기간이나 요금이 바뀌면 지우고 알린다', (t) async {
      final f = form(FakeDuesAdminRemote());
      await fill(t, f);
      f.setOverride(DuesDay.wed, 10000);
      expect(f.draft().amounts, {DuesDay.wed: 10000});
      expect(f.cleared, isFalse);

      f.setEnd(d(2027, 4, 29));
      expect(f.overrides, isEmpty);
      expect(f.cleared, isTrue);
      await t.pump(DuesRoundForm.debounce);
      expect(f.draft().amounts, isEmpty);

      f.setOverride(DuesDay.wed, 10000);
      f.base.text = '6,000';
      expect(f.overrides, isEmpty);
      expect(f.cleared, isTrue);
      await t.pump(DuesRoundForm.debounce);
      // 계산 금액과 같은 값을 넣으면 직접 고친 것이 아니다
      f.setOverride(DuesDay.mon, f.computedOf(DuesDay.mon)!);
      expect(f.overrides, isEmpty);
      f.dispose();
    });

    testWidgets('자유활동을 고치고 돌아오면 입력과 직접 고친 금액은 그대로이고 횟수만 새로 받는다', (t) async {
      final r = FakeDuesAdminRemote();
      final f = form(r);
      await fill(t, f);
      f.setOverride(DuesDay.wed, 10000);
      final before = f.computedOf(DuesDay.mon)!;
      r.freePeriods = [];
      await f.recount();
      expect(f.computedOf(DuesDay.mon), before + 2000);
      expect(f.overrides, {DuesDay.wed: 10000});
      expect(f.name.text, '4월 회비');
      f.dispose();
    });

    testWidgets('겹치면 막고, 고치는 회차 자신은 겹친 것이 아니다', (t) async {
      final f = form(FakeDuesAdminRemote());
      f
        ..setStart(d(2027, 3, 29))
        ..setEnd(d(2027, 4, 30))
        ..setDue(d(2027, 4, 9));
      await t.pump(DuesRoundForm.debounce);
      expect(f.blocked, isTrue);
      expect(f.readyToSave, isFalse);
      f.dispose();

      final e = form(FakeDuesAdminRemote(), original: fakeDuesRounds()[0]);
      await e.recount();
      expect(e.overlapping, isEmpty);
      expect(e.blocked, isFalse);
      e.dispose();
    });

    testWidgets('학기 밖이면 막고, 학기가 0개이거나 모르면 막지 않는다', (t) async {
      final f = form(FakeDuesAdminRemote());
      f
        ..setStart(d(2027, 6, 1))
        ..setEnd(d(2027, 6, 30));
      await t.pump(DuesRoundForm.debounce);
      expect(f.blocked, isFalse);
      f.setSemesters(fakeSemesters());
      expect(f.blocked, isTrue);
      f.setSemesters(const []);
      expect(f.blocked, isFalse);
      f.dispose();
    });

    testWidgets('빠진 활동일에서 방학 날짜는 뺀다', (t) async {
      final f = form(
        FakeDuesAdminRemote(
          rounds: [fakeDuesRounds()[1]],
          freePeriods: const <FreePeriod>[],
        ),
      );
      f
        ..setStart(d(2027, 3, 4))
        ..setEnd(d(2027, 3, 31))
        ..setSemesters(fakeSemesters());
      await t.pump(DuesRoundForm.debounce);
      expect(f.preview!.gapWeekdays.length, greaterThan(40));
      expect(f.gapDays, [d(2027, 3, 2), d(2027, 3, 3)]);
      f.dispose();
    });

    testWidgets('예정 회차 수정: 저장된 금액이 계산과 다르면 직접 고친 것이고, 보이는 금액을 모두 보낸다', (
      t,
    ) async {
      // 3월은 월 4회(13,000원), 화수는 5회(15,000원)
      final f = form(
        FakeDuesAdminRemote(freePeriods: const <FreePeriod>[]),
        original: fakeDuesRounds()[0],
      );
      await f.recount();
      expect(f.overrides.keys, [DuesDay.tue, DuesDay.wed]);
      expect(f.dirty, isFalse);
      f.revert(DuesDay.tue);
      expect(f.dirty, isTrue);
      expect(f.draft().amounts, {
        DuesDay.mon: 13000,
        DuesDay.tue: 15000,
        DuesDay.wed: 13000,
        DuesDay.thu: 13000,
        DuesDay.fri: 13000,
      });
      f.dispose();
    });

    testWidgets('시작한 회차: 기간과 요금은 바뀌지 않고, 미리보기를 받지 않고, 금액만 바뀐다', (t) async {
      final r = FakeDuesAdminRemote();
      for (final original in fakeDuesRounds().skip(1)) {
        final f = form(r, original: original);
        f
          ..setStart(d(2027, 4, 1))
          ..setEnd(d(2027, 4, 30));
        await f.recount();
        await t.pump(DuesRoundForm.debounce);
        expect(f.locked, isTrue);
        expect(f.dirty, isFalse);
        f.setOverride(DuesDay.mon, 9000);
        expect(f.readyToSave, isTrue, reason: original.name);
        final draft = f.draft();
        expect(draft.start, original.start);
        expect(draft.end, original.end);
        expect(draft.baseFee, original.baseFee);
        expect(draft.amounts[DuesDay.mon], 9000);
        expect(draft.amounts[DuesDay.tue], 13000);
        f.dispose();
      }
      expect(r.count('preview'), 0);
    });

    testWidgets('지난 기한은 그대로 두면 되고, 다른 지난 날로는 못 바꾼다', (t) async {
      final f = form(FakeDuesAdminRemote(), original: fakeDuesRounds()[2]);
      expect(f.dueError, isNull);
      f.setDue(d(2026, 12, 22));
      expect(f.dueError, DuesAdminMessages.dueInPast);
      f.setDue(fakeDuesToday);
      expect(f.dueError, isNull);
      f.dispose();
    });

    testWidgets('납부 시작일: 기본은 오늘이고, 오늘보다 앞이거나 기한보다 늦으면 막는다', (t) async {
      final f = form(FakeDuesAdminRemote());
      expect(f.payStart, fakeDuesToday);
      expect(f.dirty, isFalse);
      await fill(t, f);
      expect(f.draft().toBody()['payStartDate'], '2026-12-23');
      expect(f.push, DuesPush.now);
      expect(f.fieldsOk, isTrue);

      f.setPayStart(d(2026, 12, 22));
      expect(f.payStartError, DuesAdminMessages.payStartInPast);
      expect(f.fieldsOk, isFalse);
      f.setPayStart(d(2027, 4, 10));
      expect(f.payStartError, DuesAdminMessages.payStartAfterDue);
      expect(f.readyToSave, isFalse);
      f.setPayStart(april.due);
      expect(f.payStartError, isNull, reason: '기한과 같은 날은 된다');
      expect(f.push, DuesPush.later);
      expect(f.draft().toBody()['payStartDate'], '2027-04-09');
      f.dispose();
    });

    testWidgets('납부가 시작된 회차는 납부 시작일이 바뀌지 않고, 시작 전이면 활동이 시작됐어도 바꾼다', (t) async {
      final [_, started, _] = fakeDuesRounds();
      final f = form(FakeDuesAdminRemote(), original: started);
      f.setPayStart(d(2026, 12, 25));
      expect(f.payStart, started.payStart);
      expect(f.push, DuesPush.none);
      expect(f.payStartError, isNull);
      expect(f.draft().payStart, started.payStart);
      f.dispose();

      final e = form(
        FakeDuesAdminRemote(),
        original: DuesRound(
          id: 2,
          name: started.name,
          start: started.start,
          end: started.end,
          payStart: d(2026, 12, 26),
          collectionStarted: false,
          due: started.due,
          baseFee: 5000,
          perSessionFee: 2000,
          amounts: started.amounts,
        ),
      );
      expect(e.locked, isTrue);
      expect(e.push, DuesPush.later);
      e.setPayStart(fakeDuesToday);
      expect(e.push, DuesPush.now);
      expect(e.dirty, isTrue);
      e.dispose();
    });

    testWidgets('납부 시작일이 없는 옛 서버의 회차를 고치면 그 값을 보내지 않는다', (t) async {
      final [_, r, _] = fakeDuesRounds();
      final f = form(
        FakeDuesAdminRemote(),
        original: DuesRound(
          id: r.id,
          name: r.name,
          start: r.start,
          end: r.end,
          due: r.due,
          baseFee: r.baseFee,
          perSessionFee: r.perSessionFee,
          amounts: r.amounts,
        ),
      );
      expect(f.fieldsOk, isTrue);
      expect(f.dirty, isFalse);
      expect(f.draft().toBody().containsKey('payStartDate'), isFalse);
      f.dispose();
    });
  });

  test('고치는 사이 납부가 시작됐으면 이유가 "납부 시작됨"이다', () async {
    final (n, r) = await ready(FakeDuesAdminRemote());
    final saved = r.rounds.first;
    r.rounds = [
      DuesRound(
        id: 3,
        name: saved.name,
        start: saved.start,
        end: saved.end,
        payStart: d(2026, 12, 23),
        due: saved.due,
        baseFee: saved.baseFee,
        perSessionFee: saved.perSessionFee,
        amounts: saved.amounts,
      ),
    ];
    r.writeErrors.add(http(400, 'INVALID_INPUT'));
    final draft = DuesRoundDraft(
      name: saved.name,
      start: saved.start,
      end: saved.end,
      payStart: d(2027, 3, 5),
      due: saved.due,
      baseFee: saved.baseFee,
      perSessionFee: saved.perSessionFee,
    );
    expect((await n.update(3, draft)).error, DuesErrorKind.payStarted);
  });
}
