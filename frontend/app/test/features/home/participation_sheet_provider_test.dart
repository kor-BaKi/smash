import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/model/participation_sheet_model.dart';
import 'package:app/features/home/provider/participation_sheet_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출의 경로와 값, 임원과 부원의 호출 범위, 오류 종류별 상태 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  ParticipationSheetNotifier? notifier;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    notifier?.dispose();
  });

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status) => jsonResponse(status, {
    'success': false,
    'error': {'code': 'X', 'message': '서버 문구'},
  });

  Map<String, Object?> person(int id, String name, [String? travel]) => {
    'userId': id,
    'name': name,
    'travelType': travel,
  };

  Map<String, Object?> detail() => {
    'activityId': 1,
    'activityDate': '2026-12-10',
    'groupLabel': '목 1-3시',
    'activityType': 'REGULAR',
    'isCancelled': false,
    'summary': {
      'regular': 2,
      'carryover': 1,
      'otherGroup': 0,
      'freeAttend': 0,
      'absent': 1,
    },
    'participants': {
      'regular': [person(1, '가', 'TOGETHER'), person(2, '나', 'ALONE')],
      'carryover': [person(90, '다른조', 'TOGETHER')],
      'otherGroup': <Object?>[],
      'freeAttend': <Object?>[],
      'absent': [person(3, '다')],
    },
  };

  Map<String, Object?> member(
    int id,
    String name, [
    String status = 'ACTIVE',
  ]) => {
    'id': id,
    'name': name,
    'studentNo': '2026$id',
    'status': status,
    'role': 'MEMBER',
    'groupId': 5,
  };

  FakeHttpAdapter serve({
    Future<ResponseBody> Function(RequestOptions)? onDetail,
    Future<ResponseBody> Function(RequestOptions)? onMembers,
    Future<ResponseBody> Function(RequestOptions)? onGroups,
  }) {
    final adapter = FakeHttpAdapter((o) async {
      final path = o.path.split('/api/v1').last;
      if (path == '/activities/1') {
        return onDetail != null ? onDetail(o) : ok(detail());
      }
      if (path == '/admin/groups/5/members') {
        return onMembers != null
            ? onMembers(o)
            : ok([
                member(1, '가'),
                member(2, '나'),
                member(3, '다'),
                member(4, '라'),
                member(5, '마', 'PENDING'),
              ]);
      }
      if (path == '/activities/1/transport-groups') {
        return onGroups != null ? onGroups(o) : ok([]);
      }
      return err(404);
    });
    ApiClient.instance.httpClientAdapter = adapter;
    return adapter;
  }

  List<String> calls(FakeHttpAdapter http) => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  ParticipationSheetNotifier make({required bool isAdmin}) => notifier =
      ParticipationSheetNotifier((activityId: 1, groupId: 5, isAdmin: isAdmin));

  test('부원은 활동 응답만 한 번 받는다 (조 목록과 호차는 부르지 않는다)', () async {
    final http = serve();
    final n = make(isAdmin: false);
    await n.load();
    expect(calls(http), ['GET /activities/1']);
    expect(n.state.phase, SheetPhase.ready);
    expect(n.state.membersStatus, SheetSideStatus.idle);
    expect(n.state.noResponse, isNull, reason: '부원에게는 미응답이 없다');
    expect(n.state.absent.single.person.name, '다', reason: '불참 이름은 부원에게도 있다');
  });

  test('임원은 응답과 조 부원과 호차를 받고, 경로가 기존 API 그대로이다', () async {
    final http = serve();
    final n = make(isAdmin: true);
    await n.load();
    expect(calls(http).toSet(), {
      'GET /activities/1',
      'GET /admin/groups/5/members',
      'GET /activities/1/transport-groups',
    });
    expect(http.requests.every((r) => r.method == 'GET'), isTrue);
    expect(
      n.state.noResponse!.map((e) => e.userId),
      [4],
      reason: '응답하지 않은 활동 중 조원은 4번뿐, 승인 대기(5)는 빠진다',
    );
    expect(n.state.noResponseRowsOrNull!.length, 1);
    expect(n.state.hasTransport, isFalse);
    expect(n.state.transportStatus, SheetSideStatus.ready);
  });

  test('호차가 있으면 hasTransport가 true이다', () async {
    serve(
      onGroups: (o) async => ok([
        {'groupId': 1, 'groupNumber': 1, 'members': <Object?>[]},
      ]),
    );
    final n = make(isAdmin: true);
    await n.load();
    expect(n.state.hasTransport, isTrue);
  });

  test(
    '참여 쪽은 참여, 이월, 타조참, 자유참석을 합쳐 가나다 순이고, 줄마다 응답 종류가 붙고, 불참은 따로이다',
    () async {
      serve(
        onDetail: (o) async => ok({
          'activityId': 1,
          'activityDate': '2026-12-10',
          'groupLabel': '목 1-3시',
          'activityType': 'REGULAR',
          'isCancelled': false,
          'summary': {
            'regular': 1,
            'carryover': 1,
            'otherGroup': 1,
            'freeAttend': 1,
            'absent': 2,
          },
          'participants': {
            'regular': [person(1, '하', 'TOGETHER')],
            'carryover': [person(2, '가', 'TOGETHER')],
            'otherGroup': [person(3, '다', 'ALONE')],
            'freeAttend': [person(4, '나')],
            'absent': [person(5, '마'), person(6, '라')],
          },
        }),
      );
      final n = make(isAdmin: false);
      await n.load();
      final p = n.state.participating;
      expect(p.map((r) => r.person.name), ['가', '나', '다', '하']);
      expect(p.map((r) => r.kind), [
        ResponseKind.carryover,
        ResponseKind.freeAttend,
        ResponseKind.otherGroup,
        ResponseKind.regular,
      ]);
      expect(p.first.person.travelType, 'TOGETHER');
      expect(n.state.absent.map((r) => r.person.name), ['라', '마']);
      expect(
        n.state.absent.every((r) => r.kind == ResponseKind.absent),
        isTrue,
      );
    },
  );

  group('오류 종류', () {
    test('404면 활동을 찾을 수 없음(gone)', () async {
      serve(onDetail: (o) async => err(404));
      final n = make(isAdmin: false);
      await n.load();
      expect(n.state.phase, SheetPhase.gone);
    });

    test('서버 오류와 네트워크 실패는 failed이고 다시 시도하면 불러온다', () async {
      var fail = true;
      serve(onDetail: (o) async => fail ? err(500) : ok(detail()));
      final n = make(isAdmin: false);
      await n.load();
      expect(n.state.phase, SheetPhase.failed);
      expect(n.state.loadError, isNotNull);
      fail = false;
      await n.load();
      expect(n.state.phase, SheetPhase.ready);
      expect(n.state.loadError, isNull);

      serve(
        onDetail: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      final n2 = make(isAdmin: false);
      await n2.load();
      expect(n2.state.phase, SheetPhase.failed);
    });

    test('조 부원을 못 받으면 시트는 그대로 ready이고 미응답 구역만 실패이다. 그 구역만 다시 시도한다', () async {
      var fail = true;
      final http = serve(
        onMembers: (o) async => fail ? err(500) : ok([member(4, '라')]),
      );
      final n = make(isAdmin: true);
      await n.load();
      expect(n.state.phase, SheetPhase.ready);
      expect(n.state.membersStatus, SheetSideStatus.failed);
      expect(n.state.noResponse, isNull);
      expect(
        n.state.participating,
        hasLength(3),
        reason: '다른 칩은 그대로 보인다 (참여 2명과 이월 1명)',
      );
      fail = false;
      http.requests.clear();
      await n.retryNoResponse();
      expect(calls(http), [
        'GET /admin/groups/5/members',
      ], reason: '미응답만 다시 부른다');
      expect(n.state.membersStatus, SheetSideStatus.ready);
      expect(n.state.noResponse!.map((e) => e.userId), [4]);
    });

    test('호차 정보를 못 받으면 hasTransport는 모르는 상태(null)이다 (버튼은 기본 문구)', () async {
      serve(onGroups: (o) async => err(500));
      final n = make(isAdmin: true);
      await n.load();
      expect(n.state.phase, SheetPhase.ready);
      expect(n.state.transportStatus, SheetSideStatus.failed);
      expect(n.state.hasTransport, isNull);
    });

    test('다시 받기가 실패해도 보이던 내용을 그대로 둔다 (당겨서 새로고침)', () async {
      var fail = false;
      serve(onDetail: (o) async => fail ? err(500) : ok(detail()));
      final n = make(isAdmin: false);
      await n.load();
      fail = true;
      await n.load(silent: true);
      expect(n.state.phase, SheetPhase.ready);
      expect(n.state.detail, isNotNull);
    });
  });
}
