import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/semester_admin/semester_admin_messages.dart';
import 'package:app/features/semester_admin/semester_admin_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 학기 일정의 상태: 불러오기(서버의 오늘), 쓰기 뒤 다시 받기, 코드별 오류, 결과를 알 수 없는 오류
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

  Future<(SemesterAdminNotifier, FakeSemesterAdminRemote)> loaded([
    FakeSemesterAdminRemote? r,
  ]) async {
    final remote = r ?? FakeSemesterAdminRemote();
    final n = SemesterAdminNotifier(remote);
    await n.load();
    return (n, remote);
  }

  group('불러오기', () {
    test('목록과 서버의 오늘을 받는다', () async {
      final (n, _) = await loaded();
      expect(n.state.phase, SemesterAdminPhase.ready);
      expect(n.state.semesters.length, 4);
      expect(n.state.today, fakeSemesterToday);
      expect(n.state.sections.ongoing.length, 1);
    });

    test('서버의 오늘을 읽지 못하면 앱 시계로 대신하지 않고 실패로 본다', () async {
      final (n, _) = await loaded(FakeSemesterAdminRemote(noDateHeader: true));
      expect(n.state.phase, SemesterAdminPhase.failed);
      expect(n.state.today, isNull);
    });

    test('실패하면 failed이고 다시 시도하면 ready가 된다', () async {
      final r = FakeSemesterAdminRemote(fetchErrors: [network]);
      final n = SemesterAdminNotifier(r);
      await n.load();
      expect(n.state.phase, SemesterAdminPhase.failed);
      await n.load();
      expect(n.state.phase, SemesterAdminPhase.ready);
    });

    test('조용한 새로 고침이 실패해도 보이던 목록은 그대로다', () async {
      final (n, r) = await loaded();
      r.fetchErrors.add(network);
      await n.refresh();
      expect(n.state.phase, SemesterAdminPhase.ready);
      expect(n.state.semesters.length, 4);
    });
  });

  group('쓰기', () {
    test('추가: create 호출 뒤 목록을 다시 받아 새 학기가 들어 있다', () async {
      final (n, r) = await loaded();
      final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
      expect(result.ok, isTrue);
      expect(r.calls, ['fetch', 'create 2027-9-1 2027-12-18', 'fetch']);
      expect(n.state.semesters.length, 5);
    });

    test('수정: update 호출 뒤 그 학기의 날짜가 바뀐다', () async {
      final (n, r) = await loaded();
      final result = await n.update(3, d(2027, 3, 2), d(2027, 6, 30));
      expect(result.ok, isTrue);
      expect(r.calls.contains('update 3 2027-3-2 2027-6-30'), isTrue);
      expect(
        n.state.semesters.firstWhere((s) => s.id == 3).end,
        d(2027, 6, 30),
      );
    });

    test('삭제: delete 호출 뒤 그 학기가 빠진다', () async {
      final (n, r) = await loaded();
      final result = await n.delete(3);
      expect(result.ok, isTrue);
      expect(r.calls.contains('delete 3'), isTrue);
      expect(n.state.semesters.any((s) => s.id == 3), isFalse);
    });

    test('쓰기는 성공했는데 다시 받기가 실패하면 방금 처리한 결과를 목록에 반영한다', () async {
      final (n, r) = await loaded();
      r.fetchErrors.add(network);
      final result = await n.delete(3);
      expect(result.ok, isTrue);
      expect(n.state.semesters.any((s) => s.id == 3), isFalse);
    });
  });

  group('오류 (코드별)', () {
    for (final (status, code, kind) in [
      (400, 'INVALID_INPUT', SemesterErrorKind.invalid),
      (409, 'OVERLAPPING_PERIOD', SemesterErrorKind.overlap),
      (404, 'RESOURCE_NOT_FOUND', SemesterErrorKind.notFound),
      (500, 'X', SemesterErrorKind.failed),
    ]) {
      test('추가 $status $code → $kind이고 목록이 그대로다', () async {
        final (n, _) = await loaded(
          FakeSemesterAdminRemote(createErrors: [http(status, code)]),
        );
        final before = n.state.semesters.length;
        final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
        expect(result.ok, isFalse);
        expect(result.error, kind);
        expect(n.state.semesters.length, before);
      });
    }

    test('409이면 목록을 다시 받는다 (화면이 모르던 학기와 겹치는 경우를 알려 줄 수 있다)', () async {
      final (n, r) = await loaded(
        FakeSemesterAdminRemote(
          createErrors: [http(409, 'OVERLAPPING_PERIOD')],
        ),
      );
      final before = r.calls.where((c) => c == 'fetch').length;
      final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
      expect(result.error, SemesterErrorKind.overlap);
      expect(r.calls.where((c) => c == 'fetch').length, before + 1);
      expect(n.state.semesters.length, 4);
    });

    test('404이면 목록을 다시 받는다 (이미 지워진 학기가 사라진다)', () async {
      final (n, r) = await loaded(
        FakeSemesterAdminRemote(
          deleteErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      r.semesters = [
        for (final s in r.semesters)
          if (s.id != 3) s,
      ];
      final result = await n.delete(3);
      expect(result.error, SemesterErrorKind.notFound);
      expect(r.calls.where((c) => c == 'fetch').length, 2);
      expect(n.state.semesters.any((s) => s.id == 3), isFalse);
    });
  });

  group('결과를 알 수 없는 오류 (연결 끊김)', () {
    test('추가: 서버에 같은 학기가 있으면 성공으로 본다', () async {
      final (n, _) = await loaded(
        FakeSemesterAdminRemote(createErrors: [network], applyOnError: true),
      );
      final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
      expect(result.ok, isTrue);
      expect(n.state.semesters.length, 5);
    });

    test('추가: 서버에 없으면 실패 문구(failed)이다', () async {
      final (n, _) = await loaded(
        FakeSemesterAdminRemote(createErrors: [network]),
      );
      final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
      expect(result.error, SemesterErrorKind.failed);
    });

    test('수정: 서버에 같은 날짜로 바뀌어 있으면 성공이고, 아니면 실패이다', () async {
      var (n, _) = await loaded(
        FakeSemesterAdminRemote(updateErrors: [network], applyOnError: true),
      );
      expect((await n.update(3, d(2027, 3, 2), d(2027, 6, 30))).ok, isTrue);
      (n, _) = await loaded(FakeSemesterAdminRemote(updateErrors: [network]));
      expect(
        (await n.update(3, d(2027, 3, 2), d(2027, 6, 30))).error,
        SemesterErrorKind.failed,
      );
    });

    test('삭제: 서버에 그 학기가 없으면 성공이고, 있으면 실패이다', () async {
      var (n, _) = await loaded(
        FakeSemesterAdminRemote(deleteErrors: [network], applyOnError: true),
      );
      expect((await n.delete(3)).ok, isTrue);
      (n, _) = await loaded(FakeSemesterAdminRemote(deleteErrors: [network]));
      expect((await n.delete(3)).error, SemesterErrorKind.failed);
    });

    test('다시 받지도 못하면 "확인하지 못했어요" 종류이다', () async {
      final r = FakeSemesterAdminRemote(createErrors: [network]);
      final n = SemesterAdminNotifier(r);
      await n.load();
      r.fetchErrors.add(network);
      final result = await n.add(d(2027, 9, 1), d(2027, 12, 18));
      expect(result.error, SemesterErrorKind.unknownOutcome);
      expect(
        SemesterAdminMessages.forError(result.error!, SemesterOp.save),
        SemesterAdminMessages.saveUnknown,
      );
    });
  });
}
