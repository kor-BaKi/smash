import 'package:app/dev/screens/fake_free_period.dart';
import 'package:app/features/free_period_admin/free_period_messages.dart';
import 'package:app/features/free_period_admin/free_period_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 자유활동 기간의 상태: 불러오기(서버의 오늘), 쓰기 뒤 다시 받기, 코드별 오류, 결과를 알 수 없는 오류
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
  DateTime d(int y, int m, int day) => DateTime(y, m, day);

  Future<(FreePeriodNotifier, FakeFreePeriodRemote)> loaded([
    FakeFreePeriodRemote? r,
  ]) async {
    final remote = r ?? FakeFreePeriodRemote();
    final n = FreePeriodNotifier(remote);
    await n.load();
    return (n, remote);
  }

  group('불러오기', () {
    test('목록과 서버의 오늘을 받는다', () async {
      final (n, _) = await loaded();
      expect(n.state.phase, FreePeriodPhase.ready);
      expect(n.state.periods.length, 5);
      expect(n.state.today, fakeFreePeriodToday);
      expect(n.state.sections!.ongoing.length, 1);
    });

    test('서버의 오늘을 읽지 못하면 앱 시계로 대신하지 않고 실패로 본다', () async {
      final (n, _) = await loaded(FakeFreePeriodRemote(noDateHeader: true));
      expect(n.state.phase, FreePeriodPhase.failed);
      expect(n.state.today, isNull);
      expect(n.state.sections, isNull);
    });

    test('실패하면 failed이고 다시 시도하면 ready가 된다', () async {
      final r = FakeFreePeriodRemote(fetchErrors: [network]);
      final n = FreePeriodNotifier(r);
      await n.load();
      expect(n.state.phase, FreePeriodPhase.failed);
      await n.load();
      expect(n.state.phase, FreePeriodPhase.ready);
    });

    test('조용한 새로 고침이 실패해도 보이던 목록은 그대로다', () async {
      final (n, r) = await loaded();
      r.fetchErrors.add(network);
      await n.refresh();
      expect(n.state.phase, FreePeriodPhase.ready);
      expect(n.state.periods.length, 5);
    });
  });

  group('쓰기: 서버에 보내고 서버에서 다시 받는다', () {
    test('추가: create 호출 뒤 목록을 다시 받아 새 기간이 들어 있다', () async {
      final (n, r) = await loaded();
      final result = await n.add(d(2026, 12, 28), d(2026, 12, 31));
      expect(result.ok, isTrue);
      expect(r.calls, ['fetch', 'create 2026-12-28 2026-12-31', 'fetch']);
      expect(n.state.periods.length, 6);
    });

    test('수정: update 호출 뒤 그 기간의 날짜가 바뀐다', () async {
      final (n, r) = await loaded();
      final result = await n.update(2, d(2027, 1, 5), d(2027, 1, 12));
      expect(result.ok, isTrue);
      expect(r.calls, contains('update 2 2027-1-5 2027-1-12'));
      final p = n.state.periods.firstWhere((e) => e.id == 2);
      expect(p.start, d(2027, 1, 5));
      expect(p.end, d(2027, 1, 12));
    });

    test('삭제: delete 호출 뒤 그 기간이 빠진다', () async {
      final (n, r) = await loaded();
      final result = await n.delete(3);
      expect(result.ok, isTrue);
      expect(r.calls, contains('delete 3'));
      expect(n.state.periods.any((p) => p.id == 3), isFalse);
    });

    test('쓰기는 성공했는데 다시 받기가 실패하면 방금 처리한 결과를 목록에 반영한다', () async {
      final (n, r) = await loaded();
      r.fetchErrors.add(network);
      await n.delete(3);
      expect(n.state.periods.any((p) => p.id == 3), isFalse);
      expect(n.state.phase, FreePeriodPhase.ready);
    });
  });

  group('오류 (코드별)', () {
    for (final (status, code, kind) in [
      (400, 'INVALID_INPUT', FreePeriodErrorKind.invalid),
      (409, 'OVERLAPPING_PERIOD', FreePeriodErrorKind.overlap),
      (404, 'RESOURCE_NOT_FOUND', FreePeriodErrorKind.notFound),
      (500, 'SERVER_ERROR', FreePeriodErrorKind.failed),
    ]) {
      test('추가 $status $code → $kind이고 목록이 그대로다', () async {
        final (n, _) = await loaded(
          FakeFreePeriodRemote(createErrors: [http(status, code)]),
        );
        final result = await n.add(d(2026, 12, 28), d(2026, 12, 31));
        expect(result.error, kind);
        expect(n.state.periods.length, 5);
      });
    }

    test('404이면 목록을 다시 받는다 (이미 지워진 기간이 사라진다)', () async {
      final (n, r) = await loaded(
        FakeFreePeriodRemote(deleteErrors: [http(404, 'RESOURCE_NOT_FOUND')]),
      );
      r.periods = [
        for (final p in r.periods)
          if (p.id != 3) p,
      ];
      await n.delete(3);
      expect(n.state.periods.any((p) => p.id == 3), isFalse);
      expect(r.calls.where((c) => c == 'fetch').length, 2);
    });
  });

  group('결과를 알 수 없는 오류 (연결 끊김, 시간 초과)', () {
    test('추가: 서버에 같은 기간이 있으면 성공으로 본다', () async {
      final (n, _) = await loaded(
        FakeFreePeriodRemote(createErrors: [network], applyOnError: true),
      );
      final result = await n.add(d(2026, 12, 28), d(2026, 12, 31));
      expect(result.ok, isTrue);
      expect(n.state.periods.length, 6);
    });

    test('추가: 서버에 없으면 실패 문구(failed)이다', () async {
      final (n, _) = await loaded(
        FakeFreePeriodRemote(createErrors: [network]),
      );
      final result = await n.add(d(2026, 12, 28), d(2026, 12, 31));
      expect(result.error, FreePeriodErrorKind.failed);
    });

    test('수정: 서버에 같은 날짜로 바뀌어 있으면 성공이고, 아니면 실패이다', () async {
      final (n, _) = await loaded(
        FakeFreePeriodRemote(
          updateErrors: [network, network],
          applyOnError: true,
        ),
      );
      expect((await n.update(2, d(2027, 1, 5), d(2027, 1, 12))).ok, isTrue);
      final (n2, _) = await loaded(
        FakeFreePeriodRemote(updateErrors: [network]),
      );
      expect(
        (await n2.update(2, d(2027, 1, 5), d(2027, 1, 12))).error,
        FreePeriodErrorKind.failed,
      );
    });

    test('삭제: 서버에 그 기간이 없으면 성공이고, 있으면 실패이다', () async {
      final (n, _) = await loaded(
        FakeFreePeriodRemote(deleteErrors: [network], applyOnError: true),
      );
      expect((await n.delete(3)).ok, isTrue);
      final (n2, _) = await loaded(
        FakeFreePeriodRemote(deleteErrors: [network]),
      );
      expect((await n2.delete(3)).error, FreePeriodErrorKind.failed);
    });

    test('다시 받지도 못하면 "확인하지 못했어요" 종류이다', () async {
      final r = FakeFreePeriodRemote(createErrors: [network]);
      final n = FreePeriodNotifier(r);
      await n.load();
      r.fetchErrors.add(network);
      final result = await n.add(d(2026, 12, 28), d(2026, 12, 31));
      expect(result.error, FreePeriodErrorKind.unknownOutcome);
      expect(
        FreePeriodMessages.forError(result.error!, FreePeriodOp.save),
        '저장됐는지 확인하지 못했어요.',
      );
    });
  });
}
