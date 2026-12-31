import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/semester_admin/semester_admin_messages.dart';
import 'package:app/features/semester_admin/semester_admin_models.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// 학기 모델: 응답 읽기, 구역 나누기(서버 상태 기준), 사전 검사(시작일은 과거도 됨), 겹침, 오류 종류, 홈 학기 정보
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR', null));

  DateTime d(int y, int m, int day) => DateTime(y, m, day);
  AdminSemester s(int id, DateTime a, DateTime b, SemesterStatus st) =>
      AdminSemester(id: id, start: a, end: b, status: st);

  DioException http(int status, [String? code]) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'success': false,
        'error': {'code': ?code, 'message': '서버 문구'},
      },
    ),
  );

  group('AdminSemester.tryFromJson', () {
    test('서버 응답 한 항목을 읽는다 (상태 세 가지)', () {
      for (final (raw, status) in [
        ('UPCOMING', SemesterStatus.upcoming),
        ('ONGOING', SemesterStatus.ongoing),
        ('ENDED', SemesterStatus.ended),
      ]) {
        final x = AdminSemester.tryFromJson({
          'id': 3,
          'startDate': '2026-09-01',
          'endDate': '2026-12-18',
          'status': raw,
        });
        expect(x!.id, 3);
        expect(x.start, d(2026, 9, 1));
        expect(x.end, d(2026, 12, 18));
        expect(x.status, status);
      }
    });

    test('모양이 어긋나면 null이다 (id, 날짜, 상태)', () {
      for (final bad in <Map<String, dynamic>>[
        {
          'id': 'x',
          'startDate': '2026-09-01',
          'endDate': '2026-12-18',
          'status': 'ENDED',
        },
        {
          'id': 1,
          'startDate': 'oops',
          'endDate': '2026-12-18',
          'status': 'ENDED',
        },
        {'id': 1, 'startDate': '2026-09-01', 'status': 'ENDED'},
        {
          'id': 1,
          'startDate': '2026-09-01',
          'endDate': '2026-12-18',
          'status': 'WHATEVER',
        },
        {'id': 1, 'startDate': '2026-09-01', 'endDate': '2026-12-18'},
      ]) {
        expect(AdminSemester.tryFromJson(bad), isNull, reason: '$bad');
      }
    });

    test('저장 응답에 상태가 없으면 fallback으로 읽는다', () {
      final x = AdminSemester.tryFromSaved({
        'id': 3,
        'startDate': '2026-09-01',
        'endDate': '2026-12-18',
      }, fallback: SemesterStatus.upcoming);
      expect(x!.status, SemesterStatus.upcoming);
    });

    test('날수는 양끝을 포함해서 센다, 지난 학기만 고칠 수 없다', () {
      expect(
        s(1, d(2026, 12, 1), d(2026, 12, 1), SemesterStatus.ongoing).days,
        1,
      );
      expect(
        s(1, d(2026, 12, 1), d(2026, 12, 31), SemesterStatus.ongoing).days,
        31,
      );
      expect(
        s(1, d(2026, 1, 1), d(2026, 2, 1), SemesterStatus.ended).editable,
        isFalse,
      );
      expect(
        s(1, d(2027, 1, 1), d(2027, 2, 1), SemesterStatus.upcoming).editable,
        isTrue,
      );
    });
  });

  test('구역: 서버의 상태로 나누고, 진행 중과 예정은 시작일 순, 지난 학기는 최근이 위이다', () {
    final sections = SemesterSections.of(fakeSemesters());
    expect(sections.ongoing.map((x) => x.id), [2]);
    expect(sections.upcoming.map((x) => x.id), [3]);
    expect(sections.ended.map((x) => x.id), [1, 4]);
    expect(sections.isEmpty, isFalse);
    expect(SemesterSections.of(const []).isEmpty, isTrue);
  });

  group('checkSemesterInput (오늘 = 2026-12-22)', () {
    final today = d(2026, 12, 22);
    final others = [
      s(3, d(2027, 3, 2), d(2027, 6, 18), SemesterStatus.upcoming),
      s(1, d(2026, 3, 2), d(2026, 6, 19), SemesterStatus.ended),
    ];
    SemesterInputProblem check(DateTime a, DateTime b) =>
        checkSemesterInput(start: a, end: b, today: today, others: others);

    test('시작일은 과거여도 된다 (이미 시작한 학기를 늦게 등록)', () {
      expect(check(d(2026, 9, 1), d(2026, 12, 31)), SemesterInputProblem.none);
    });

    test('종강일이 시작일보다 앞이면 안 된다 (같은 날은 된다)', () {
      expect(
        check(d(2027, 9, 2), d(2027, 9, 1)),
        SemesterInputProblem.endBeforeStart,
      );
      expect(check(d(2027, 9, 1), d(2027, 9, 1)), SemesterInputProblem.none);
    });

    test('종강일이 오늘 이전이면 안 된다 (오늘은 된다)', () {
      expect(
        check(d(2026, 9, 1), d(2026, 12, 21)),
        SemesterInputProblem.endInPast,
      );
      expect(check(d(2026, 9, 1), d(2026, 12, 22)), SemesterInputProblem.none);
    });

    test('다른 학기와 하루만 맞닿아도 겹친다, 하루 떨어지면 겹치지 않는다', () {
      expect(
        check(d(2027, 6, 18), d(2027, 9, 1)),
        SemesterInputProblem.overlaps,
      );
      expect(check(d(2027, 6, 19), d(2027, 9, 1)), SemesterInputProblem.none);
      expect(
        check(d(2027, 1, 1), d(2027, 3, 2)),
        SemesterInputProblem.overlaps,
      );
      expect(check(d(2027, 1, 1), d(2027, 3, 1)), SemesterInputProblem.none);
    });

    test('겹치는 학기가 여럿이면 가장 앞선 학기를 알린다', () {
      final found = overlappingSemester(d(2026, 1, 1), d(2027, 12, 31), others);
      expect(found!.id, 1);
      expect(overlappingSemester(d(2028, 1, 1), d(2028, 2, 1), others), isNull);
    });

    test('검사 순서: 종강일이 시작일보다 앞이 먼저, 그 다음 지난 날짜, 겹침', () {
      expect(
        check(d(2026, 12, 30), d(2026, 12, 1)),
        SemesterInputProblem.endBeforeStart,
      );
    });
  });

  group('오류 종류 (코드와 연결 상태로 가른다)', () {
    test('400, 409 OVERLAPPING_PERIOD, 404, 그 밖의 서버 오류', () {
      expect(
        semesterErrorKindOf(http(400, 'INVALID_INPUT')),
        SemesterErrorKind.invalid,
      );
      expect(
        semesterErrorKindOf(http(409, 'OVERLAPPING_PERIOD')),
        SemesterErrorKind.overlap,
      );
      expect(
        semesterErrorKindOf(http(404, 'RESOURCE_NOT_FOUND')),
        SemesterErrorKind.notFound,
      );
      expect(semesterErrorKindOf(http(500)), SemesterErrorKind.failed);
      expect(semesterErrorKindOf(http(403)), SemesterErrorKind.failed);
      expect(semesterErrorKindOf(Exception('x')), SemesterErrorKind.failed);
    });

    test('연결 끊김과 시간 초과는 결과를 알 수 없다', () {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      ]) {
        expect(
          semesterErrorKindOf(
            DioException(
              requestOptions: RequestOptions(path: '/x'),
              type: type,
            ),
          ),
          SemesterErrorKind.unknownOutcome,
        );
      }
    });

    test('문구: 서버 문구는 쓰지 않고 코드별 앱 문구다, 겹침은 겹치는 학기를 알린다', () {
      final other = s(
        3,
        d(2027, 3, 2),
        d(2027, 6, 18),
        SemesterStatus.upcoming,
      );
      expect(
        SemesterAdminMessages.forError(
          SemesterErrorKind.overlap,
          SemesterOp.save,
          overlapping: other,
          today: d(2026, 12, 22),
        ),
        '이미 있는 학기(2027년 3월 2일 (화) ~ 2027년 6월 18일 (금))와 겹쳐요.',
      );
      expect(
        SemesterAdminMessages.forError(
          SemesterErrorKind.overlap,
          SemesterOp.save,
        ),
        SemesterAdminMessages.overlapsGeneric,
      );
      // 갤러리 상태(semester_admin_states.dart)가 글자로 가진 문구와 같다
      expect(
        SemesterAdminMessages.overlapsWith(other, d(2026, 12, 22)),
        '이미 있는 학기(2027년 3월 2일 (화) ~ 2027년 6월 18일 (금))와 겹쳐요.',
      );
      for (final kind in SemesterErrorKind.values) {
        for (final op in SemesterOp.values) {
          final m = SemesterAdminMessages.forError(kind, op);
          expect(m, isNot(contains('서버 문구')));
          expect(m.endsWith('요.'), isTrue, reason: '$kind $op: $m');
        }
      }
      expect(
        SemesterAdminMessages.forError(
          SemesterErrorKind.invalid,
          SemesterOp.delete,
        ),
        SemesterAdminMessages.invalidDelete,
      );
    });
  });

  group('SemesterCurrent (GET /semesters/current)', () {
    test('학기 중, 방학(다음 학기 있음/없음), 학기 0개를 읽는다', () {
      final inSem = SemesterCurrent.tryFromJson({
        'registered': true,
        'inSemester': true,
        'current': {'startDate': '2026-09-01', 'endDate': '2026-12-31'},
        'next': {'startDate': '2027-03-02', 'endDate': '2027-06-18'},
        'today': '2026-12-22',
      })!;
      expect(inSem.inSemester, isTrue);
      expect(inSem.current!.start, d(2026, 9, 1));
      expect(inSem.next!.end, d(2027, 6, 18));
      expect(inSem.today, d(2026, 12, 22));

      final vacation = SemesterCurrent.tryFromJson({
        'registered': true,
        'inSemester': false,
        'current': null,
        'next': null,
        'today': '2027-01-10',
      })!;
      expect(vacation.inSemester, isFalse);
      expect(vacation.current, isNull);
      expect(vacation.next, isNull);

      final none = SemesterCurrent.tryFromJson({
        'registered': false,
        'inSemester': true,
        'current': null,
        'next': null,
        'today': '2026-12-22',
      })!;
      expect(none.registered, isFalse);
      expect(none.inSemester, isTrue);
    });

    test('모양이 어긋나면 null이다 (필수 값 없음, 날짜 모양)', () {
      expect(SemesterCurrent.tryFromJson(null), isNull);
      expect(SemesterCurrent.tryFromJson({'registered': true}), isNull);
      expect(
        SemesterCurrent.tryFromJson({
          'registered': true,
          'inSemester': 'yes',
          'today': '2026-12-22',
        }),
        isNull,
      );
      expect(
        SemesterCurrent.tryFromJson({
          'registered': true,
          'inSemester': false,
          'today': 'bad',
        }),
        isNull,
      );
    });

    test('방학 문구: 다음 학기 날짜는 M월 D일이다, 없으면 정해지지 않았다고 알린다', () {
      expect(
        VacationMessages.nextStarts(d(2027, 3, 2)),
        '지금은 방학이에요. 다음 학기는 3월 2일에 시작해요.',
      );
      expect(
        VacationMessages.nextUnknown,
        '지금은 방학이에요. 다음 학기 일정은 아직 정해지지 않았어요.',
      );
    });
  });
}
