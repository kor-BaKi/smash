import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _status(int code, [String? errorCode]) => DioException(
  requestOptions: RequestOptions(path: '/x'),
  response: Response(
    requestOptions: RequestOptions(path: '/x'),
    statusCode: code,
    data: {
      'success': false,
      'error': {'code': ?errorCode, 'message': '서버 문구'},
    },
  ),
  type: DioExceptionType.badResponse,
);

DioException _timeout() => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.receiveTimeout,
);

void main() {
  late FakeMyDuesRemote remote;
  late DateTime now;
  MyDuesNotifier make() => MyDuesNotifier(remote, now: () => now);

  setUp(() => now = DateTime(2026, 12, 22, 12));

  group('불러오기', () {
    test('받은 회차를 기한 순으로 둔다', () async {
      remote = FakeMyDuesRemote(
        rounds: [
          fakeDuesRound(id: 2, dueDate: DateTime(2026, 12, 30)),
          fakeDuesRound(id: 1),
        ],
      );
      final n = make();
      await n.load();
      expect(n.state.rounds.map((r) => r.roundId), [1, 2]);
    });

    test('실패하면 목록이 비어 있고(카드 없음) 예외가 밖으로 나오지 않는다', () async {
      remote = FakeMyDuesRemote(currentErrors: [Exception('x')]);
      final n = make();
      await n.load();
      expect(n.state.rounds, isEmpty);
      expect(n.state.loaded, isFalse);
    });

    test('실패해도 보이던 목록은 그대로다', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.load();
      remote.currentErrors.add(Exception('x'));
      await n.load(force: true);
      expect(n.state.rounds, hasLength(1));
    });

    test('5초 안에는 다시 받지 않고, 강제로는 받는다 (중복 호출 방지)', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.load();
      now = now.add(const Duration(seconds: 3));
      await n.load();
      expect(remote.currentCalls, 1);
      await n.load(force: true);
      expect(remote.currentCalls, 2);
      now = now.add(const Duration(seconds: 6));
      await n.load();
      expect(remote.currentCalls, 3);
    });

    test('받는 중에 또 부르면 같은 요청을 기다린다', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await Future.wait([n.load(), n.load(force: true)]);
      expect(remote.currentCalls, 1);
    });

    test('카드가 목록에서 빠지면 removedSeq가 오른다 (완료 안내용)', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.load();
      expect(n.state.removedSeq, 0);
      remote.rounds = [];
      await n.load(force: true);
      expect(n.state.removedSeq, 1);
    });
  });

  group('opened (1차)', () {
    test('부르고 목록을 다시 받는다', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.opened(1);
      expect(remote.openedCalls, [1]);
      expect(remote.currentCalls, 1);
    });

    test('한 번 실패하면 조용히 한 번 더 부른다, 두 번 다 실패해도 예외가 없다', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        openedErrors: [_timeout()],
      );
      final n = make();
      await n.opened(1);
      expect(remote.openedCalls, [1, 1]);
      remote = FakeMyDuesRemote(openedErrors: [_timeout(), _timeout()]);
      final m = make();
      await m.opened(1);
      expect(remote.openedCalls, [1, 1], reason: '세 번째는 없다');
    });
  });

  group('confirm (2차)', () {
    test('성공하면 카드가 빠지고 안내용 번호가 오른다', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.load();
      expect(await n.confirm(1), MyDuesConfirmResult.done);
      expect(n.state.rounds, isEmpty);
      expect(n.state.removedSeq, 1);
      expect(n.state.busyIds, isEmpty);
    });

    test('404이면 목록을 다시 받고 완료 안내 번호는 오르지 않는다', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        confirmErrors: [_status(404, 'RESOURCE_NOT_FOUND')],
      );
      final n = make();
      await n.load();
      remote.rounds = [];
      expect(await n.confirm(1), MyDuesConfirmResult.notTarget);
      expect(n.state.rounds, isEmpty);
      expect(n.state.removedSeq, 0);
    });

    test('서버 오류는 실패이고 카드가 남아 다시 누를 수 있다', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        confirmErrors: [_status(500)],
      );
      final n = make();
      await n.load();
      expect(await n.confirm(1), MyDuesConfirmResult.failed);
      expect(n.state.rounds, hasLength(1));
      expect(await n.confirm(1), MyDuesConfirmResult.done);
    });

    test('시간 초과: 서버에 반영됐으면 목록으로 확인해 완료로 본다', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        confirmErrors: [_timeout()],
        applyConfirmOnError: true,
      );
      final n = make();
      await n.load();
      expect(await n.confirm(1), MyDuesConfirmResult.done);
      expect(n.state.rounds, isEmpty);
    });

    test('시간 초과: 반영이 안 됐으면 실패(다시 누를 수 있음)', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        confirmErrors: [_timeout()],
      );
      final n = make();
      await n.load();
      expect(await n.confirm(1), MyDuesConfirmResult.failed);
    });

    test('시간 초과이고 목록도 못 받으면 알 수 없음', () async {
      remote = FakeMyDuesRemote(
        rounds: [fakeDuesRound()],
        confirmErrors: [_timeout()],
      );
      final n = make();
      await n.load();
      remote.currentErrors.add(_timeout());
      expect(await n.confirm(1), MyDuesConfirmResult.unknown);
    });

    test('처리 중에 또 누르면 무시한다', () async {
      remote = FakeMyDuesRemote(rounds: [fakeDuesRound()]);
      final n = make();
      await n.load();
      final first = n.confirm(1);
      expect(await n.confirm(1), MyDuesConfirmResult.busy);
      await first;
      expect(remote.confirmCalls, [1]);
    });
  });
}
