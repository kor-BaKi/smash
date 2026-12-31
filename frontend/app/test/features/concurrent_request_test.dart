import 'dart:io';

import 'package:app/core/api/api_client.dart';
import 'package:app/core/error/error_messages.dart';
import 'package:app/features/activity_admin/activity_day_provider.dart';
import 'package:app/features/application_form/form_provider.dart'
    hide FormPhase;
import 'package:app/features/applications/application_detail_provider.dart';
import 'package:app/features/applications/application_widgets.dart';
import 'package:app/features/applications/applications_provider.dart';
import 'package:app/features/availability/availability_messages.dart';
import 'package:app/features/dues_admin/dues_admin_messages.dart';
import 'package:app/features/dues_member/dues_member_messages.dart';
import 'package:app/features/free_period_admin/free_period_messages.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:app/features/home/provider/calendar_events_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/invite_code_admin/invite_code_messages.dart';
import 'package:app/features/schedule_admin/schedule_messages.dart';
import 'package:app/features/semester_admin/semester_admin_messages.dart';
import 'package:app/features/settlement/settlement_provider.dart';
import 'package:app/features/transport/assign_provider.dart';
import 'package:app/features/waiting_members/waiting_member_models.dart';
import 'package:app/features/waiting_members/waiting_members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_http.dart';

/// 다른 요청과 겹쳤다는 서버의 답(409 CONCURRENT_REQUEST)은 어느 쓰기에서든 같은 안내이다.
/// 같은 409를 화면마다 다른 뜻(기간 겹침, 이미 부원, 이미 등록, 정산 있음)으로 읽으므로 그보다 먼저 확인해야 한다
void main() {
  const text = '다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.';

  Map<String, Object?> body(String code, [String message = '서버 문구']) => {
    'success': false,
    'error': {'code': code, 'message': message},
  };
  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody overlapped() => jsonResponse(409, body('CONCURRENT_REQUEST'));

  DioException error(int status, Object? data) {
    final options = RequestOptions(path: '/x');
    return DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: options,
        statusCode: status,
        data: data,
      ),
    );
  }

  final concurrent = error(409, body('CONCURRENT_REQUEST'));

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  /// 조회(GET)는 [get]이 답하고 쓰기는 모두 겹쳤다고 답한다. [get]이 null을 돌려주면 500이다
  FakeHttpAdapter serve([Object? Function(String path)? get]) {
    final http = FakeHttpAdapter((o) async {
      if (o.method != 'GET') return overlapped();
      final data = get?.call(o.path.split('/api/v1').last);
      return data == null ? jsonResponse(500, body('SERVER_ERROR')) : ok(data);
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  group('판정', () {
    test('409이면서 코드가 CONCURRENT_REQUEST일 때만이다', () {
      expect(ErrorMessages.isConcurrent(concurrent), isTrue);
      for (final other in <Object?>[
        error(409, body('OVERLAPPING_PERIOD')),
        error(409, null),
        error(400, body('CONCURRENT_REQUEST')),
        error(503, body('CONCURRENT_REQUEST')),
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionError,
        ),
        StateError('x'),
        null,
      ]) {
        expect(ErrorMessages.isConcurrent(other), isFalse, reason: '$other');
        expect(ErrorMessages.concurrentOr(other, '화면 문구'), '화면 문구');
      }
      expect(ErrorMessages.concurrentOr(concurrent, '화면 문구'), text);
    });

    test('중앙 문구도 서버 글이 무엇이든 앱의 문구이다', () {
      expect(ErrorMessages.of(concurrent), text);
      expect(
        ErrorMessages.of(error(409, body('CONCURRENT_REQUEST', 'conflict'))),
        text,
      );
    });

    test('409를 따로 읽는 파일은 모두 겹침을 함께 확인한다 (새 화면이 빠뜨리지 않게)', () {
      final reads = RegExp(r'(==|case|:)\s*409\b');
      final missing = [
        for (final f
            in Directory('lib/features')
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart')))
          if (reads.hasMatch(f.readAsStringSync()) &&
              !f.readAsStringSync().contains('isConcurrent('))
            f.path,
      ];
      expect(missing, isEmpty);
    });
  });

  group('종류로 나누는 화면: 다른 뜻의 409보다 먼저이고 문구는 하나이다', () {
    test('학기, 자유활동 기간, 가입코드', () {
      expect(semesterErrorKindOf(concurrent), SemesterErrorKind.concurrent);
      for (final op in SemesterOp.values) {
        expect(
          SemesterAdminMessages.forError(SemesterErrorKind.concurrent, op),
          text,
        );
      }
      expect(freePeriodErrorKindOf(concurrent), FreePeriodErrorKind.concurrent);
      for (final op in FreePeriodOp.values) {
        expect(
          FreePeriodMessages.forError(FreePeriodErrorKind.concurrent, op),
          text,
        );
      }
      expect(inviteErrorKindOf(concurrent), InviteErrorKind.concurrent);
      for (final op in InviteOp.values) {
        expect(InviteMessages.forError(InviteErrorKind.concurrent, op), text);
      }
    });

    test('회비: 회차, 납부 확인, 미납 알림, 조 계좌, 부원의 송금했어요', () {
      const kind = DuesErrorKind.concurrent;
      expect(duesErrorKindOf(concurrent), kind);
      for (final op in DuesOp.values) {
        expect(DuesAdminMessages.forError(kind, op), text);
      }
      expect(DuesAdminMessages.payError(kind, '하늘'), '하늘 부원을 원래대로 돌렸어요. $text');
      expect(DuesAdminMessages.remindError(kind), text);
      expect(DuesAdminMessages.accountError(kind), text);
      expect(myDuesErrorKindOf(concurrent), MyDuesErrorKind.concurrent);
    });

    test('조, 가능 요일, 정규활동 요일', () {
      const kind = GroupErrorKind.concurrent;
      expect(groupErrorKindOf(concurrent), kind);
      expect(GroupMessages.forWrite(kind), text);
      expect(GroupMessages.forConfirm(kind), text);
      expect(GroupMessages.forManualAssign(kind), text);
      expect(GroupMessages.forReset(kind), text);
      expect(
        availabilityErrorKindOf(concurrent),
        AvailabilityErrorKind.concurrent,
      );
      expect(
        AvailabilityMessages.forError(AvailabilityErrorKind.concurrent),
        text,
      );
      expect(scheduleErrorKindOf(concurrent), ScheduleErrorKind.concurrent);
      expect(ScheduleMessages.forError(ScheduleErrorKind.concurrent), text);
    });

    test('조장으로 지정하고 옮기기: 하나만 됐으면 무엇이 됐는지를 먼저 알린다', () {
      String message({bool assigned = false, bool moved = false}) =>
          GroupMessages.forLeaderMove(
            GroupErrorKind.concurrent,
            role: '조장',
            assigned: assigned,
            moved: moved,
          );
      expect(message(), '조장으로 지정하지 못했고 조도 옮기지 않았어요. $text');
      expect(
        message(assigned: true),
        '조장으로 지정했지만 이 조로 옮기지 못했어요. 소속은 그대로예요. $text',
      );
      expect(
        message(moved: true),
        '이 조로 옮겼지만 조장으로 지정하지 못했어요. 다시 지정해 주세요. $text',
      );
    });

    test('활동 응답과 취소', () {
      for (final action in ActivityAction.values) {
        expect(ActivityFailure.from(concurrent, action).message, text);
      }
    });
  });

  group('지원서', () {
    Map<String, Object?> application(String status) => {
      'id': 1,
      'name': '하늘',
      'studentNo': '20260001',
      'status': status,
      'alreadyMember': false,
      'createdAt': '2026-12-01T10:00:00',
      'answers': <Object?>[],
      'memos': <Object?>[],
    };

    test('합격, 불합격, 불합격 취소: "이미 부원"이 아니다. 서버 값을 다시 받지 못했어도 이유를 알린다', () async {
      for (final (status, act) in [
        ('PENDING', (ApplicationDetailNotifier n) => n.accept()),
        ('PENDING', (ApplicationDetailNotifier n) => n.reject()),
        ('REJECTED', (ApplicationDetailNotifier n) => n.cancelReject()),
      ]) {
        for (final reload in [true, false]) {
          var gets = 0;
          serve((_) => ++gets == 1 || reload ? application(status) : null);
          final n = ApplicationDetailNotifier(1);
          await n.load();
          expect(await act(n), ApplicationActionResult.failedRechecked);
          expect(ErrorMessages.of(n.state.lastError), text);
        }
      }
    });

    test('전체 합격: 처리되지 않은 것이 분명하므로 목록을 못 받아도 다시 누를 수 있다', () async {
      var gets = 0;
      serve((p) {
        if (p != '/admin/applications') return null;
        return ++gets == 1 ? [application('PENDING')] : null;
      });
      final n = ApplicationsNotifier();
      await n.load();
      final outcome = await n.acceptAll();
      expect(outcome.kind, AcceptAllKind.failedRechecked);
      expect(ErrorMessages.isConcurrent(outcome.error), isTrue);
      expect(n.state.needsRecheck, isFalse);
    });

    test('접수 켜고 끄기', () {
      for (final open in [true, false]) {
        expect(
          formToggleMessage(
            FormToggleResult.failedRechecked,
            open,
            error: concurrent,
          )!.text,
          text,
        );
      }
    });

    test('양식 고치기: 양식을 다시 받지 못했어도 겹쳤다고 알린다', () async {
      var gets = 0;
      serve((p) {
        if (!p.startsWith('/admin/application-form')) return null;
        return ++gets == 1
            ? {
                'id': 1,
                'isActive': false,
                'accepting': false,
                'startDate': null,
                'endDate': null,
                'questions': <Object?>[],
              }
            : null;
      });
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.setActive(true), FormWriteResult.failedRechecked);
      expect(ErrorMessages.of(n.state.lastError), text);
    });
  });

  group('가입 대기', () {
    const input = WaitingRegisterInput(
      name: '하늘',
      studentNo: '20260001',
      department: '',
      phone: '',
    );
    Map<String, Object?> person(int id) => {
      'id': id,
      'name': '바다',
      'studentNo': '2026000$id',
      'status': 'PENDING',
    };

    test('직접 등록: "이미 등록된 학번"이 아니다', () async {
      for (final list in [<Object?>[], null]) {
        serve((_) => list);
        final outcome = await WaitingMembersNotifier().register(input);
        expect(outcome.kind, WaitingRegisterKind.concurrent);
      }
    });

    test('불합격과 삭제: 목록을 다시 받지 못했어도 겹쳤다고 알린다', () async {
      for (final act in <Future<Object> Function(WaitingMembersNotifier)>[
        (n) => n.reject(3),
        (n) => n.delete(3),
      ]) {
        var gets = 0;
        serve((_) => ++gets == 1 ? [person(3)] : null);
        final n = WaitingMembersNotifier();
        await n.load();
        expect(
          await act(n),
          anyOf(
            WaitingActionResult.failedRechecked,
            WaitingDeleteResult.failedRechecked,
          ),
        );
        expect(ErrorMessages.of(n.state.lastError), text);
      }
    });
  });

  group('호차', () {
    Future<TransportAssignNotifier> assigned() async {
      serve(
        (p) => switch (p) {
          '/me/activities/today' => [
            {
              'activityId': 1,
              'activityDate': '2026-12-10',
              'groupId': 1,
              'groupLabel': '목 1-3시',
              'activityType': 'REGULAR',
              'isMyGroup': true,
              'availableButtons': <String>[],
              'myParticipation': null,
              'voteClosed': false,
            },
          ],
          '/activities/1/transport-groups' => [
            {
              'groupId': 5,
              'groupNumber': 1,
              'members': [
                {'userId': 1, 'name': '하늘', 'travelType': null},
              ],
            },
          ],
          '/admin/activities/1/participants' => [
            for (final id in [1, 2])
              {
                'userId': id,
                'name': '이름$id',
                'studentNo': '2026000$id',
                'participationType': 'REGULAR',
                'travelType': 'TOGETHER',
              },
          ],
          _ => null,
        },
      );
      final n = TransportAssignNotifier();
      await n.load();
      return n;
    }

    test('저장: "정산이 있어서"가 아니고, 내가 나눈 배정은 그대로 남는다', () async {
      final n = await assigned();
      n.addPerson(2);
      final mine = n.state.draft;
      expect(n.state.dirty, isTrue);
      expect(await n.save(), AssignSaveResult.rejected);
      expect(n.state.conflict, isFalse);
      expect(n.state.lastMessage, text);
      expect(n.state.draft.sameAs(mine), isTrue);
      expect(n.state.dirty, isTrue);
      expect(n.state.busy, isFalse);
    });

    test('모두 지우기: "정산이 있어서"가 아니고 배정이 남는다', () async {
      final n = await assigned();
      expect(await n.resetAll(), AssignResetResult.failed);
      expect(n.state.conflict, isFalse);
      expect(n.state.lastMessage, text);
      expect(n.state.draft.assignedCount, 1);
    });
  });

  group('정산', () {
    const input = SettlementInput(
      totalAmount: 12000,
      bank: '가짜은행',
      account: '000-000',
      notify: false,
    );
    const settlement = {
      'id': 7,
      'payerName': '바다',
      'payerUserId': 9,
      'totalAmount': 12000,
      'amountPerPerson': 3000,
      'accountBank': '가짜은행',
      'accountNumber': '000-000',
      'payments': [
        {'userId': 1, 'userName': '하늘', 'isPaid': false, 'paidAt': null},
      ],
    };
    SettlementNotifier make() =>
        SettlementNotifier((activityId: 1, groupId: 3));

    test('등록: "이미 등록됐어요"가 아니고 등록 화면이 그대로이며, 다음 등록 전에 먼저 조회한다', () async {
      final http = serve();
      final n = make()
        ..state = const SettlementState(phase: SettlementPhase.none);
      expect(await n.create(input), SettlementCreateResult.concurrent);
      expect(n.state.phase, SettlementPhase.none);
      expect(n.state.submitting, isFalse);
      expect(http.requests.map((r) => r.method), ['POST']);
      await n.create(input);
      expect(http.requests.map((r) => r.method), ['POST', 'GET']);
    });

    test('송금 확인: 원래 상태로 돌아온다 (서버 값을 다시 받지 못했어도)', () async {
      for (final reload in [true, false]) {
        var gets = 0;
        serve((_) => ++gets == 1 || reload ? settlement : null);
        final n = make();
        await n.load();
        expect(await n.togglePayment(1), SettlementToggleResult.concurrent);
        expect(n.state.info!.paymentOf(1)!.isPaid, isFalse);
        expect(n.state.busyUserIds, isEmpty);
      }
    });

    test('삭제: 정산이 그대로 있다', () async {
      serve((_) => settlement);
      final n = make();
      await n.load();
      expect(await n.delete(), SettlementDeleteResult.concurrent);
      expect(n.state.info, isNotNull);
    });
  });

  group('투표', () {
    const poll = {
      'id': 1,
      'title': '가짜 투표',
      'description': null,
      'isAnonymous': false,
      'isClosed': false,
      'isExpired': false,
      'closedAt': null,
      'createdAt': '2026-12-01T10:00:00',
      'myVotedOptionId': 10,
      'options': <Object?>[],
    };

    test('투표, 투표 취소, 만들기, 종료의 실패 글', () async {
      for (final act in <Future<Object?> Function(PollNotifier)>[
        (n) => n.vote(1, 10),
        (n) => n.cancelVote(1),
        (n) => n.close(1),
        (n) => n.create(title: '가', isAnonymous: false, options: ['1', '2']),
      ]) {
        serve();
        final n = PollNotifier();
        await act(n);
        expect(n.state.failureText('화면 문구'), text);
        expect(n.state.isSubmitting, isFalse);
      }
    });

    test('다른 실패는 화면의 문구이다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (_) async => jsonResponse(500, body('SERVER_ERROR')),
      );
      final n = PollNotifier();
      await n.vote(1, 10);
      expect(n.state.errorMessage, isNotNull);
      expect(n.state.failureText('화면 문구'), '화면 문구');
    });

    test('바꾸기: 지우기가 겹치면 서버에서 다시 받고, 새 투표가 겹치면 투표하지 않은 상태이다', () async {
      final http = serve((_) => poll);
      final n = PollNotifier();
      expect(await n.changeVote(1, 11), PollChangeResult.deleteConcurrent);
      expect(http.requests.map((r) => r.method), ['DELETE', 'GET']);
      expect(n.state.selectedPoll!.myVotedOptionId, 10);

      final none = {...poll, 'myVotedOptionId': null};
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => o.method == 'POST' ? overlapped() : ok(none),
      );
      expect(await n.changeVote(1, 11), PollChangeResult.voteConcurrent);
      expect(n.state.selectedPoll!.myVotedOptionId, isNull);
      expect(n.state.isSubmitting, isFalse);
    });
  });

  test('행사 추가와 삭제는 실패한 이유를 남긴다', () async {
    serve();
    final n = CalendarEventsNotifier();
    expect(await n.create('가', DateTime(2026, 12, 10), null), isFalse);
    expect(ErrorMessages.isConcurrent(n.lastError), isTrue);
  });

  test('활동 취소와 종류 바꾸기: 서버를 다시 확인하지 못했어도 겹쳤다고 알린다', () async {
    var gets = 0;
    serve(
      (_) => ++gets == 1
          ? [
              {
                'activityId': 1,
                'activityDate': '2099-12-10',
                'groupId': 1,
                'groupLabel': '목 1-3시',
                'activityType': 'REGULAR',
                'isCancelled': false,
                'summary': <String, Object?>{
                  'regular': 0,
                  'carryover': 0,
                  'otherGroup': 0,
                  'freeAttend': 0,
                  'absent': 0,
                },
              },
            ]
          : null,
    );
    final n = ActivityDayNotifier();
    await n.load();
    expect(n.state.activities, hasLength(1));
    expect(await n.setCancelled(1, true), DayActionResult.failed);
    expect(n.state.lastMessage, text);
  });
}
