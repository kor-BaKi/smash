import 'dart:async';

import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/dues_admin/dues_check_provider.dart';
import 'package:app/features/dues_member/dues_member_models.dart'
    show MyDuesLevel;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dues_admin_provider_test.dart' show timeout;

/// 납부 확인의 상태: 체크와 되돌리기, 실패와 모름, 늦은 응답, 합계, 조 필터 기억, 독촉
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<DuesCheckNotifier> ready(
    FakeDuesAdminRemote remote, {
    FakeDuesFilterStorage? storage,
    int? groupId,
    int? myGroupId,
    int round = 2,
  }) async {
    final n = DuesCheckNotifier(
      remote,
      storage ?? FakeDuesFilterStorage(),
      round,
    );
    addTearDown(n.dispose);
    await n.open(groupId: groupId, myGroupId: myGroupId, today: fakeDuesToday);
    return n;
  }

  MyDuesLevel levelOf(DuesCheckNotifier n, int id) =>
      n.state.members.firstWhere((m) => m.userId == id).level;

  group('목록', () {
    test('미납, 1차, 2차 순이고 같은 상태는 이름순이다', () async {
      final n = await ready(FakeDuesAdminRemote(checked: 45), groupId: 1);
      expect(n.state.visible.map((m) => m.userId), [
        51, 61, 71, // 미납
        1, 31, // 1차
        11, 21, 41, // 2차
      ]);
    });

    test('체크해도 순서가 그대로이고, 다시 받으면 정렬한다', () async {
      final n = await ready(FakeDuesAdminRemote(checked: 45), groupId: 1);
      await n.setPaid(51, true);
      expect(n.state.visible.first.userId, 51);
      expect(levelOf(n, 51), MyDuesLevel.confirmed);
      await n.refresh();
      expect(n.state.visible.map((m) => m.userId), [
        61, 71, 1, 31, 11, 21, 41, 51, //
      ]);
    });

    test('송금 확인 안 된 사람만: 방금 확인한 줄은 다시 받을 때까지 남는다', () async {
      final n = await ready(FakeDuesAdminRemote(checked: 45), groupId: 1);
      n.showUnconfirmedOnly(true);
      expect(n.state.visible.map((m) => m.userId), [51, 61, 71, 1, 31]);
      await n.setPaid(61, true);
      expect(n.state.visible.map((m) => m.userId), [51, 61, 71, 1, 31]);
      expect(n.state.checkedCount, 6, reason: '합계는 보기 필터와 상관없다');
      await n.refresh();
      expect(n.state.visible.map((m) => m.userId), [51, 71, 1, 31]);
    });
  });

  group('합계', () {
    // 월요일만 8,000원
    final base = fakeDuesRounds()[1];
    final round = DuesRound(
      id: 2,
      name: base.name,
      start: base.start,
      end: base.end,
      payStart: base.payStart,
      due: base.due,
      baseFee: base.baseFee,
      perSessionFee: base.perSessionFee,
      amounts: [
        for (final a in base.amounts)
          DuesDayAmount(
            day: a.day,
            sessionCount: a.sessionCount,
            amount: a.day == DuesDay.mon ? 8000 : a.amount,
          ),
      ],
    );

    test('조는 인원 × 그 요일 금액, 전체는 요일마다 다른 금액을 더한 값이다', () async {
      final n = await ready(
        FakeDuesAdminRemote(rounds: [round], members: 20, checked: 11),
        groupId: 1,
      );
      expect(n.state.group!.amount, 8000);
      expect((n.state.checkedCount, n.state.checkedAmount), (2, 16000));
      expect(n.state.expected, 16000);
      n.pickGroup(null);
      // 월요일 3명(조 1에 2명, 조 2에 1명), 나머지 8명
      expect(n.state.checkedCount, 11);
      expect(n.state.checkedAmount, 3 * 8000 + 8 * 13000);
      expect(n.state.expected, 4 * 8000 + 16 * 13000);
      await n.setPaid(12, true);
      expect(n.state.checkedAmount, 4 * 8000 + 8 * 13000);
      await n.setPaid(1, false);
      expect(n.state.checkedAmount, 3 * 8000 + 8 * 13000);
    });
  });

  group('체크', () {
    test('누르면 바로 바뀌고 그 줄만 잠기고, 저장 중에 또 눌러도 한 번만 간다', () async {
      final r = FakeDuesAdminRemote(paymentGate: Completer());
      final n = await ready(r, groupId: 1);
      final job = n.setPaid(1, true);
      expect(levelOf(n, 1), MyDuesLevel.confirmed);
      expect(n.state.busy, {1});
      expect(await n.setPaid(1, false), isNull);
      final other = n.setPaid(11, true);
      expect(n.state.busy, {1, 11});
      r.paymentGate!.complete();
      expect((await job)!.ok, isTrue);
      expect((await other)!.ok, isTrue);
      expect(n.state.busy, isEmpty);
      expect(r.calls.where((c) => c.startsWith('payment')), [
        'payment 2 1 true',
        'payment 2 11 true',
      ]);
    });

    test('실패하면 원래 상태(1차)로 돌아간다', () async {
      for (final paid in [true, false]) {
        final n = await ready(
          FakeDuesAdminRemote(
            checked: 45,
            paymentErrors: [fakeDuesError(500, 'SERVER_ERROR')],
          ),
          groupId: 1,
        );
        final result = await n.setPaid(1, paid);
        expect(result!.error, DuesErrorKind.failed);
        expect(levelOf(n, 1), MyDuesLevel.opened);
        expect(n.state.busy, isEmpty);
      }
    });

    test('결과를 모르면 다시 받아 확인한다: 반영됐으면 성공, 아니면 원래대로', () async {
      for (final applied in [true, false]) {
        final r = FakeDuesAdminRemote(
          paymentErrors: [timeout],
          applyOnError: applied,
        );
        final n = await ready(r, groupId: 1);
        final result = await n.setPaid(1, true);
        expect(result!.ok, applied);
        expect(
          levelOf(n, 1),
          applied ? MyDuesLevel.confirmed : MyDuesLevel.none,
        );
        expect(r.count('payment'), 1, reason: '다시 보내지 않는다');
        expect(r.count('detail'), 2);
      }
    });

    test('결과를 모르는데 다시 받지도 못하면 모름이고 원래 상태를 보인다', () async {
      final r = FakeDuesAdminRemote(paymentErrors: [timeout]);
      final n = await ready(r, groupId: 1);
      r.detailErrors.add(timeout);
      final result = await n.setPaid(1, true);
      expect(result!.error, DuesErrorKind.unknownOutcome);
      expect(levelOf(n, 1), MyDuesLevel.none);
      expect(n.state.phase, DuesPhase.ready);
    });

    test('404와 활동 중이 아닌 부원(409)은 목록을 다시 받는다', () async {
      for (final (status, code, kind) in [
        (404, 'RESOURCE_NOT_FOUND', DuesErrorKind.notFound),
        (409, 'MEMBER_NOT_ACTIVE', DuesErrorKind.notActive),
      ]) {
        final r = FakeDuesAdminRemote(
          paymentErrors: [fakeDuesError(status, code)],
        );
        final n = await ready(r, groupId: 1);
        r.members = [...r.members]..removeWhere((m) => m.userId == 1);
        expect((await n.setPaid(1, true))!.error, kind);
        expect(r.count('detail'), 2);
        expect(n.state.members.any((m) => m.userId == 1), isFalse);
      }
    });

    test('체크하기 전에 떠난 목록 응답이 늦게 와도 새 상태를 덮지 않는다', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r, groupId: 1);
      final gate = r.detailGate = Completer();
      final late = n.refresh();
      await n.setPaid(1, true);
      gate.complete();
      await late;
      expect(levelOf(n, 1), MyDuesLevel.confirmed);
      r.detailGate = null;
      r.members = fakeDuesMembers();
      await n.refresh();
      expect(levelOf(n, 1), MyDuesLevel.none, reason: '체크 뒤에 떠난 응답은 따른다');
    });

    test('저장 중에 온 목록은 그 줄을 덮지 않고, 실패하면 목록이 준 값으로 돌아간다', () async {
      final r = FakeDuesAdminRemote(
        paymentGate: Completer(),
        paymentErrors: [fakeDuesError(500, 'SERVER_ERROR')],
      );
      final n = await ready(r, groupId: 1);
      final job = n.setPaid(1, true);
      r.members = [
        for (final m in r.members)
          if (m.userId == 1) m.withLevel(MyDuesLevel.opened) else m,
      ];
      await n.refresh();
      expect(levelOf(n, 1), MyDuesLevel.confirmed);
      expect(n.state.busy, {1});
      r.paymentGate!.complete();
      await job;
      expect(levelOf(n, 1), MyDuesLevel.opened);
    });

    test('먼저 떠난 목록이 나중에 와도 새 목록을 덮지 않는다', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r, groupId: 1);
      final gate = r.detailGate = Completer();
      final old = n.refresh();
      r
        ..detailGate = null
        ..members = fakeDuesMembers(checked: 80);
      await n.refresh();
      gate.complete();
      expect(await old, isTrue);
      expect(n.state.unpaidCount, 0);
    });

    test('지워진 회차면 없어졌다고 보인다', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r);
      r.detailErrors.add(fakeDuesError(404, 'RESOURCE_NOT_FOUND'));
      expect(await n.refresh(), isFalse);
      expect((n.state.phase, n.state.gone), (DuesPhase.failed, true));
    });

    test('새로고침이 실패하면 보이던 목록을 둔다', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r);
      r.detailErrors.add(timeout);
      expect(await n.refresh(), isFalse);
      expect(n.state.phase, DuesPhase.ready);
      expect(n.state.members.length, 80);
    });
  });

  group('조 필터', () {
    test('처음에는 내 조, 그 뒤에는 마지막에 고른 조로 열린다', () async {
      final storage = FakeDuesFilterStorage();
      final r = FakeDuesAdminRemote();
      final a = await ready(r, storage: storage, myGroupId: 4);
      expect(a.state.groupId, 4);
      expect(storage.saved, isNull, reason: '고른 적이 없으면 저장하지 않는다');
      a.pickGroup(7);
      final b = await ready(r, storage: storage, myGroupId: 4);
      expect(b.state.groupId, 7);
      b.pickGroup(null);
      final c = await ready(r, storage: storage, myGroupId: 4);
      expect(c.state.groupId, isNull, reason: '전체를 고른 것도 기억한다');
    });

    test('조별 현황에서 누른 조가 먼저이고 그것도 기억한다', () async {
      final storage = FakeDuesFilterStorage((groupId: 7));
      final n = await ready(
        FakeDuesAdminRemote(),
        storage: storage,
        groupId: 2,
        myGroupId: 4,
      );
      expect(n.state.groupId, 2);
      expect(storage.saved, (groupId: 2));
    });

    test('기억한 조나 내 조가 회차에 없으면 전체다', () async {
      final n = await ready(
        FakeDuesAdminRemote(),
        storage: FakeDuesFilterStorage((groupId: 99)),
        myGroupId: 4,
      );
      expect(n.state.groupId, isNull);
      expect(n.state.visible.length, 80);
      final m = await ready(FakeDuesAdminRemote(), myGroupId: 99);
      expect(m.state.groupId, isNull);
      final none = await ready(FakeDuesAdminRemote());
      expect(none.state.groupId, isNull);
    });

    // 아래 시험이 저장소를 가짜로 바꾸기 전에 실제 채널로 확인한다
    test('기기 저장소가 고장 나도 화면은 쓴다', () async {
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var called = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        called++;
        throw PlatformException(code: 'broken');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const storage = DuesFilterStorage();
      expect(await storage.read(), isNull);
      await storage.write(1);
      expect(called, 2);
    });

    test('기기에는 조 번호나 전체 하나만 남고, 로그아웃하면 지워진다', () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = DuesFilterStorage();
      expect(await storage.read(), isNull);
      await storage.write(3);
      expect(await const FlutterSecureStorage().readAll(), {
        'dues_group_filter': '3',
      });
      expect(await storage.read(), (groupId: 3));
      await storage.write(null);
      expect(await storage.read(), (groupId: null));
      // 로그아웃은 저장소 전체를 지운다 (TokenStorage.deleteAll)
      await const FlutterSecureStorage().deleteAll();
      expect(await storage.read(), isNull);
    });
  });

  group('독촉', () {
    test('고른 범위로 보낸다: 조이면 그 조, 전체이면 전체', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r, groupId: 3);
      expect((await n.remind()).ok, isTrue);
      expect(n.state.remindedToday, isTrue);
      n.pickGroup(null);
      expect(n.state.remindedToday, isFalse, reason: '전체와 조는 따로 센다');
      expect((await n.remind()).ok, isTrue);
      expect(r.calls.where((c) => c.startsWith('remind')), [
        'remind 2 3',
        'remind 2 all',
      ]);
    });

    test('이미 보냈다는 응답이면 보낸 것으로 기억한다', () async {
      final r = FakeDuesAdminRemote();
      r.reminded.add((2, 3));
      final n = await ready(r, groupId: 3);
      expect((await n.remind()).error, DuesErrorKind.alreadySent);
      expect(n.state.remindedToday, isTrue);
    });

    test('결과를 모르면 다시 보내지 않고 모른다고 알린다', () async {
      final r = FakeDuesAdminRemote(remindErrors: [timeout]);
      final n = await ready(r, groupId: 3);
      expect((await n.remind()).error, DuesErrorKind.unknownOutcome);
      expect(r.count('remind'), 1);
      expect(n.state.remindedToday, isFalse);
      expect(n.state.reminding, isFalse);
    });

    test('날이 바뀌면 다시 보낼 수 있다', () async {
      final r = FakeDuesAdminRemote();
      final n = await ready(r, groupId: 3);
      await n.remind();
      await n.refresh();
      expect(n.state.remindedToday, isTrue);
      r.today = DateTime(2026, 12, 24);
      await n.refresh();
      expect(n.state.remindedToday, isFalse);
    });
  });
}
