import 'package:app/dev/screens/fake_schedule_rules.dart';
import 'package:app/features/schedule_admin/schedule_messages.dart';
import 'package:app/features/schedule_admin/schedule_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 정규활동 요일의 상태: 변경 계산, 조가 없는 칸, 저장 값(10칸 전체), 저장 뒤 서버 값, 결과를 알 수 없는 오류
void main() {
  DioException http(int status, String code) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'error': {'code': code, 'message': '서버 문구'},
      },
    ),
  );
  final network = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );

  Future<(ScheduleNotifier, FakeScheduleRemote)> loaded([
    FakeScheduleRemote? r,
  ]) async {
    final remote = r ?? FakeScheduleRemote();
    final n = ScheduleNotifier(remote);
    await n.load();
    return (n, remote);
  }

  group('불러오기', () {
    test('칸 10개를 받으면 ready이고 바꾼 것이 없다', () async {
      final (n, _) = await loaded();
      expect(n.state.phase, SchedulePhase.ready);
      expect(n.state.slots.length, 10);
      expect(n.state.changed, isFalse);
      expect(n.state.canSave, isFalse);
    });

    test('실패하면 failed이고 다시 시도하면 ready가 된다', () async {
      final remote = FakeScheduleRemote(fetchErrors: [network]);
      final n = ScheduleNotifier(remote);
      await n.load();
      expect(n.state.phase, SchedulePhase.failed);
      await n.load();
      expect(n.state.phase, SchedulePhase.ready);
    });

    test('칸이 10개보다 적으면 서버가 준 칸만 있다', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(
          slots: fakeScheduleSlots(missing: {'WED/SLOT_15_17'}),
        ),
      );
      expect(n.state.slots.length, 9);
      expect(n.state.slotOf('WED', 'SLOT_15_17'), isNull);
      expect(n.toggle('WED', 'SLOT_15_17'), ToggleResult.ignored);
    });
  });

  group('칸 바꾸기와 변경 계산', () {
    test('끄면 변경 1칸이고 같은 칸을 다시 누르면 변경이 없어진다', () async {
      final (n, _) = await loaded();
      expect(n.toggle('MON', 'SLOT_13_15'), ToggleResult.toggled);
      expect(n.state.changedSlots.length, 1);
      expect(n.state.turnedOff.length, 1);
      expect(n.state.canSave, isTrue);
      expect(n.toggle('MON', 'SLOT_13_15'), ToggleResult.toggled);
      expect(n.state.changed, isFalse);
      expect(n.state.canSave, isFalse);
    });

    test('켜기만 하는 변경은 끄는 칸이 없다', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(slots: fakeScheduleSlots(off: {'TUE/SLOT_13_15'})),
      );
      n.toggle('TUE', 'SLOT_13_15');
      expect(n.state.changedSlots.length, 1);
      expect(n.state.turnedOff, isEmpty);
      expect(n.state.canSave, isTrue);
    });

    test('서로 다른 칸을 여러 개 바꾸면 바꾼 수와 끄는 칸이 맞다', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(slots: fakeScheduleSlots(off: {'WED/SLOT_13_15'})),
      );
      n.toggle('MON', 'SLOT_13_15');
      n.toggle('TUE', 'SLOT_15_17');
      n.toggle('WED', 'SLOT_13_15');
      expect(n.state.changedSlots.length, 3);
      expect(n.state.turnedOff.map((s) => s.key), [
        'MON/SLOT_13_15',
        'TUE/SLOT_15_17',
      ]);
    });

    test('조가 없는 꺼진 칸은 켤 수 없다 (바뀌지 않는다)', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(
          slots: fakeScheduleSlots(
            noGroup: {'THU/SLOT_15_17'},
            off: {'THU/SLOT_15_17'},
          ),
        ),
      );
      expect(n.toggle('THU', 'SLOT_15_17'), ToggleResult.blockedNoGroup);
      expect(n.state.changed, isFalse);
    });

    test('조가 없어도 켜져 있는 칸은 끌 수 있고, 껐다가 서버 값(켜짐)으로 되돌릴 수 있다', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(
          slots: fakeScheduleSlots(noGroup: {'MON/SLOT_15_17'}),
        ),
      );
      expect(n.toggle('MON', 'SLOT_15_17'), ToggleResult.toggled);
      expect(n.state.turnedOff.length, 1);
      expect(n.toggle('MON', 'SLOT_15_17'), ToggleResult.toggled);
      expect(n.state.changed, isFalse);
    });

    test('불러오는 중과 저장 중에는 누른 것이 무시된다', () async {
      final n = ScheduleNotifier(FakeScheduleRemote(hangFetch: true));
      n.load();
      await Future<void>.delayed(Duration.zero);
      expect(n.toggle('MON', 'SLOT_13_15'), ToggleResult.ignored);
    });
  });

  group('저장 값', () {
    test('저장은 서버가 준 칸 전부(10개)의 지금 값을 보낸다', () async {
      final (n, remote) = await loaded();
      n.toggle('MON', 'SLOT_13_15');
      final result = await n.save();
      expect(result.ok, isTrue);
      expect(remote.lastSaved!.length, 10);
      expect(remote.lastSaved!['MON/SLOT_13_15'], isFalse);
      expect(
        remote.lastSaved!.entries
            .where((e) => e.key != 'MON/SLOT_13_15')
            .every((e) => e.value),
        isTrue,
      );
    });

    test('칸이 9개면 9개를 보낸다 (서버가 주지 않은 칸을 만들어 보내지 않는다)', () async {
      final (n, remote) = await loaded(
        FakeScheduleRemote(
          slots: fakeScheduleSlots(missing: {'FRI/SLOT_15_17'}),
        ),
      );
      n.toggle('MON', 'SLOT_13_15');
      await n.save();
      expect(remote.lastSaved!.length, 9);
      expect(remote.lastSaved!.containsKey('FRI/SLOT_15_17'), isFalse);
    });

    test('바꾼 것이 없으면 저장하지 않는다', () async {
      final (n, remote) = await loaded();
      final result = await n.save();
      expect(result.ok, isFalse);
      expect(remote.saveCount, 0);
    });

    test('저장이 성공하면 서버에서 다시 받은 값으로 바뀌고 변경이 없어진다', () async {
      final (n, remote) = await loaded();
      n.toggle('MON', 'SLOT_13_15');
      await n.save();
      expect(remote.calls, ['fetch', 'save', 'fetch']);
      expect(n.state.changed, isFalse);
      expect(n.state.slotOf('MON', 'SLOT_13_15')!.isActive, isFalse);
      expect(n.state.saving, isFalse);
      expect(n.state.error, isNull);
    });

    test('저장 뒤 다시 받기가 실패해도 보낸 값이 서버 값으로 반영된다', () async {
      final remote = FakeScheduleRemote();
      final n = ScheduleNotifier(remote);
      await n.load();
      n.toggle('MON', 'SLOT_13_15');
      remote.fetchError = network;
      final result = await n.save();
      expect(result.ok, isTrue);
      expect(n.state.slotOf('MON', 'SLOT_13_15')!.isActive, isFalse);
      expect(n.state.changed, isFalse);
    });
  });

  group('오류 (코드별)', () {
    for (final (status, code, kind) in [
      (400, 'INVALID_REQUEST', ScheduleErrorKind.invalid),
      (400, 'INVALID_INPUT', ScheduleErrorKind.invalid),
      (500, 'SERVER_ERROR', ScheduleErrorKind.failed),
      (403, 'FORBIDDEN', ScheduleErrorKind.failed),
    ]) {
      test('$status $code → $kind, 서버 문구가 아닌 앱 문구이고 바꾼 내용이 남는다', () async {
        final (n, _) = await loaded(
          FakeScheduleRemote(saveErrors: [http(status, code)]),
        );
        n.toggle('MON', 'SLOT_13_15');
        final result = await n.save();
        expect(result.error, kind);
        expect(n.state.error, kind);
        expect(ScheduleMessages.forError(kind), isNot(contains('서버 문구')));
        expect(n.state.changed, isTrue, reason: '실패해도 바꾼 내용은 남는다');
        expect(n.state.saving, isFalse);
      });
    }

    test('한 번 뜬 오류는 새 시도와 칸 바꾸기에서 지워진다', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(saveErrors: [http(500, 'SERVER_ERROR')]),
      );
      n.toggle('MON', 'SLOT_13_15');
      await n.save();
      expect(n.state.error, ScheduleErrorKind.failed);
      n.toggle('TUE', 'SLOT_13_15');
      expect(n.state.error, isNull, reason: '칸을 바꾸면 지워진다');
      await n.save();
      expect(n.state.error, isNull, reason: '성공하면 지워진다');
    });

    test('오류 문구가 새 시도에서도 지워진다 (실패 → 다시 실패)', () async {
      final (n, _) = await loaded(
        FakeScheduleRemote(
          saveErrors: [http(500, 'SERVER_ERROR'), http(400, 'INVALID_INPUT')],
        ),
      );
      n.toggle('MON', 'SLOT_13_15');
      await n.save();
      expect(n.state.error, ScheduleErrorKind.failed);
      await n.save();
      expect(n.state.error, ScheduleErrorKind.invalid, reason: '새 오류로 바뀐다');
    });
  });

  group('결과를 알 수 없는 오류 (연결 끊김, 시간 초과)', () {
    test('서버에 반영돼 있으면 성공으로 본다', () async {
      final (n, remote) = await loaded(
        FakeScheduleRemote(saveErrors: [network], applySaveOnError: true),
      );
      n.toggle('MON', 'SLOT_13_15');
      final result = await n.save();
      expect(result.ok, isTrue);
      expect(remote.calls, ['fetch', 'save', 'fetch']);
      expect(n.state.changed, isFalse);
      expect(n.state.slotOf('MON', 'SLOT_13_15')!.isActive, isFalse);
    });

    test('서버에 반영돼 있지 않으면 실패이고 바꾼 내용이 남는다', () async {
      final (n, _) = await loaded(FakeScheduleRemote(saveErrors: [network]));
      n.toggle('MON', 'SLOT_13_15');
      final result = await n.save();
      expect(result.error, ScheduleErrorKind.failed);
      expect(n.state.changed, isTrue);
    });

    test('다시 받지도 못하면 "확인하지 못했어요"이다', () async {
      final remote = FakeScheduleRemote(saveErrors: [network]);
      final n = ScheduleNotifier(remote);
      await n.load();
      n.toggle('MON', 'SLOT_13_15');
      remote.fetchError = network;
      final result = await n.save();
      expect(result.error, ScheduleErrorKind.unknownOutcome);
      expect(n.state.error, ScheduleErrorKind.unknownOutcome);
      expect(n.state.changed, isTrue);
    });
  });

  group('새로 고침', () {
    test('바꾼 내용은 서버에 있는 칸이면 그대로 두고, 서버 값과 같아진 칸은 뺀다', () async {
      final (n, remote) = await loaded();
      n.toggle('MON', 'SLOT_13_15');
      n.toggle('TUE', 'SLOT_13_15');
      remote.slots = fakeScheduleSlots(off: {'TUE/SLOT_13_15'});
      await n.refresh();
      expect(n.state.changedSlots.map((s) => s.key), ['MON/SLOT_13_15']);
    });

    test('새로 고침이 실패해도 보이던 것은 그대로다', () async {
      final (n, remote) = await loaded();
      n.toggle('MON', 'SLOT_13_15');
      remote.fetchError = network;
      await n.refresh();
      expect(n.state.phase, SchedulePhase.ready);
      expect(n.state.changed, isTrue);
    });
  });
}
