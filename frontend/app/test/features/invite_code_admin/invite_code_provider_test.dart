import 'package:app/dev/screens/fake_invite_code.dart';
import 'package:app/features/invite_code_admin/invite_code_messages.dart';
import 'package:app/features/invite_code_admin/invite_code_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 가입코드 상태: 불러오기, 만들기, 켜고 끄기(실패하면 되돌림), 코드별 오류, 결과를 알 수 없는 오류의 재확인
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

  Future<(InviteCodeNotifier, FakeInviteCodeRemote)> loaded([
    FakeInviteCodeRemote? r,
  ]) async {
    final remote = r ?? FakeInviteCodeRemote();
    final n = InviteCodeNotifier(remote);
    await n.load();
    return (n, remote);
  }

  group('불러오기', () {
    test('코드가 있으면 ready와 코드이고, 없으면 ready와 null이다', () async {
      final (n, _) = await loaded();
      expect(n.state.phase, InvitePhase.ready);
      expect(n.state.code!.code, fakeInviteCodeValue);
      final (n2, _) = await loaded(FakeInviteCodeRemote(codes: const []));
      expect(n2.state.phase, InvitePhase.ready);
      expect(n2.state.code, isNull);
    });

    test('실패하면 failed이고 다시 시도하면 ready가 된다', () async {
      final n = InviteCodeNotifier(
        FakeInviteCodeRemote(fetchErrors: [network]),
      );
      await n.load();
      expect(n.state.phase, InvitePhase.failed);
      await n.load();
      expect(n.state.phase, InvitePhase.ready);
    });

    test('조용한 새로 고침이 실패해도 보이던 코드는 그대로이다', () async {
      final (n, r) = await loaded();
      r.fetchErrors.add(network);
      await n.refresh();
      expect(n.state.phase, InvitePhase.ready);
      expect(n.state.code!.code, fakeInviteCodeValue);
    });
  });

  group('만들기', () {
    test('코드가 없을 때 만들면 새 코드가 생긴다', () async {
      final (n, r) = await loaded(FakeInviteCodeRemote(codes: const []));
      final result = await n.create();
      expect(result.ok, isTrue);
      expect(n.state.code!.code, fakeNewInviteCodes.first);
      expect(r.calls, ['fetch', 'create', 'fetch']);
    });

    test('다시 만들면 코드가 바뀌고 꺼 둔 코드도 켜진다', () async {
      final (n, _) = await loaded(
        FakeInviteCodeRemote(codes: [fakeInviteCode(active: false)]),
      );
      await n.create();
      expect(n.state.code!.code, fakeNewInviteCodes.first);
      expect(n.state.code!.isActive, isTrue);
    });

    test('쓰는 중에는 다시 만들 수 없고(ignored) 코드를 받기 전에도 할 수 없다', () async {
      final n = InviteCodeNotifier(FakeInviteCodeRemote());
      expect((await n.create()).ignored, isTrue);
    });

    test('실패하면 error가 남고 코드는 그대로이다. 새 시도에서 지워진다', () async {
      final (n, _) = await loaded(
        FakeInviteCodeRemote(createErrors: [http(500, 'SERVER_ERROR')]),
      );
      final result = await n.create();
      expect(result.error!.kind, InviteErrorKind.failed);
      expect(n.state.error!.message, '가입코드를 만들지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      expect(n.state.code!.code, fakeInviteCodeValue);
      await n.create();
      expect(n.state.error, isNull);
    });

    test('새 시도를 시작하는 순간 이전 오류 문구가 지워진다 (요청이 끝나기 전에도)', () async {
      final (n, r) = await loaded(
        FakeInviteCodeRemote(createErrors: [http(500, 'SERVER_ERROR')]),
      );
      await n.create();
      expect(n.state.error, isNotNull);
      r.hangWrite = true;
      n.create();
      await Future<void>.delayed(Duration.zero);
      expect(n.state.busy, InviteBusy.creating);
      expect(n.state.error, isNull);
    });

    test('결과를 알 수 없을 때: 서버 코드가 바뀌어 있으면 성공, 그대로면 실패', () async {
      final (n, _) = await loaded(
        FakeInviteCodeRemote(createErrors: [network], applyOnError: true),
      );
      expect((await n.create()).ok, isTrue);
      expect(n.state.code!.code, fakeNewInviteCodes.first);
      final (n2, _) = await loaded(
        FakeInviteCodeRemote(createErrors: [network]),
      );
      expect((await n2.create()).error!.kind, InviteErrorKind.failed);
      expect(n2.state.code!.code, fakeInviteCodeValue);
    });

    test('결과를 알 수 없고 다시 받지도 못하면 "확인하지 못했어요" 종류이다', () async {
      final (n, r) = await loaded(
        FakeInviteCodeRemote(createErrors: [network]),
      );
      r.fetchErrors.add(network);
      final result = await n.create();
      expect(result.error!.kind, InviteErrorKind.unknownOutcome);
      expect(result.error!.message, '저장됐는지 확인하지 못했어요.');
    });
  });

  group('켜고 끄기', () {
    test('끄면 서버에 {id, false}가 가고 상태가 꺼짐이 된다. 켜면 다시 켜짐이다', () async {
      final (n, r) = await loaded();
      expect((await n.setActive(false)).ok, isTrue);
      expect(r.calls, contains('setActive 1 false'));
      expect(n.state.code!.isActive, isFalse);
      expect(n.state.pendingActive, isNull);
      await n.setActive(true);
      expect(r.calls, contains('setActive 1 true'));
      expect(n.state.code!.isActive, isTrue);
    });

    test('요청이 가는 동안 스위치 값은 바라는 값으로 보인다', () async {
      final r = FakeInviteCodeRemote(hangWrite: true);
      final (n, _) = await loaded(r);
      n.setActive(false);
      await Future<void>.delayed(Duration.zero);
      expect(n.state.busy, InviteBusy.toggling);
      expect(n.state.shownActive, isFalse);
      expect(n.state.code!.isActive, isTrue);
    });

    test('실패하면 되돌린다(서버 값 그대로) 그리고 error가 남는다. 새 시도에서 지워진다', () async {
      final (n, _) = await loaded(
        FakeInviteCodeRemote(toggleErrors: [http(500, 'SERVER_ERROR')]),
      );
      final result = await n.setActive(false);
      expect(result.error!.kind, InviteErrorKind.failed);
      expect(n.state.shownActive, isTrue);
      expect(n.state.pendingActive, isNull);
      expect(n.state.error!.message, '상태를 바꾸지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      await n.setActive(false);
      expect(n.state.error, isNull);
      expect(n.state.shownActive, isFalse);
    });

    test('새 시도를 시작하는 순간 이전 오류 문구가 지워진다 (요청이 끝나기 전에도)', () async {
      final (n, r) = await loaded(
        FakeInviteCodeRemote(toggleErrors: [http(500, 'SERVER_ERROR')]),
      );
      await n.setActive(false);
      expect(n.state.error, isNotNull);
      r.hangWrite = true;
      n.setActive(false);
      await Future<void>.delayed(Duration.zero);
      expect(n.state.busy, InviteBusy.toggling);
      expect(n.state.error, isNull);
    });

    test('404이면 목록을 다시 받는다 (코드가 없어졌으면 없는 상태가 된다)', () async {
      final (n, r) = await loaded(
        FakeInviteCodeRemote(toggleErrors: [http(404, 'RESOURCE_NOT_FOUND')]),
      );
      r.codes = const [];
      final result = await n.setActive(false);
      expect(result.error!.kind, InviteErrorKind.notFound);
      expect(n.state.code, isNull);
      expect(r.calls.where((c) => c == 'fetch').length, 2);
    });

    test('결과를 알 수 없을 때: 서버가 바라는 값이면 성공, 아니면 실패', () async {
      final (n, _) = await loaded(
        FakeInviteCodeRemote(toggleErrors: [network], applyOnError: true),
      );
      expect((await n.setActive(false)).ok, isTrue);
      expect(n.state.code!.isActive, isFalse);
      final (n2, _) = await loaded(
        FakeInviteCodeRemote(toggleErrors: [network]),
      );
      expect((await n2.setActive(false)).error!.kind, InviteErrorKind.failed);
      expect(n2.state.shownActive, isTrue);
    });

    test('코드가 없거나 쓰는 중이면 아무것도 하지 않는다(ignored)', () async {
      final (n, r) = await loaded(FakeInviteCodeRemote(codes: const []));
      expect((await n.setActive(true)).ignored, isTrue);
      expect(r.calls, ['fetch']);
    });
  });
}
