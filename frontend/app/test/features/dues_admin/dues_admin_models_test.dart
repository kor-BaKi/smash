import 'dart:io';

import 'package:app/dev/screens/fake_dues_admin.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/semester_admin/semester_admin_models.dart';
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

  test('새 409 두 가지는 겹침과 다른 종류다', () {
    expect(
      duesErrorKindOf(http(409, 'MEMBER_NOT_ACTIVE')),
      DuesErrorKind.notActive,
    );
    expect(
      duesErrorKindOf(http(409, 'REMINDER_ALREADY_SENT')),
      DuesErrorKind.alreadySent,
    );
  });

  test('납부 상태: 서버가 시작했다고 해야 걷는 중이고, 기한 당일까지 걷는 중이다', () {
    final [before, collecting, _] = fakeDuesRounds();
    expect(before.payPhaseAt(fakeDuesToday), DuesPayPhase.before);
    expect(collecting.payPhaseAt(collecting.due), DuesPayPhase.collecting);
    expect(collecting.payPhaseAt(d(2026, 12, 29)), DuesPayPhase.overdue);
  });

  Map<String, Object?> json({
    Map<String, Object?> round = const {},
    List<Object?>? groups,
    List<Object?>? members,
  }) => {
    'id': 2,
    'name': '12월 회비',
    'startDate': '2026-12-01',
    'endDate': '2026-12-31',
    'dueDate': '2026-12-28',
    'baseFee': 5000,
    'perSessionFee': 2000,
    'amounts': [
      {'dayOfWeek': 'MON', 'sessionCount': 4, 'amount': 13000},
    ],
    'totalExpectedAmount': 26000,
    'groups':
        groups ??
        [
          {
            'groupId': 1,
            'dayOfWeek': 'MON',
            'timeSlot': 'SLOT_13_15',
            'memberCount': 2,
            'expectedAmount': 26000,
            'checkedCount': 1,
            'confirmedCount': 0,
          },
        ],
    'members':
        members ??
        [
          {
            'userId': 1,
            'name': '부원001',
            'studentNo': '00000001',
            'groupId': 1,
            'level': 'OPENED',
            'revertedAt': null,
          },
        ],
    ...round,
  };

  test('납부 시작일을 주지 않는 옛 서버의 회차는 이미 걷는 중으로 읽는다', () {
    final old = DuesRound.tryFromJson(json())!;
    expect(old.payStart, isNull);
    expect(old.collectionStarted, isTrue);
    final fresh = DuesRound.tryFromJson(
      json(round: {'payStartDate': '2026-12-26', 'collectionStarted': false}),
    )!;
    expect(fresh.payStart, d(2026, 12, 26));
    expect(fresh.collectionStarted, isFalse);
  });

  test('상세: 체크된 금액은 인원 × 요일 금액이고, 하나라도 못 읽으면 어긋난 응답이다', () {
    final detail = DuesRoundDetail.tryFromJson(json())!;
    expect(detail.groups.single.checkedAmount, 13000);
    expect(detail.members.single.level.name, 'opened');
    expect(DuesRoundDetail.tryFromJson(json(groups: [{}])), isNull);
    expect(DuesRoundDetail.tryFromJson(json(members: [{}])), isNull);
  });

  test('부원의 이름과 학번은 글자로 바꿔도 나오지 않는다', () {
    final m = fakeDuesMembers().first;
    expect('$m', isNot(contains(m.name)));
    expect('$m', isNot(contains(m.studentNo)));
  });

  group('다음 회비 기간 카드', () {
    // 마지막 회차는 12월 31일에 끝나고, 다음 학기는 3월 2일 ~ 6월 18일이다
    final rounds = fakeDuesRounds().skip(1).toList();
    DuesNextRound? at(
      DateTime today, {
      List<DuesRound>? list,
      List<AdminSemester>? semesters,
    }) => DuesNextRound.of(
      rounds: list ?? rounds,
      semesters: semesters ?? fakeSemesters(),
      today: today,
    );

    test('끝나기 7일 전부터 보이고 8일 전에는 안 보인다. 끝난 뒤에도 보인다', () {
      expect(at(d(2026, 12, 23)), isNull);
      expect(at(d(2026, 12, 24)), isNotNull);
      expect(at(d(2026, 12, 31))!.ended, isFalse);
      expect(at(d(2027, 3, 2))!.ended, isTrue);
      expect(at(d(2026, 12, 24))!.last.id, 2);
    });

    test('다음 회차가 있거나 회차가 하나도 없으면 안 보인다', () {
      expect(at(d(2026, 12, 30), list: fakeDuesRounds()), isNull);
      expect(at(d(2026, 12, 30), list: const []), isNull);
    });

    test('마지막 회차 뒤로 남은 학기 날짜가 없으면 안 보이고, 학기가 0개면 보인다', () {
      final only = [fakeSemesters()[2]];
      expect(at(d(2026, 12, 30), semesters: only), isNull);
      expect(at(d(2026, 12, 30), semesters: const []), isNotNull);
      // 회차 뒤로 학기 날짜가 있었지만 그것도 지났다
      final november = [fakeDuesRounds()[2]];
      expect(at(d(2026, 12, 1), list: november, semesters: only), isNotNull);
      expect(at(d(2027, 1, 5), list: november, semesters: only), isNull);
    });

    test('방학에는 다음 학기 시작 14일 전부터 보이고 15일 전에는 안 보인다', () {
      expect(at(d(2027, 1, 1)), isNull, reason: '종강 다음 날');
      expect(at(d(2027, 2, 15)), isNull, reason: '15일 전');
      expect(at(d(2027, 2, 16)), isNotNull, reason: '14일 전');
      expect(at(d(2027, 3, 1)), isNotNull, reason: '개강 전날');
      expect(at(d(2027, 2, 15), semesters: const []), isNotNull);
    });

    test('종강 당일과 개강 당일은 학기 중 조건을 따른다', () {
      final november = [fakeDuesRounds()[2]];
      expect(at(d(2026, 12, 31), list: november), isNotNull);
      expect(at(d(2027, 3, 2)), isNotNull);
      // 개강 당일에 마지막 회차가 8일 남았으면 안 보이고 7일 남았으면 보인다
      DuesRound until(DateTime end) => DuesRound(
        id: 9,
        name: '3월 회비',
        start: d(2027, 3, 2),
        end: end,
        due: d(2027, 3, 5),
        baseFee: 5000,
        perSessionFee: 2000,
        amounts: const [],
      );
      expect(at(d(2027, 3, 2), list: [until(d(2027, 3, 10))]), isNull);
      expect(at(d(2027, 3, 2), list: [until(d(2027, 3, 9))]), isNotNull);
    });
  });
}
