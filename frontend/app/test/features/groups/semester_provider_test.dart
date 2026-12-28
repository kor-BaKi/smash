import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/dev/screens/fake_semester.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/groups/semester_models.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 새 학기 조 편성: 서버 호출의 경로와 값, 영향 요약과 초기화 결과, 미리보기에서 바꾼 조와 확정 payload, 오류 종류, 쓰기 뒤 다시 받기
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  DioException response(int status, String code) => DioException(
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

  DioException network() => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );

  late FakeSemesterRemote remote;
  late int refreshes;
  late SemesterNotifier n;

  void setup({FakeSemesterRemote? r}) {
    remote = r ?? FakeSemesterRemote(previewValue: samplePreview());
    refreshes = 0;
    n = SemesterNotifier(
      remote: remote,
      refreshMembers: () async {
        refreshes++;
        return true;
      },
    );
  }

  group('서버 호출 (진짜 API 경로)', () {
    ResponseBody ok(Object? data) => ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

    String path(RequestOptions o) => o.path.split('/api/v1').last;

    test(
      '영향 요약 GET, 초기화 POST, 미리보기 POST, 확정 POST, 개별 배정 PATCH 경로와 값, 응답 읽기',
      () async {
        final http = FakeHttpAdapter((o) async {
          final p = path(o);
          if (p == '/admin/semester/reset/summary') {
            return ok({
              'releasedMemberCount': 5,
              'availabilityCount': 9,
              'leaderCount': 2,
              'viceLeaderCount': 1,
            });
          }
          if (p == '/admin/semester/reset') {
            return ok({
              'releasedCount': 5,
              'availabilityDeletedCount': 9,
              'leaderClearedCount': 2,
              'viceLeaderClearedCount': 1,
            });
          }
          if (p == '/admin/assignment/preview') {
            return ok({
              'previewToken': 'abc',
              'basedOnMemberIds': [1, 2],
              'assignments': [
                {
                  'userId': 1,
                  'name': '가',
                  'assignedGroupId': 7,
                  'availableGroupIds': [7, 8],
                },
              ],
              'unassigned': [
                {'userId': 2, 'name': '나', 'reason': 'NO_AVAILABILITY'},
              ],
              'groupDistribution': [
                {'groupId': 7, 'label': '월 1-3시', 'count': 4},
                {'groupId': 8, 'label': '화 1-3시', 'count': 2},
              ],
            });
          }
          return ok(null);
        });
        ApiClient.instance.httpClientAdapter = http;
        const remote = ApiSemesterRemote();

        final s = await remote.summary();
        expect(s.releasedMemberCount, 5);
        expect(s.availabilityCount, 9);
        expect(s.leaderCount, 2);
        expect(s.viceLeaderCount, 1);
        final r = await remote.reset();
        expect(r.releasedCount, 5);
        expect(r.availabilityDeletedCount, 9);
        expect(r.leaderClearedCount, 2);
        expect(r.viceLeaderClearedCount, 1);
        final p = await remote.preview();
        expect(p.previewToken, 'abc');
        expect(p.basedOnMemberIds, [1, 2]);
        expect(p.assignments.single.availableGroupIds, [7, 8]);
        expect(p.unassigned.single.reasonText, '가능 요일을 내지 않았어요');
        expect(p.distribution.map((d) => d.count), [4, 2]);
        await remote.confirm(
          previewToken: 'abc',
          basedOnMemberIds: [1, 2],
          assignments: [(userId: 1, groupId: 8)],
        );
        await remote.assignMember(2, 7);

        expect(
          [for (final x in http.requests) '${x.method} ${path(x)}'],
          [
            'GET /admin/semester/reset/summary',
            'POST /admin/semester/reset',
            'POST /admin/assignment/preview',
            'POST /admin/assignment/confirm',
            'PATCH /admin/members/2/group',
          ],
        );
        expect(http.requests[3].data, {
          'previewToken': 'abc',
          'basedOnMemberIds': [1, 2],
          'assignments': [
            {'userId': 1, 'groupId': 8},
          ],
        });
        expect(http.requests[4].data, {'groupId': 7});
      },
    );

    test('옛 서버처럼 건수 필드가 없으면 초기화 결과는 모르는 값(null)이다 (0으로 지어내지 않는다)', () {
      final r = ResetResult.fromJson({'releasedCount': 3});
      expect(r.releasedCount, 3);
      expect(r.availabilityDeletedCount, isNull);
      expect(r.leaderClearedCount, isNull);
    });
  });

  group('영향 요약과 초기화', () {
    test('요약을 불러오고, 실패하면 failed이다', () async {
      setup();
      await n.loadSummary();
      expect(n.state.summaryPhase, LoadPhase.ready);
      expect(n.state.summary!.releasedMemberCount, 120);
      remote.summaryError = network();
      await n.loadSummary();
      expect(n.state.summaryPhase, LoadPhase.failed);
    });

    test('요약이 모두 0이면 isEmpty이다', () {
      const s = ResetSummary(
        releasedMemberCount: 0,
        availabilityCount: 0,
        leaderCount: 0,
        viceLeaderCount: 0,
      );
      expect(s.isEmpty, isTrue);
      const t = ResetSummary(
        releasedMemberCount: 0,
        availabilityCount: 1,
        leaderCount: 0,
        viceLeaderCount: 0,
      );
      expect(t.isEmpty, isFalse);
    });

    test('초기화 성공: 서버가 준 건수를 결과로 쥐고, 부원과 조를 다시 받고, 보던 미리보기는 지운다', () async {
      setup();
      await n.loadPreview();
      final out = await n.reset();
      expect(out.ok, isTrue);
      expect(n.state.lastReset!.releasedCount, 120);
      expect(n.state.lastReset!.availabilityDeletedCount, 300);
      expect(refreshes, 1);
      expect(n.state.preview, isNull);
      expect(n.state.previewPhase, LoadPhase.idle);
      expect(n.state.resetting, isFalse);
    });

    for (final (error, kind) in [
      (response(500, 'X'), GroupErrorKind.failed),
      (response(404, 'RESOURCE_NOT_FOUND'), GroupErrorKind.notFound),
      (network(), GroupErrorKind.unknownOutcome),
    ]) {
      test('초기화 실패 $kind: 결과를 만들지 않고, 부원과 조와 영향 요약을 다시 받는다', () async {
        setup();
        remote.resetError = error;
        final out = await n.reset();
        expect(out.ok, isFalse);
        expect(out.error, kind);
        expect(n.state.lastReset, isNull);
        expect(refreshes, 1);
        expect(remote.calls, ['reset', 'summary']);
      });
    }

    test('문구: 결과를 알 수 없는 오류는 "결과를 확인하지 못했어요", 그 밖은 "초기화하지 못했어요"', () {
      expect(
        GroupMessages.forReset(GroupErrorKind.unknownOutcome),
        '결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.',
      );
      expect(
        GroupMessages.forReset(GroupErrorKind.failed),
        startsWith('초기화하지 못했어요.'),
      );
    });
  });

  group('미리보기와 바꾸기', () {
    test('미리보기를 만들면 서버는 호출만 받고 앱 상태에 담긴다. 실패하면 failed', () async {
      setup();
      await n.loadPreview();
      expect(n.state.previewPhase, LoadPhase.ready);
      expect(n.state.preview!.targetCount, 7);
      remote.previewError = response(500, 'X');
      await n.loadPreview();
      expect(n.state.previewPhase, LoadPhase.failed);
      expect(n.state.preview, isNull);
    });

    test('가능한 조 안에서 바꾸면 바꾼 조가 쓰이고, 조별 인원이 앱에서 다시 계산된다', () async {
      setup();
      await n.loadPreview();
      List<int> counts() => [for (final d in n.state.distribution) d.count];
      expect(counts(), [3, 3, 3]);

      n.changeGroup(11, 1);

      final a = n.state.preview!.assignments.firstWhere((x) => x.userId == 11);
      expect(n.state.currentGroupOf(a), 1);
      expect(n.state.changedCount, 1);
      expect(counts(), [4, 2, 3], reason: '화 3-5시에서 월 1-3시로 한 명 옮김');
    });

    test('가능하다고 내지 않은 조로는 바꿀 수 없다. 원래 조로 되돌리면 바꾼 것이 아니다', () async {
      setup();
      await n.loadPreview();
      n.changeGroup(13, 1);
      expect(n.state.changedCount, 0, reason: '박지후는 3번 조만 가능');
      n.changeGroup(11, 3);
      expect(n.state.changedCount, 1);
      n.changeGroup(11, 2);
      expect(n.state.changedCount, 0);
    });

    test('확정 payload는 미리보기의 모든 배정에 바꾼 조를 반영한다', () async {
      setup();
      await n.loadPreview();
      n.changeGroup(11, 1);
      n.changeGroup(15, 1);

      expect((await n.confirm()).ok, isTrue);

      expect(remote.lastToken, 'token-1');
      expect(remote.lastBasedOn, [11, 12, 13, 14, 15, 16, 17]);
      expect(
        {for (final p in remote.lastPayload!) p.userId: p.groupId},
        {11: 1, 12: 3, 13: 3, 14: 2, 15: 1},
      );
      expect(remote.lastPayload!.length, 5, reason: '배정 못 한 부원은 보내지 않는다');
    });
  });

  group('확정', () {
    test('성공: 완료 상태가 되고 배정 못 한 부원이 남으며, 부원과 조를 다시 받는다', () async {
      setup();
      await n.loadPreview();
      expect((await n.confirm()).ok, isTrue);
      expect(n.state.confirmed, isTrue);
      expect(n.state.confirmedCount, 5);
      expect(n.state.leftover.map((u) => u.name), ['이도윤', '최하린']);
      expect(refreshes, 1);
    });

    for (final (error, kind) in [
      (response(409, 'ASSIGNMENT_CONFLICT'), GroupErrorKind.conflict),
      (response(400, 'INVALID_REQUEST'), GroupErrorKind.invalid),
      (response(404, 'RESOURCE_NOT_FOUND'), GroupErrorKind.notFound),
      (network(), GroupErrorKind.unknownOutcome),
      (response(500, 'X'), GroupErrorKind.failed),
    ]) {
      test('실패 $kind: 확정되지 않고, 이유를 쥐고, 부원과 조를 다시 받는다', () async {
        setup();
        await n.loadPreview();
        remote.confirmError = error;
        expect((await n.confirm()).error, kind);
        expect(n.state.confirmed, isFalse);
        expect(n.state.confirmError, kind);
        expect(refreshes, 1);
        expect(n.state.confirming, isFalse);
      });
    }

    test(
      '문구: ASSIGNMENT_CONFLICT, INVALID_REQUEST, 404, 결과를 알 수 없음이 각각 다르다',
      () {
        expect(
          GroupMessages.forConfirm(GroupErrorKind.conflict),
          '미리보기를 만든 뒤 부원 상태가 바뀌었어요.',
        );
        expect(
          GroupMessages.forConfirm(GroupErrorKind.invalid),
          '배정 내용이 맞지 않아요.',
        );
        expect(
          GroupMessages.forConfirm(GroupErrorKind.notFound),
          '부원이나 조를 찾을 수 없어요.',
        );
        expect(
          GroupMessages.forConfirm(GroupErrorKind.unknownOutcome),
          '결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.',
        );
      },
    );

    test('새 미리보기를 만들면 지난 실패와 완료 상태가 지워진다', () async {
      setup();
      await n.loadPreview();
      remote.confirmError = response(409, 'ASSIGNMENT_CONFLICT');
      await n.confirm();
      await n.loadPreview();
      expect(n.state.confirmError, isNull);
      expect(n.state.confirmed, isFalse);
    });

    test('이미 확정한 뒤에는 다시 확정하지 않는다 (이중 실행 방지)', () async {
      setup();
      await n.loadPreview();
      await n.confirm();
      remote.calls.clear();
      await n.confirm();
      expect(remote.calls, isEmpty);
    });
  });

  group('확정 뒤 직접 정하기', () {
    test('성공하면 그 부원이 목록에서 빠지고 즉시 저장한다 (PATCH 값)', () async {
      setup();
      await n.loadPreview();
      await n.confirm();
      remote.calls.clear();
      expect(await n.manualAssign(16, 2), isNull);
      expect(remote.calls, ['assignMember 16 2']);
      expect(n.state.leftover.map((u) => u.userId), [17]);
      expect(refreshes, 2);
    });

    test('실패하면 목록에 남고, MEMBER_NOT_ACTIVE는 notActive이다', () async {
      setup();
      await n.loadPreview();
      await n.confirm();
      remote.assignError = response(409, 'MEMBER_NOT_ACTIVE');
      expect(await n.manualAssign(16, 2), GroupErrorKind.notActive);
      expect(n.state.leftover.length, 2);
      expect(GroupMessages.notActiveAssign, '활동 중인 부원만 조에 넣을 수 있어요.');
    });
  });

  group('확정 전 직접 정하기 (확정 뒤에 저장)', () {
    test('고르기만 해서는 서버를 부르지 않는다. 배정 못 함에서 직접 정함으로 옮겨 가고 분포에 반영된다', () async {
      setup();
      await n.loadPreview();
      remote.calls.clear();
      n.chooseDirect(16, 3);
      expect(remote.calls, isEmpty, reason: '확정 전에는 저장하지 않는다');
      expect(n.state.direct.map((d) => (d.userId, d.name, d.groupId)), [
        (16, '이도윤', 3),
      ]);
      expect(n.state.unassignedNow.map((u) => u.userId), [17]);
      expect([for (final d in n.state.distribution) d.count], [3, 3, 4]);
      expect(n.state.confirmTotal, 6);
    });

    test('다른 조로 바꾸면 하나만 남고, 취소하면 배정 못 함으로 돌아간다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      n.chooseDirect(16, 1);
      expect(n.state.direct.single.groupId, 1);
      n.clearDirect(16);
      expect(n.state.direct, isEmpty);
      expect(n.state.unassignedNow.map((u) => u.userId), [16, 17]);
      expect([for (final d in n.state.distribution) d.count], [3, 3, 3]);
    });

    test('배정 대상이 아닌 부원(자동 배정된 부원)은 고를 수 없다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(11, 1);
      expect(n.state.direct, isEmpty);
    });

    test(
      '확정 요청: basedOnMemberIds에는 직접 정한 부원도 모두 들어가고 assignments에는 자동 배정만 들어간다',
      () async {
        setup();
        await n.loadPreview();
        n.chooseDirect(16, 3);
        await n.confirm();
        expect(remote.lastBasedOn, [11, 12, 13, 14, 15, 16, 17]);
        expect(remote.lastPayload!.map((a) => a.userId), [11, 12, 13, 14, 15]);
      },
    );

    test('확정이 성공한 뒤에 차례로 저장한다 (확정 먼저, 그다음 PATCH를 선택한 순서대로 하나씩)', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(17, 2);
      n.chooseDirect(16, 3);
      remote.calls.clear();
      final o = await n.confirm();
      expect(remote.calls, [
        'confirm',
        'assignMember 17 2',
        'assignMember 16 3',
      ]);
      expect((o.ok, o.directFailed), (true, 0));
      expect(o.autoCount, 5);
      expect(o.directSaved, 2);
      expect(n.state.confirmedCount, 7);
      expect(n.state.confirmedAuto, 5);
      expect(n.state.confirmedDirect, 2);
      expect(n.state.leftover, isEmpty);
      expect(n.state.direct, isEmpty);
      expect(refreshes, 1, reason: '모두 끝난 뒤 한 번 다시 받는다');
    });

    test('확정이 실패하면 PATCH를 하지 않고 직접 정한 선택은 그대로다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.confirmError = response(409, 'ASSIGNMENT_CONFLICT');
      remote.calls.clear();
      final o = await n.confirm();
      expect(o.error, GroupErrorKind.conflict);
      expect(remote.calls, ['confirm']);
      expect(n.state.direct.single.userId, 16);
      expect(n.state.confirmed, isFalse);
    });

    test('일부만 실패하면 실패한 부원은 완료 화면의 목록에 남고 성공한 부원은 센다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      n.chooseDirect(17, 2);
      remote.assignErrorByUser[16] = response(409, 'MEMBER_NOT_ACTIVE');
      final o = await n.confirm();
      expect(o.directFailed, greaterThan(0));
      expect(o.directSaved, 1);
      expect(o.directFailed, 1);
      expect(o.directKind, GroupErrorKind.notActive);
      expect(n.state.confirmed, isTrue);
      expect(n.state.confirmedCount, 6);
      expect(n.state.leftover.map((u) => u.userId), [16]);
      expect(n.state.saveFailedCount, 1);
      expect(n.state.saveFailKind, GroupErrorKind.notActive);
    });

    test('한 명이 실패해도 나머지는 계속 저장한다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      n.chooseDirect(17, 2);
      remote.assignErrorByUser[16] = response(404, 'RESOURCE_NOT_FOUND');
      remote.calls.clear();
      await n.confirm();
      expect(remote.calls, [
        'confirm',
        'assignMember 16 3',
        'assignMember 17 2',
      ]);
    });

    test('결과를 알 수 없을 때: 다시 받아 보니 조가 생겼으면 저장된 것으로 센다', () async {
      remote = FakeSemesterRemote(previewValue: samplePreview());
      n = SemesterNotifier(
        remote: remote,
        refreshMembers: () async => true,
        groupOf: (id) => id == 16 ? 3 : null,
      );
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.assignErrorByUser[16] = network();
      final o = await n.confirm();
      expect((o.ok, o.directFailed), (true, 0));
      expect(n.state.confirmedDirect, 1);
      expect(n.state.leftover.map((u) => u.userId), [17]);
    });

    test('결과를 알 수 없을 때: 다시 받았는데 조가 없으면 저장되지 않은 것이다', () async {
      remote = FakeSemesterRemote(previewValue: samplePreview());
      n = SemesterNotifier(
        remote: remote,
        refreshMembers: () async => true,
        groupOf: (_) => null,
      );
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.assignErrorByUser[16] = network();
      final o = await n.confirm();
      expect(o.directFailed, 1);
      expect(o.directKind, GroupErrorKind.failed);
      expect(n.state.leftover.map((u) => u.userId), [16, 17]);
    });

    test('결과를 알 수 없고 다시 받지도 못하면 알 수 없음 그대로다', () async {
      remote = FakeSemesterRemote(previewValue: samplePreview());
      n = SemesterNotifier(
        remote: remote,
        refreshMembers: () async => false,
        groupOf: (_) => 3,
      );
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.assignErrorByUser[16] = network();
      final o = await n.confirm();
      expect(o.directKind, GroupErrorKind.unknownOutcome);
      expect(n.state.saveFailKind, GroupErrorKind.unknownOutcome);
    });

    test(
      '배정 0명이고 직접 정함만 있어도 일반 흐름대로 확정 요청(assignments 빈 목록)을 먼저 보낸다',
      () async {
        setup(
          r: FakeSemesterRemote(
            previewValue: const AssignmentPreview(
              previewToken: 't',
              basedOnMemberIds: [16],
              assignments: [],
              unassigned: [
                PreviewUnassigned(
                  userId: 16,
                  name: '이도윤',
                  reason: 'NO_AVAILABILITY',
                ),
              ],
              distribution: [
                PreviewDistribution(groupId: 1, label: '월 1-3시', count: 0),
              ],
            ),
          ),
        );
        await n.loadPreview();
        expect(n.state.confirmTotal, 0);
        n.chooseDirect(16, 1);
        expect(n.state.confirmTotal, 1);
        remote.calls.clear();
        await n.confirm();
        expect(remote.calls, ['confirm', 'assignMember 16 1']);
        expect(remote.lastPayload, isEmpty);
        expect(remote.lastBasedOn, [16]);
      },
    );

    test('새 미리보기를 만들면 직접 정한 선택은 새 미리보기에서도 배정 못 함인 부원만 남는다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      n.chooseDirect(17, 2);
      // 새 미리보기: 17은 그동안 가능 요일을 내서 자동 배정 대상이 되었고, 16은 그대로 배정 못 함
      remote.previewValue = const AssignmentPreview(
        previewToken: 't2',
        basedOnMemberIds: [16, 17],
        assignments: [
          PreviewAssignment(
            userId: 17,
            name: '최하린',
            assignedGroupId: 1,
            availableGroupIds: [1],
          ),
        ],
        unassigned: [
          PreviewUnassigned(userId: 16, name: '이도윤', reason: 'NO_AVAILABILITY'),
        ],
        distribution: [
          PreviewDistribution(groupId: 1, label: '월 1-3시', count: 0),
        ],
      );
      await n.loadPreview();
      expect(n.state.direct.map((d) => d.userId), [16]);
    });

    test('새 미리보기를 만들지 못하면 선택을 그대로 둔다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.previewError = response(500, 'X');
      await n.loadPreview();
      expect(n.state.previewPhase, LoadPhase.failed);
      expect(n.state.direct.map((d) => d.userId), [16]);
    });

    test('확정 중이거나 확정한 뒤에는 고르거나 취소할 수 없다', () async {
      setup();
      await n.loadPreview();
      await n.confirm();
      n.chooseDirect(16, 3);
      expect(n.state.direct, isEmpty);
    });
  });

  group('확정 뒤 직접 정하기 (바로 저장)', () {
    test('저장하면 완료 화면 목록에서 빠지고 저장하지 못했던 수도 줄어든다', () async {
      setup();
      await n.loadPreview();
      n.chooseDirect(16, 3);
      remote.assignErrorByUser[16] = response(409, 'MEMBER_NOT_ACTIVE');
      await n.confirm();
      expect(n.state.saveFailedCount, 1);
      remote.assignErrorByUser.clear();
      expect(await n.manualAssign(16, 3), isNull);
      expect(n.state.saveFailedCount, 0);
      expect(n.state.leftover.map((u) => u.userId), [17]);
    });
  });

  group('가능 요일 제출 현황', () {
    test('받으면 숫자와 미제출 목록(서버 순서 그대로)이 된다', () async {
      setup(r: FakeSemesterRemote(previewValue: samplePreview()));
      await n.loadStatus();
      expect(n.state.statusPhase, LoadPhase.ready);
      expect(n.state.status!.submittedCount, 5);
      expect(n.state.status!.notSubmittedCount, 2);
      expect(n.state.status!.targetCount, 7);
      expect(n.state.status!.notSubmitted.map((m) => m.userId), [16, 17]);
    });

    test('응답 JSON을 읽는다 (래퍼 안의 data 모양)', () {
      final s = AvailabilityStatus.fromJson({
        'targetCount': 3,
        'submittedCount': 1,
        'notSubmittedCount': 2,
        'notSubmitted': [
          {'userId': 5, 'name': '강하준'},
          {'userId': 7, 'name': '김서연'},
        ],
      });
      expect(s.targetCount, 3);
      expect(s.submittedCount, 1);
      expect(s.notSubmitted.map((m) => m.name), ['강하준', '김서연']);
    });

    test('받지 못하면 실패이고, 다른 기능(미리보기, 확정)은 영향이 없다', () async {
      setup(
        r: FakeSemesterRemote(
          previewValue: samplePreview(),
          statusError: response(404, 'X'),
        ),
      );
      await n.loadStatus();
      expect(n.state.statusPhase, LoadPhase.failed);
      await n.loadPreview();
      expect(n.state.previewPhase, LoadPhase.ready);
      expect((await n.confirm()).ok, isTrue);
    });

    test('보던 값이 있으면 조용히 다시 받다가 실패해도 그대로 둔다', () async {
      setup();
      await n.loadStatus();
      remote.statusError = network();
      await n.loadStatus(silent: true);
      expect(n.state.statusPhase, LoadPhase.ready);
      expect(n.state.status, isNotNull);
    });

    test('조용하지 않게 다시 받다가 실패하면 실패 상태가 된다 (다시 시도 단추)', () async {
      setup();
      await n.loadStatus();
      remote.statusError = network();
      await n.loadStatus();
      expect(n.state.statusPhase, LoadPhase.failed);
    });

    test('초기화에 성공하면 제출 현황을 다시 받는다', () async {
      setup();
      await n.loadStatus();
      remote.statusCalls.clear();
      await n.reset();
      expect(remote.statusCalls, ['availabilityStatus']);
    });

    test('초기화에 실패하면 다시 받지 않는다', () async {
      setup();
      remote.resetError = response(500, 'X');
      remote.statusCalls.clear();
      await n.reset();
      expect(remote.statusCalls, isEmpty);
    });

    test('확정에 성공하면 제출 현황을 다시 받는다. 확정이 실패하면 받지 않는다', () async {
      setup();
      await n.loadPreview();
      remote.confirmError = response(409, 'ASSIGNMENT_CONFLICT');
      remote.statusCalls.clear();
      await n.confirm();
      expect(remote.statusCalls, isEmpty);
      remote.confirmError = null;
      await n.confirm();
      expect(remote.statusCalls, ['availabilityStatus']);
    });

    test('제출 현황이 실패해도 초기화와 확정의 결과는 그대로 성공이다', () async {
      setup(
        r: FakeSemesterRemote(
          previewValue: samplePreview(),
          statusError: network(),
        ),
      );
      expect((await n.reset()).ok, isTrue);
      await n.loadPreview();
      expect((await n.confirm()).ok, isTrue);
    });
  });
}
