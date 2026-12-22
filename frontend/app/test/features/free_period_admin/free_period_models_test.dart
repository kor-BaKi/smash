import 'package:app/features/free_period_admin/free_period_messages.dart';
import 'package:app/features/free_period_admin/free_period_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// 자유활동 기간의 계산: 오늘 기준 분류(경계), 날수, 겹침(양끝 포함), 입력 사전 검사, 날짜 표기, 오류 종류
void main() {
  setUpAll(() => initializeDateFormatting('ko_KR', null));

  DateTime d(int y, int m, int day) => DateTime(y, m, day);
  FreePeriod p(int id, DateTime s, DateTime e) =>
      FreePeriod(id: id, start: s, end: e);
  final today = d(2026, 12, 22);

  group('오늘 기준 분류', () {
    test('종료일이 오늘이면 진행 중이다 (경계)', () {
      expect(
        periodKindOf(p(1, d(2026, 12, 15), d(2026, 12, 22)), today),
        PeriodKind.ongoing,
      );
    });

    test('종료일이 어제이면 지난 기간이다 (경계)', () {
      expect(
        periodKindOf(p(1, d(2026, 12, 10), d(2026, 12, 21)), today),
        PeriodKind.past,
      );
    });

    test('시작일이 오늘이면 진행 중이다. 시작일이 내일이면 예정이다 (경계)', () {
      expect(
        periodKindOf(p(1, d(2026, 12, 22), d(2026, 12, 25)), today),
        PeriodKind.ongoing,
      );
      expect(
        periodKindOf(p(1, d(2026, 12, 23), d(2026, 12, 25)), today),
        PeriodKind.upcoming,
      );
    });

    test('하루짜리 기간: 오늘이면 진행 중, 어제면 지난 기간, 내일이면 예정', () {
      expect(
        periodKindOf(p(1, d(2026, 12, 22), d(2026, 12, 22)), today),
        PeriodKind.ongoing,
      );
      expect(
        periodKindOf(p(1, d(2026, 12, 21), d(2026, 12, 21)), today),
        PeriodKind.past,
      );
      expect(
        periodKindOf(p(1, d(2026, 12, 23), d(2026, 12, 23)), today),
        PeriodKind.upcoming,
      );
    });

    test('오늘에 시각이 붙어 있어도 날짜로만 본다', () {
      expect(
        periodKindOf(
          p(1, d(2026, 12, 15), d(2026, 12, 22)),
          DateTime(2026, 12, 22, 23, 59),
        ),
        PeriodKind.ongoing,
      );
    });

    test('구역 나누기: 진행 중과 예정은 시작일 순서, 지난 기간은 최근 것이 위이다', () {
      final s = PeriodSections.of([
        p(1, d(2026, 9, 1), d(2026, 9, 7)),
        p(2, d(2026, 11, 2), d(2026, 11, 8)),
        p(3, d(2027, 3, 1), d(2027, 3, 7)),
        p(4, d(2027, 1, 4), d(2027, 1, 10)),
        p(5, d(2026, 12, 20), d(2026, 12, 27)),
      ], today);
      expect(s.ongoing.map((e) => e.id), [5]);
      expect(s.upcoming.map((e) => e.id), [4, 3]);
      expect(s.past.map((e) => e.id), [2, 1]);
      expect(s.isEmpty, isFalse);
      expect(PeriodSections.of(const [], today).isEmpty, isTrue);
    });
  });

  group('날수와 겹침', () {
    test('날수는 양끝을 포함한다', () {
      expect(p(1, d(2026, 12, 24), d(2026, 12, 24)).days, 1);
      expect(p(1, d(2026, 12, 24), d(2026, 12, 31)).days, 8);
      expect(p(1, d(2026, 12, 30), d(2027, 1, 2)).days, 4, reason: '해를 넘겨도 맞다');
    });

    test('겹침은 양끝 포함이다: 감싸기, 걸치기, 하루 맞닿기, 같음은 겹치고 하루 떨어지면 아니다', () {
      bool o(DateTime a, DateTime b, DateTime c, DateTime e) =>
          periodsOverlap(a, b, c, e);
      final s = d(2026, 6, 10);
      final e = d(2026, 6, 20);
      expect(
        o(d(2026, 6, 1), d(2026, 6, 30), s, e),
        isTrue,
        reason: '새 기간이 감싼다',
      );
      expect(
        o(d(2026, 6, 12), d(2026, 6, 15), s, e),
        isTrue,
        reason: '기존이 감싼다',
      );
      expect(o(d(2026, 6, 1), d(2026, 6, 15), s, e), isTrue, reason: '앞쪽에 걸친다');
      expect(o(d(2026, 6, 15), d(2026, 7, 5), s, e), isTrue, reason: '뒤쪽에 걸친다');
      expect(
        o(d(2026, 6, 20), d(2026, 6, 30), s, e),
        isTrue,
        reason: '끝날 하루만 맞닿는다',
      );
      expect(
        o(d(2026, 6, 1), d(2026, 6, 10), s, e),
        isTrue,
        reason: '시작일 하루만 맞닿는다',
      );
      expect(o(s, e, s, e), isTrue);
      expect(o(d(2026, 6, 1), d(2026, 6, 9), s, e), isFalse, reason: '하루 앞');
      expect(o(d(2026, 6, 21), d(2026, 6, 30), s, e), isFalse, reason: '하루 뒤');
    });
  });

  group('입력 사전 검사 (서버가 최종 판정)', () {
    PeriodInputProblem check(
      DateTime s,
      DateTime e, [
      List<FreePeriod> others = const [],
    ]) => checkPeriodInput(start: s, end: e, today: today, others: others);

    test('정상: 없음', () {
      expect(check(d(2026, 12, 28), d(2026, 12, 31)), PeriodInputProblem.none);
    });

    test('종료일이 시작일보다 앞이면 endBeforeStart이다. 같은 날은 괜찮다', () {
      expect(
        check(d(2026, 12, 30), d(2026, 12, 28)),
        PeriodInputProblem.endBeforeStart,
      );
      expect(check(d(2026, 12, 28), d(2026, 12, 28)), PeriodInputProblem.none);
    });

    test('종료일이 오늘보다 이전이면 endInPast이다. 오늘은 괜찮다 (경계)', () {
      expect(
        check(d(2026, 12, 10), d(2026, 12, 21)),
        PeriodInputProblem.endInPast,
      );
      expect(check(d(2026, 12, 10), d(2026, 12, 22)), PeriodInputProblem.none);
    });

    test('이미 있는 기간과 겹치면 overlaps이다 (하루 맞닿음 포함, 하루 떨어지면 아님)', () {
      final others = [p(1, d(2027, 1, 4), d(2027, 1, 10))];
      expect(
        check(d(2027, 1, 10), d(2027, 1, 15), others),
        PeriodInputProblem.overlaps,
      );
      expect(
        check(d(2026, 12, 30), d(2027, 1, 4), others),
        PeriodInputProblem.overlaps,
      );
      expect(
        check(d(2026, 12, 30), d(2027, 1, 3), others),
        PeriodInputProblem.none,
      );
      expect(
        check(d(2027, 1, 11), d(2027, 1, 15), others),
        PeriodInputProblem.none,
      );
    });

    test('순서 오류가 지난 날짜와 겹침보다 먼저 보인다', () {
      expect(
        check(d(2026, 12, 20), d(2026, 12, 10), [
          p(1, d(2026, 12, 1), d(2026, 12, 30)),
        ]),
        PeriodInputProblem.endBeforeStart,
      );
    });

    test('문구: 문제마다 정해진 문구이고 없음은 null이다', () {
      expect(FreePeriodMessages.forProblem(PeriodInputProblem.none), isNull);
      expect(
        FreePeriodMessages.forProblem(PeriodInputProblem.endBeforeStart),
        '종료일은 시작일 이후로 골라 주세요.',
      );
      expect(
        FreePeriodMessages.forProblem(PeriodInputProblem.endInPast),
        '지난 날짜로는 만들 수 없어요.',
      );
      expect(
        FreePeriodMessages.forProblem(PeriodInputProblem.overlaps),
        '이미 있는 자유활동 기간과 겹쳐요.',
      );
    });
  });

  group('날짜 표기', () {
    test('올해는 "12월 24일 (목)", 올해가 아니면 연도가 붙는다 (오늘은 서버의 오늘)', () {
      expect(
        periodDateLabel(d(2026, 12, 24), today).replaceAll('\u00A0', ' '),
        '12월 24일 (목)',
      );
      expect(
        periodDateLabel(d(2027, 1, 5), today).replaceAll('\u00A0', ' '),
        '2027년 1월 5일 (화)',
      );
    });

    test('날짜 안의 공백은 줄바꿈이 없는 공백이다', () {
      expect(periodDateLabel(d(2026, 12, 24), today), contains('\u00A0'));
    });
  });

  group('서버 응답 읽기', () {
    test('모양이 맞으면 기간이고 어긋나면 null이다', () {
      expect(
        FreePeriod.tryFromJson({
          'id': 3,
          'startDate': '2026-12-24',
          'endDate': '2026-12-31',
        })!.days,
        8,
      );
      expect(
        FreePeriod.tryFromJson({
          'id': 3,
          'startDate': 'x',
          'endDate': '2026-12-31',
        }),
        isNull,
      );
      expect(
        FreePeriod.tryFromJson({
          'startDate': '2026-12-24',
          'endDate': '2026-12-31',
        }),
        isNull,
      );
    });
  });

  group('오류 종류 (서버 코드와 상태로 가르고 문구는 앱 문구)', () {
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

    test('코드별로 종류가 맞다', () {
      expect(
        freePeriodErrorKindOf(http(400, 'INVALID_INPUT')),
        FreePeriodErrorKind.invalid,
      );
      expect(
        freePeriodErrorKindOf(http(409, 'OVERLAPPING_PERIOD')),
        FreePeriodErrorKind.overlap,
      );
      expect(
        freePeriodErrorKindOf(http(404, 'RESOURCE_NOT_FOUND')),
        FreePeriodErrorKind.notFound,
      );
      expect(
        freePeriodErrorKindOf(http(404, 'X')),
        FreePeriodErrorKind.notFound,
        reason: '아직 배포 전 서버의 404',
      );
      expect(
        freePeriodErrorKindOf(http(500, 'SERVER_ERROR')),
        FreePeriodErrorKind.failed,
      );
      expect(
        freePeriodErrorKindOf(http(405, 'METHOD_NOT_ALLOWED')),
        FreePeriodErrorKind.failed,
      );
      expect(
        freePeriodErrorKindOf(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionTimeout,
          ),
        ),
        FreePeriodErrorKind.unknownOutcome,
      );
    });

    test('문구: 쓰기 종류에 따라 실패 문구가 다르고 서버 문구는 없다', () {
      String m(FreePeriodErrorKind k, FreePeriodOp op) =>
          FreePeriodMessages.forError(k, op);
      expect(
        m(FreePeriodErrorKind.invalid, FreePeriodOp.save),
        '날짜를 확인해 주세요. 종료일은 시작일 이후, 오늘 이후여야 해요.',
      );
      expect(
        m(FreePeriodErrorKind.overlap, FreePeriodOp.save),
        '이미 있는 자유활동 기간과 겹쳐요.',
      );
      expect(
        m(FreePeriodErrorKind.notFound, FreePeriodOp.delete),
        '기간을 찾을 수 없어요. 새로 고침해 주세요.',
      );
      expect(
        m(FreePeriodErrorKind.failed, FreePeriodOp.save),
        '저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        m(FreePeriodErrorKind.failed, FreePeriodOp.delete),
        '삭제하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        m(FreePeriodErrorKind.unknownOutcome, FreePeriodOp.save),
        '저장됐는지 확인하지 못했어요.',
      );
      expect(
        m(FreePeriodErrorKind.unknownOutcome, FreePeriodOp.delete),
        '삭제됐는지 확인하지 못했어요.',
      );
    });
  });
}
