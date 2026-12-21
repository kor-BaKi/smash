import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/features/availability/availability_messages.dart';
import 'package:app/features/availability/availability_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 가능 요일 화면의 상태(조 목록과 내 선택, 고르기, 제출 규칙, 코드별 오류, 결과를 알 수 없을 때의 재확인)와 홈 카드의 값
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

  late FakeAvailabilityRemote remote;
  late AvailabilityFormNotifier n;

  Future<void> setup({FakeAvailabilityRemote? r}) async {
    remote = r ?? FakeAvailabilityRemote();
    n = AvailabilityFormNotifier(remote);
    addTearDown(n.dispose);
    await n.load();
  }

  group('불러오기', () {
    test('조 목록과 내 선택을 모두 받아야 준비된다. 서버에 있는 선택이 처음 선택이 된다', () async {
      await setup(r: FakeAvailabilityRemote()..mineValue = [3, 1]);
      expect(n.state.phase, FormPhase.ready);
      expect(n.state.groups.length, 10);
      expect(n.state.serverIds, {1, 3});
      expect(n.state.selected, {1, 3});
      expect(n.state.hasSubmittedBefore, isTrue);
      expect(remote.calls, containsAll(['groups', 'mine']));
    });

    test('불러오는 동안은 제출할 수 없다', () async {
      final r = FakeAvailabilityRemote(hangGroups: true);
      n = AvailabilityFormNotifier(r);
      addTearDown(n.dispose);
      n.load();
      await Future<void>.delayed(Duration.zero);
      expect(n.state.phase, FormPhase.loading);
      expect(n.state.canSubmit, isFalse);
    });

    test('조 목록을 못 받으면 실패이고 제출할 수 없다', () async {
      await setup(r: FakeAvailabilityRemote(groupsError: network));
      expect(n.state.phase, FormPhase.failed);
      expect(n.state.canSubmit, isFalse);
    });

    test('내 선택을 못 받아도 실패이다 (둘 다 받아야 한다)', () async {
      await setup(r: FakeAvailabilityRemote(mineError: http(500, 'X')));
      expect(n.state.phase, FormPhase.failed);
    });

    test('다시 시도하면 처음부터 받는다', () async {
      await setup(r: FakeAvailabilityRemote(groupsError: network));
      remote.groupsError = null;
      await n.load();
      expect(n.state.phase, FormPhase.ready);
    });

    test('서버의 선택 중 지금 없는 조는 버린다', () async {
      await setup(r: FakeAvailabilityRemote()..mineValue = [1, 999]);
      expect(n.state.serverIds, {1});
    });
  });

  group('고르기와 제출 조건', () {
    test('칸을 누르면 고르고 다시 누르면 해제한다', () async {
      await setup();
      n.toggle(1);
      expect(n.state.selected, {1});
      n.toggle(1);
      expect(n.state.selected, isEmpty);
    });

    test('만들어지지 않은 조는 고를 수 없다', () async {
      await setup(
        r: FakeAvailabilityRemote(groupsValue: availabilityGroups(skip: {2})),
      );
      n.toggle(2);
      expect(n.state.selected, isEmpty);
    });

    test('0개이면 제출할 수 없고 1개 이상이면 제출할 수 있다', () async {
      await setup();
      expect(n.state.canSubmit, isFalse);
      n.toggle(4);
      expect(n.state.canSubmit, isTrue);
    });

    test('이미 낸 적이 있고 서버 값과 같으면 제출할 수 없다. 바꾸면 할 수 있다', () async {
      await setup(r: FakeAvailabilityRemote()..mineValue = [1, 2]);
      expect(n.state.changed, isFalse);
      expect(n.state.canSubmit, isFalse);
      n.toggle(5);
      expect(n.state.canSubmit, isTrue);
      n.toggle(5);
      expect(n.state.canSubmit, isFalse, reason: '되돌리면 다시 변경 없음');
    });

    test('이미 낸 것을 모두 해제하면 0개라서 제출할 수 없다 (서버는 빈 선택도 받지만 앱은 막는다)', () async {
      await setup(r: FakeAvailabilityRemote()..mineValue = [1]);
      n.toggle(1);
      expect(n.state.selected, isEmpty);
      expect(n.state.canSubmit, isFalse);
    });
  });

  group('제출', () {
    test('성공: 고른 조를 조 번호 순으로 보내고, 서버 값이 바뀌며, 처음이면 firstTime이다', () async {
      await setup();
      n.toggle(7);
      n.toggle(1);
      final o = await n.submit();
      expect(o.ok, isTrue);
      expect(o.firstTime, isTrue);
      expect(o.count, 2);
      expect(remote.lastSubmitted, [1, 7]);
      expect(n.state.serverIds, {1, 7});
      expect(n.state.canSubmit, isFalse, reason: '방금 낸 값과 같다');
      expect(n.state.submitting, isFalse);
    });

    test('이미 낸 적이 있으면 firstTime이 아니다 (저장)', () async {
      await setup(r: FakeAvailabilityRemote()..mineValue = [1]);
      n.toggle(2);
      final o = await n.submit();
      expect(o.firstTime, isFalse);
    });

    test('제출할 수 없는 상태에서는 서버를 부르지 않는다', () async {
      await setup();
      final o = await n.submit();
      expect(o.ok, isFalse);
      expect(remote.calls.where((c) => c.startsWith('submit')), isEmpty);
    });

    test('409 ALREADY_ASSIGNED: 이미 조가 정해진 상태가 된다', () async {
      await setup(
        r: FakeAvailabilityRemote(
          submitErrors: [http(409, 'ALREADY_ASSIGNED')],
        ),
      );
      n.toggle(1);
      final o = await n.submit();
      expect(o.error, AvailabilityErrorKind.alreadyAssigned);
      expect(n.state.assigned, isTrue);
      expect(n.state.error, AvailabilityErrorKind.alreadyAssigned);
      expect(n.state.submitting, isFalse);
    });

    test('403 NOT_ACTIVE', () async {
      await setup(
        r: FakeAvailabilityRemote(submitErrors: [http(403, 'NOT_ACTIVE')]),
      );
      n.toggle(1);
      expect((await n.submit()).error, AvailabilityErrorKind.notActive);
      expect(n.state.assigned, isFalse);
    });

    test('404: 조 목록을 다시 받고 고른 것은 남는다 (없어진 조만 빠진다)', () async {
      await setup(
        r: FakeAvailabilityRemote(
          submitErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      n.toggle(1);
      n.toggle(2);
      remote.groupsValue = availabilityGroups(skip: {2});
      remote.calls.clear();
      final o = await n.submit();
      expect(o.error, AvailabilityErrorKind.notFound);
      expect(remote.calls, containsAll(['groups', 'mine']));
      expect(n.state.selected, {1}, reason: '없어진 조(2)는 빠진다');
      expect(
        n.state.error,
        AvailabilityErrorKind.notFound,
        reason: '다시 받은 뒤에도 안내가 남는다',
      );
      expect(n.state.groups.length, 9);
    });

    test('400 INVALID_REQUEST와 서버 오류는 같은 실패 문구이다', () async {
      await setup(
        r: FakeAvailabilityRemote(
          submitErrors: [http(400, 'INVALID_REQUEST'), http(500, 'X')],
        ),
      );
      n.toggle(1);
      expect((await n.submit()).error, AvailabilityErrorKind.failed);
      expect((await n.submit()).error, AvailabilityErrorKind.failed);
    });

    test('코드별 앱 문구 (서버 문구는 쓰지 않는다)', () {
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.alreadyAssigned),
        '이미 조가 정해졌어요. 홈에서 내 조를 확인해 주세요.',
      );
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.notActive),
        '활동 중인 부원만 가능 요일을 낼 수 있어요.',
      );
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.notFound),
        '조를 찾을 수 없어요. 새로 고침해 주세요.',
      );
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.failed),
        '가능 요일을 제출하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.unknownOutcome),
        '제출됐는지 확인하지 못했어요.',
      );
    });

    test('오류 문구는 다음 선택이나 성공에서 지워진다 (옛 버그를 되풀이하지 않는다)', () async {
      await setup(r: FakeAvailabilityRemote(submitErrors: [http(500, 'X')]));
      n.toggle(1);
      await n.submit();
      expect(n.state.error, AvailabilityErrorKind.failed);
      n.toggle(2);
      expect(n.state.error, isNull, reason: '새 선택');
      n.toggle(3);
      await n.submit();
      expect(n.state.error, isNull, reason: '성공');
    });

    test('실패 뒤 다시 시도할 수 있다 (선택이 그대로이고 제출 중이 풀린다)', () async {
      await setup(r: FakeAvailabilityRemote(submitErrors: [http(500, 'X')]));
      n.toggle(1);
      await n.submit();
      expect(n.state.canSubmit, isTrue);
      expect((await n.submit()).ok, isTrue);
    });
  });

  group('결과를 알 수 없는 오류(연결 끊김, 시간 초과)', () {
    test('내 가능 요일을 다시 받아 방금 고른 것과 같으면 성공이다', () async {
      await setup(
        r: FakeAvailabilityRemote(
          submitErrors: [network],
          applySubmitOnError: true,
        ),
      );
      n.toggle(1);
      n.toggle(4);
      remote.calls.clear();
      final o = await n.submit();
      expect(remote.calls, ['submit [1, 4]', 'mine']);
      expect(o.ok, isTrue);
      expect(n.state.serverIds, {1, 4});
    });

    test('다르면 실패 문구(제출하지 못했어요)이다', () async {
      await setup(r: FakeAvailabilityRemote(submitErrors: [network]));
      n.toggle(1);
      final o = await n.submit();
      expect(o.error, AvailabilityErrorKind.failed);
    });

    test('다시 받지도 못하면 "제출됐는지 확인하지 못했어요" 그대로이다', () async {
      await setup(r: FakeAvailabilityRemote(submitErrors: [network]));
      n.toggle(1);
      remote.mineError = network;
      final o = await n.submit();
      expect(o.error, AvailabilityErrorKind.unknownOutcome);
      expect(n.state.error, AvailabilityErrorKind.unknownOutcome);
    });

    test('서버 값 일부만 같으면 성공으로 보지 않는다', () async {
      await setup(r: FakeAvailabilityRemote(submitErrors: [network]));
      n.toggle(1);
      n.toggle(2);
      remote.mineValue = [1];
      expect((await n.submit()).ok, isFalse);
    });
  });

  group('홈 카드의 값', () {
    test('처음에는 확인 중이고, 받으면 낸 조 수(중복 없이)가 된다', () async {
      final r = FakeAvailabilityRemote()..mineValue = [1, 2, 2];
      final s = AvailabilitySummaryNotifier(r);
      addTearDown(s.dispose);
      expect(s.state.phase, SummaryPhase.checking);
      await s.load();
      expect(s.state.phase, SummaryPhase.ready);
      expect(s.state.count, 2);
      expect(s.state.submitted, isTrue);
    });

    test('아무것도 안 냈으면 submitted가 아니다', () async {
      final s = AvailabilitySummaryNotifier(FakeAvailabilityRemote());
      addTearDown(s.dispose);
      await s.load();
      expect(s.state.count, 0);
      expect(s.state.submitted, isFalse);
    });

    test('처음 받지 못하면 실패이다 (안 냈다고 단정하지 않는다: count가 없다)', () async {
      final s = AvailabilitySummaryNotifier(
        FakeAvailabilityRemote(mineError: network),
      );
      addTearDown(s.dispose);
      await s.load();
      expect(s.state.phase, SummaryPhase.failed);
      expect(s.state.count, isNull);
      expect(s.state.submitted, isFalse);
    });

    test('보던 값이 있으면 다시 받다가 실패해도 그대로 둔다', () async {
      final r = FakeAvailabilityRemote()..mineValue = [1];
      final s = AvailabilitySummaryNotifier(r);
      addTearDown(s.dispose);
      await s.load();
      r.mineError = network;
      await s.load(silent: true);
      expect(s.state.phase, SummaryPhase.ready);
      expect(s.state.count, 1);
    });

    test('실패한 뒤 다시 시도해 받으면 값이 된다', () async {
      final r = FakeAvailabilityRemote(mineError: network);
      final s = AvailabilitySummaryNotifier(r);
      addTearDown(s.dispose);
      await s.load();
      r.mineError = null;
      r.mineValue = [3];
      await s.load();
      expect(s.state.count, 1);
    });

    test('방금 제출한 결과를 바로 반영한다', () async {
      final s = AvailabilitySummaryNotifier(FakeAvailabilityRemote());
      addTearDown(s.dispose);
      s.setSubmitted(4);
      expect(s.state.submitted, isTrue);
      expect(s.state.count, 4);
    });
  });
}
