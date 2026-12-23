import 'dart:io';

import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day);

DioException http(int status, [String? code]) {
  final o = RequestOptions(path: '/x');
  return DioException(
    requestOptions: o,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: o,
      statusCode: status,
      data: code == null
          ? null
          : {
              'success': false,
              'error': {'code': code, 'message': '서버 문구'},
            },
    ),
  );
}

void main() {
  test('구역: 시작일과 끝일이 오늘이면 진행 중이고, 지난 회차는 최근 것이 위다', () {
    final r = fakeDuesRounds()[1];
    expect(r.stageAt(r.start), DuesRoundStage.ongoing);
    expect(r.stageAt(r.end), DuesRoundStage.ongoing);
    expect(r.stageAt(d(2026, 11, 30)), DuesRoundStage.upcoming);
    expect(r.stageAt(d(2027, 1, 1)), DuesRoundStage.past);
    final s = DuesRoundSections.of(fakeDuesRounds(), d(2027, 5, 1));
    expect(s.past.map((r) => r.id), [3, 2, 1]);
    expect(s.ongoing, isEmpty);
  });

  test('기간 검사: 100일 뒤까지 되고 101일 뒤는 안 된다. 오늘 끝나는 기간은 된다', () {
    final today = d(2026, 12, 23);
    DuesPeriodProblem check(DateTime a, DateTime b) =>
        checkDuesPeriod(start: a, end: b, today: today);
    expect(check(d(2027, 1, 1), d(2027, 4, 11)), DuesPeriodProblem.none);
    expect(check(d(2027, 1, 1), d(2027, 4, 12)), DuesPeriodProblem.tooLong);
    expect(
      check(d(2027, 1, 2), d(2027, 1, 1)),
      DuesPeriodProblem.endBeforeStart,
    );
    expect(check(d(2026, 12, 1), today), DuesPeriodProblem.none);
    expect(
      check(d(2026, 12, 1), d(2026, 12, 22)),
      DuesPeriodProblem.alreadyEnded,
    );
  });

  test('학기: 한 학기 안에 다 들어가야 안이고, 0개와 모름은 따로다', () {
    final all = fakeSemesters();
    expect(
      duesSemesterFit(all, d(2027, 3, 2), d(2027, 6, 18)),
      DuesSemesterFit.inside,
    );
    expect(
      duesSemesterFit(all, d(2026, 12, 30), d(2027, 3, 5)),
      DuesSemesterFit.outside,
    );
    expect(
      duesSemesterFit(const [], d(2027, 3, 2), d(2027, 3, 3)),
      DuesSemesterFit.noSemester,
    );
    expect(
      duesSemesterFit(null, d(2027, 3, 2), d(2027, 3, 3)),
      DuesSemesterFit.unknown,
    );
  });

  test('미리보기: 요일 하나라도 못 읽으면 어긋난 응답이다', () {
    Map<String, Object?> day(String name) => {
      'dayOfWeek': name,
      'sessionCount': 1,
      'amount': 7000,
      'dates': ['2027-04-01'],
      'freeDates': <String>[],
      'outOfSemesterDates': <String>[],
    };
    expect(
      DuesPreview.tryFromJson({
        'days': [day('FRI'), day('MON')],
      })!.days.map((x) => x.day),
      [DuesDay.mon, DuesDay.fri],
    );
    expect(
      DuesPreview.tryFromJson({
        'days': [day('MON'), day('SUN')],
      }),
      isNull,
    );
  });

  test('계좌: 등록 여부, 내 조가 맨 위, 번호 규칙', () {
    final list = fakeDuesAccounts(registered: 1).reversed.toList();
    final sorted = sortDuesAccounts(list, 6);
    expect(sorted.map((a) => a.groupId), [6, 1, 2, 3, 4, 5, 7, 8, 9, 10]);
    expect(sortDuesAccounts(list, null).first.groupId, 1);
    expect(list.where((a) => a.registered).length, 1);
    expect(isDuesAccountNumber('0000000'), isFalse);
    expect(isDuesAccountNumber('00000000'), isTrue);
    expect(isDuesAccountNumber('0' * 30), isTrue);
    expect(isDuesAccountNumber('0' * 31), isFalse);
    expect(isDuesAccountNumber('--------'), isFalse);
    expect(isDuesAccountNumber('0000 0000'), isFalse);
  });

  test('계좌번호와 예금주는 글자로 바꿔도 나오지 않는다', () {
    const input = DuesAccountInput(
      bankName: fakeDuesBank,
      accountNumber: fakeDuesNumber,
      accountHolder: fakeDuesHolder,
    );
    for (final text in ['$input', '${fakeDuesAccounts().first}']) {
      expect(text, isNot(contains(fakeDuesNumber)));
      expect(text, isNot(contains(fakeDuesHolder)));
    }
  });

  test('회비 관리 코드는 로그를 남기거나 기기에 저장하지 않고, 앱 시계를 쓰지 않는다', () {
    for (final f in Directory('lib/features/dues_admin').listSync()) {
      final code = (f as File)
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      for (final word in [
        'print(',
        'debugPrint',
        'log(',
        'SharedPreferences',
        'SecureStorage',
        'DateTime.now',
        'ErrorMessages.of(',
      ]) {
        expect(code, isNot(contains(word)), reason: '${f.path}: $word');
      }
    }
  });

  test('오류 종류: 코드와 상태로 가르고, 중간 서버 오류는 결과를 모르는 것이다', () {
    expect(duesErrorKindOf(http(400, 'INVALID_INPUT')), DuesErrorKind.invalid);
    expect(
      duesErrorKindOf(http(409, 'OVERLAPPING_PERIOD')),
      DuesErrorKind.overlap,
    );
    expect(
      duesErrorKindOf(http(404, 'RESOURCE_NOT_FOUND')),
      DuesErrorKind.notFound,
    );
    expect(duesErrorKindOf(http(500, 'SERVER_ERROR')), DuesErrorKind.failed);
    expect(duesErrorKindOf(http(504)), DuesErrorKind.unknownOutcome);
    expect(
      duesErrorKindOf(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.receiveTimeout,
        ),
      ),
      DuesErrorKind.unknownOutcome,
    );
    for (final k in DuesErrorKind.values) {
      for (final op in DuesOp.values) {
        expect(DuesAdminMessages.forError(k, op), isNot(contains('서버 문구')));
      }
    }
  });
}
