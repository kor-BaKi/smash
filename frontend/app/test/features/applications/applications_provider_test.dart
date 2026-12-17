import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/applications/application_detail_provider.dart';
import 'package:app/features/applications/application_models.dart';
import 'package:app/features/applications/applications_provider.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출의 경로와 값(바뀌지 않았음), 전체 합격의 N과 M, 이중 실행 방지, 실패 뒤 서버 재확인, 오류 종류 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'success': true, 'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  ResponseBody err(int status, [String code = 'X']) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Map<String, Object?> app(
    int id, {
    String status = 'PENDING',
    bool member = false,
    String name = '지원자',
  }) => {
    'id': id,
    'name': name,
    'studentNo': '20261000$id',
    'department': '체육',
    'phone': '010-0000-000$id',
    'availabilities': 'MON:SLOT_13_15',
    'status': status,
    'memo': null,
    'createdAt': '2026-12-03T15:00:00',
    'alreadyMember': member,
  };

  String path(RequestOptions o) => o.path.split('/api/v1').last;

  List<String> calls(FakeHttpAdapter h) => [
    for (final r in h.requests) '${r.method} ${path(r)}',
  ];

  group('모델과 미리 세기', () {
    test('처리 대기 중 이미 부원이 아닌 수(N)와 이미 부원인 수(M)를 센다. 합격과 불합격은 세지 않는다', () {
      final items = [
        for (final j in [
          app(1),
          app(2, member: true),
          app(3),
          app(4, member: true),
          app(5, member: true),
          app(6, status: 'ACCEPTED', member: true),
          app(7, status: 'REJECTED'),
        ])
          ApplicationRecord.tryFromJson(j)!,
      ];
      final p = AcceptAllPreview.of(items);
      expect(p.willAccept, 2);
      expect(p.willSkip, 3);
      expect(p.pending, 5);
      expect(p.canRun, isTrue);
    });

    test('모두 이미 부원이거나 처리 대기가 없으면 실행할 수 없다', () {
      expect(
        AcceptAllPreview.of([
          ApplicationRecord.tryFromJson(app(1, member: true))!,
        ]).canRun,
        isFalse,
      );
      expect(AcceptAllPreview.of(const []).canRun, isFalse);
    });

    test('알 수 없는 상태는 건너뛰고, alreadyMember가 없는 이전 서버 응답은 false이다', () {
      expect(ApplicationRecord.tryFromJson(app(1, status: 'NEW')), isNull);
      final j = app(2)..remove('alreadyMember');
      expect(ApplicationRecord.tryFromJson(j)!.alreadyMember, isFalse);
    });

    test('희망 활동 시간과 지원한 날을 읽기 쉽게 바꾼다', () {
      final r = ApplicationRecord.tryFromJson({
        ...app(1),
        'availabilities': 'MON:SLOT_13_15,THU:SLOT_15_17',
      })!;
      expect(r.availabilityText, '월 1-3시, 목 3-5시');
      expect(r.appliedDateText, '12월 3일');
      expect(r.appliedDateFullText, '2026년 12월 3일');
      expect(
        ApplicationRecord.tryFromJson({
          ...app(1),
          'availabilities': 'X:Y',
        })!.availabilityText,
        '없음',
      );
    });

    test('전체 합격 응답: skippedAnonymized를 읽고, 없으면 0이다 (이전 서버)', () {
      final n = AcceptAllResult.fromJson({
        'accepted': 5,
        'skipped': 3,
        'skippedAlreadyMember': 2,
        'skippedAnonymized': 1,
        'skippedApplicationIds': [4, 9, 12],
      });
      expect(
        (n.accepted, n.skipped, n.skippedAlreadyMember, n.skippedAnonymized),
        (5, 3, 2, 1),
      );
      final old = AcceptAllResult.fromJson({'accepted': 3, 'skipped': 2});
      expect(old.skippedAnonymized, 0);
      final mid = AcceptAllResult.fromJson({
        'accepted': 3,
        'skipped': 2,
        'skippedAlreadyMember': 2,
      });
      expect(mid.skippedAnonymized, 0);
      expect(
        AcceptAllResult.fromJson({
          'accepted': 1,
          'skipped': 0,
          'skippedAnonymized': 'x',
        }).skippedAnonymized,
        0,
        reason: '숫자가 아니면 0',
      );
    });

    test('전체 합격 응답: 이전 서버(accepted와 skipped만)도 읽는다', () {
      final r = AcceptAllResult.fromJson({'accepted': 3, 'skipped': 2});
      expect((r.accepted, r.skipped, r.skippedAlreadyMember), (3, 2, 2));
      final n = AcceptAllResult.fromJson({
        'accepted': 3,
        'skipped': 2,
        'skippedAlreadyMember': 2,
        'skippedApplicationIds': [4, 9],
      });
      expect(n.skippedApplicationIds, [4, 9]);
    });
  });

  group('목록', () {
    FakeHttpAdapter serve({
      List<Map<String, Object?>>? items,
      bool formOk = true,
      bool formOpen = true,
      Object? accepting = _absent,
      Object? availability = _absent,
      String? start,
      String? end,
      String? dateHeader,
      Future<ResponseBody> Function(RequestOptions)? onAcceptAll,
      Future<ResponseBody> Function(RequestOptions)? onList,
      Future<ResponseBody> Function(RequestOptions)? onToggle,
    }) {
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        if (p == '/admin/applications' && o.method == 'GET') {
          return onList != null
              ? onList(o)
              : ok(items ?? [app(1), app(2, member: true)]);
        }
        if (p == '/admin/application-form' && o.method == 'GET') {
          if (!formOk) return err(500);
          final body = jsonEncode({
            'success': true,
            'data': {
              'id': 1,
              'isActive': formOpen,
              if (!identical(accepting, _absent)) 'accepting': accepting,
              if (!identical(availability, _absent))
                'availability': availability,
              'startDate': start,
              'endDate': end,
              'questions': <Object?>[],
            },
          });
          return ResponseBody.fromString(
            body,
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
              if (dateHeader != null) 'date': [dateHeader],
            },
          );
        }
        if (p == '/admin/applications/accept-all') {
          return onAcceptAll != null
              ? onAcceptAll(o)
              : ok({
                  'accepted': 1,
                  'skipped': 1,
                  'skippedAlreadyMember': 1,
                  'skippedApplicationIds': [2],
                });
        }
        if (p == '/admin/application-form/toggle') {
          return onToggle != null ? onToggle(o) : ok(null);
        }
        return err(404);
      });
      ApiClient.instance.httpClientAdapter = http;
      return http;
    }

    test('열면 목록과 접수 상태를 기존 경로로 받는다', () async {
      final http = serve();
      final n = ApplicationsNotifier();
      await n.load();
      expect(calls(http).toSet(), {
        'GET /admin/applications',
        'GET /admin/application-form',
      });
      expect(n.state.phase, ListPhase.ready);
      expect(n.state.items, hasLength(2));
      expect(n.state.formOpen, isTrue);
      expect(n.state.preview.willAccept, 1);
      expect(n.state.preview.willSkip, 1);
    });

    test('availability 네 가지를 읽고 기간과 서버의 오늘도 담는다', () async {
      for (final (name, expected, open) in [
        ('OPEN', FormAvailability.open, true),
        ('INACTIVE', FormAvailability.inactive, false),
        ('NOT_STARTED', FormAvailability.notStarted, true),
        ('ENDED', FormAvailability.ended, true),
      ]) {
        serve(
          formOpen: open,
          availability: name,
          start: '2026-12-20T00:00:00',
          end: '2026-12-26T00:00:00',
          dateHeader: 'Wed, 16 Dec 2026 03:00:00 GMT',
        );
        final n = ApplicationsNotifier();
        await n.load();
        expect(n.state.formAvailability, expected, reason: name);
        expect(n.state.formOpen, open, reason: name);
        expect(n.state.formPeriod!.start, DateTime(2026, 12, 20), reason: name);
        expect(n.state.formPeriod!.end, DateTime(2026, 12, 26), reason: name);
        expect(n.state.formServerToday, DateTime(2026, 12, 16), reason: name);
      }
    });

    test(
      'availability가 없으면 accepting으로, accepting도 없으면 isActive로 대신한다 (이전 서버)',
      () async {
        serve(formOpen: true);
        final n = ApplicationsNotifier();
        await n.load();
        expect(n.state.formAvailability, FormAvailability.open);
        serve(formOpen: false);
        final n2 = ApplicationsNotifier();
        await n2.load();
        expect(n2.state.formAvailability, FormAvailability.inactive);
        serve(formOpen: true, accepting: false);
        final n3 = ApplicationsNotifier();
        await n3.load();
        expect(n3.state.formAvailability, FormAvailability.ended);
        serve(formOpen: true, accepting: true);
        final n4 = ApplicationsNotifier();
        await n4.load();
        expect(n4.state.formAvailability, FormAvailability.open);
      },
    );

    test('모르는 availability 값이나 불리언이 아닌 accepting에도 깨지지 않는다', () async {
      serve(formOpen: true, availability: 'PAUSED', accepting: 'x');
      final n = ApplicationsNotifier();
      await n.load();
      expect(n.state.formAvailability, FormAvailability.open);
    });

    test('스위치를 켠 뒤 다시 받은 값을 그대로 담는다 (ENDED일 수 있다)', () async {
      serve(formOpen: false, availability: 'INACTIVE');
      final n = ApplicationsNotifier();
      await n.load();
      serve(formOpen: true, availability: 'ENDED');
      expect(await n.setFormOpen(true), FormToggleResult.done);
      expect(n.state.formOpen, isTrue);
      expect(n.state.formAvailability, FormAvailability.ended);
    });

    test('접수 상태를 못 받아도 목록은 보인다 (접수 상태만 실패)', () async {
      serve(formOk: false);
      final n = ApplicationsNotifier();
      await n.load();
      expect(n.state.phase, ListPhase.ready);
      expect(n.state.formStatus, FormStatus.failed);
      expect(n.state.formOpen, isNull);
    });

    test(
      '목록 불러오기 오류: 실패하면 failed이고 다시 시도하면 불러온다, 조용한 새로고침 실패는 보이던 내용을 지킨다',
      () async {
        var fail = true;
        serve(onList: (o) async => fail ? err(500) : ok([app(1)]));
        final n = ApplicationsNotifier();
        await n.load();
        expect(n.state.phase, ListPhase.failed);
        expect(n.state.loadError, isNotNull);
        fail = false;
        await n.load();
        expect(n.state.phase, ListPhase.ready);
        fail = true;
        await n.refresh();
        expect(n.state.phase, ListPhase.ready);
        expect(n.state.items, hasLength(1));
      },
    );

    test('전체 합격: 서버가 준 skippedAnonymized를 결과에 담는다 (경로와 요청은 그대로)', () async {
      final http = serve(
        onAcceptAll: (o) async => ok({
          'accepted': 1,
          'skipped': 3,
          'skippedAlreadyMember': 1,
          'skippedAnonymized': 2,
          'skippedApplicationIds': [2, 7, 8],
        }),
      );
      final n = ApplicationsNotifier();
      await n.load();
      http.requests.clear();
      final out = await n.acceptAll();
      expect(out.kind, AcceptAllKind.done);
      expect(out.result!.skippedAnonymized, 2);
      expect(out.result!.skippedAlreadyMember, 1);
      expect(out.result!.skipped, 3);
      final patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(path(patch), '/admin/applications/accept-all');
      expect(patch.data, isNull);
    });

    test(
      '전체 합격: PATCH /admin/applications/accept-all (본문과 쿼리 없음), 결과 숫자를 돌려주고 목록을 다시 받는다',
      () async {
        final http = serve();
        final n = ApplicationsNotifier();
        await n.load();
        http.requests.clear();
        final out = await n.acceptAll();
        expect(out.kind, AcceptAllKind.done);
        expect(out.result!.accepted, 1);
        expect(out.result!.skippedAlreadyMember, 1);
        expect(out.previewAccept, 1);
        final patch = http.requests.firstWhere((r) => r.method == 'PATCH');
        expect(path(patch), '/admin/applications/accept-all');
        expect(patch.data, isNull);
        expect(patch.queryParameters, isEmpty);
        expect(
          calls(http).last,
          'GET /admin/applications',
          reason: '끝나면 서버 목록을 다시 받는다',
        );
        expect(n.state.acceptingAll, isFalse);
      },
    );

    test('합격시킬 지원서가 없으면 호출하지 않는다', () async {
      final http = serve(items: [app(2, member: true)]);
      final n = ApplicationsNotifier();
      await n.load();
      http.requests.clear();
      expect((await n.acceptAll()).kind, AcceptAllKind.ignored);
      expect(http.requests, isEmpty);
    });

    test('실행 중에 다시 실행하지 않는다 (이중 실행 방지): PATCH는 한 번뿐', () async {
      final gate = Completer<void>();
      final http = serve(
        onAcceptAll: (o) async {
          await gate.future;
          return ok({'accepted': 1, 'skipped': 1, 'skippedAlreadyMember': 1});
        },
      );
      final n = ApplicationsNotifier();
      await n.load();
      final first = n.acceptAll();
      await Future<void>.delayed(Duration.zero);
      expect(n.state.acceptingAll, isTrue);
      expect((await n.acceptAll()).kind, AcceptAllKind.ignored);
      gate.complete();
      expect((await first).kind, AcceptAllKind.done);
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    });

    test('실패하면 서버 목록을 다시 받아 실제 상태를 보여 준다 (failedRechecked)', () async {
      var listCalls = 0;
      final http = serve(
        onList: (o) async {
          listCalls++;
          // 요청은 실패했지만 서버에서는 이미 처리됐다: 다시 받은 목록에는 처리 대기가 없다
          return ok(
            listCalls == 1
                ? [app(1), app(2, member: true)]
                : [app(1, status: 'ACCEPTED'), app(2, member: true)],
          );
        },
        onAcceptAll: (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      final n = ApplicationsNotifier();
      await n.load();
      final out = await n.acceptAll();
      expect(out.kind, AcceptAllKind.failedRechecked);
      expect(out.error, isNotNull);
      expect(n.state.items.first.status, ApplicationStatus.accepted);
      expect(n.state.acceptingAll, isFalse);
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    });

    test('실패하고 서버 목록도 못 받으면 확인하기 전에는 다시 실행하지 못한다 (failedUnverified)', () async {
      var listCalls = 0;
      var acceptFails = true;
      final http = serve(
        onList: (o) async {
          listCalls++;
          if (listCalls == 1) return ok([app(1)]);
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        },
        onAcceptAll: (o) async {
          if (acceptFails) {
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          }
          return ok({'accepted': 1, 'skipped': 0});
        },
      );
      final n = ApplicationsNotifier();
      await n.load();
      expect((await n.acceptAll()).kind, AcceptAllKind.failedUnverified);
      expect(n.state.needsRecheck, isTrue);
      http.requests.clear();
      expect(
        (await n.acceptAll()).kind,
        AcceptAllKind.ignored,
        reason: '확인 전에는 막는다',
      );
      expect(http.requests, isEmpty);
      listCalls = 0; // 서버 목록을 받을 수 있게 되면
      acceptFails = false;
      await n.refresh();
      expect(n.state.needsRecheck, isFalse);
      expect((await n.acceptAll()).kind, AcceptAllKind.done);
    });

    test(
      '지원 접수 열기와 닫기는 isActive를 값으로 정해 보낸다 (PATCH /admin/application-form/toggle?isActive=)',
      () async {
        final http = serve();
        final n = ApplicationsNotifier();
        await n.load();
        http.requests.clear();
        expect(await n.setFormOpen(false), FormToggleResult.done);
        final patch = http.requests.firstWhere((r) => r.method == 'PATCH');
        expect(path(patch), '/admin/application-form/toggle');
        expect(patch.queryParameters, {'isActive': false});
        expect(
          calls(http).last,
          'GET /admin/application-form',
          reason: '끝나면 접수 상태를 다시 받는다',
        );
      },
    );

    test('접수 상태 바꾸기가 실패하면 서버 값으로 맞춘다', () async {
      serve(formOpen: true, onToggle: (o) async => err(500));
      final n = ApplicationsNotifier();
      await n.load();
      expect(await n.setFormOpen(false), FormToggleResult.failedRechecked);
      expect(n.state.formOpen, isTrue);
      expect(n.state.toggling, isFalse);
    });

    test('엑셀 내보내기: 받기 실패와 저장 실패와 성공을 구분하고, 내보내는 중에는 다시 하지 않는다', () async {
      serve();
      final n = ApplicationsNotifier();
      final saved = <Uint8List>[];
      expect(
        (await n.exportExcel(() async => [1, 2], (b) async => saved.add(b))).$1,
        ExportResult.done,
      );
      expect(saved.single, [1, 2]);
      expect(
        (await n.exportExcel(() async => throw 'x', (b) async {})).$1,
        ExportResult.fetchFailed,
      );
      expect(
        (await n.exportExcel(() async => [1], (b) async => throw 'x')).$1,
        ExportResult.saveFailed,
      );
      final gate = Completer<List<int>>();
      final first = n.exportExcel(() => gate.future, (b) async {});
      await Future<void>.delayed(Duration.zero);
      expect(
        (await n.exportExcel(() async => [1], (b) async {})).$1,
        ExportResult.ignored,
      );
      gate.complete([1]);
      await first;
      expect(n.state.exporting, isFalse);
    });
  });

  group('상세', () {
    FakeHttpAdapter serve({
      Map<String, Object?>? record,
      Future<ResponseBody> Function(RequestOptions)? onPatch,
      Future<ResponseBody> Function(RequestOptions)? onGet,
      Future<ResponseBody> Function(RequestOptions)? onMemo,
    }) {
      var current = record ?? app(1);
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        if (o.method == 'GET' && p == '/admin/applications/1') {
          return onGet != null
              ? onGet(o)
              : ok({...current, 'answers': <Object?>[], 'memos': <Object?>[]});
        }
        if (o.method == 'PATCH' && p.startsWith('/admin/applications/1/')) {
          if (onPatch != null) return onPatch(o);
          final next = p.split('/').last == 'accept'
              ? 'ACCEPTED'
              : p.split('/').last == 'reject'
              ? 'REJECTED'
              : 'PENDING';
          current = {...current, 'status': next};
          return ok(null);
        }
        if (p.contains('/memos')) return onMemo != null ? onMemo(o) : ok(null);
        return err(404);
      });
      ApiClient.instance.httpClientAdapter = http;
      return http;
    }

    test('합격, 불합격, 불합격 취소는 기존 경로로 보내고 끝나면 서버 값을 다시 받는다', () async {
      final http = serve();
      final n = ApplicationDetailNotifier(1);
      await n.load();
      http.requests.clear();
      expect(await n.accept(), ApplicationActionResult.done);
      expect(calls(http), [
        'PATCH /admin/applications/1/accept',
        'GET /admin/applications/1',
      ]);
      expect(http.requests.first.data, isNull);
      expect(n.state.record!.status, ApplicationStatus.accepted);

      final http2 = serve();
      final n2 = ApplicationDetailNotifier(1);
      await n2.load();
      http2.requests.clear();
      await n2.reject();
      expect(calls(http2).first, 'PATCH /admin/applications/1/reject');
      http2.requests.clear();
      await n2.cancelReject();
      expect(calls(http2).first, 'PATCH /admin/applications/1/cancel-reject');
      expect(n2.state.record!.status, ApplicationStatus.pending);
    });

    test('이미 부원인 처리 대기 지원서는 합격 요청을 보내지 않는다', () async {
      final http = serve(record: app(1, member: true));
      final n = ApplicationDetailNotifier(1);
      await n.load();
      http.requests.clear();
      expect(await n.accept(), ApplicationActionResult.ignored);
      expect(http.requests, isEmpty);
    });

    test('상태가 맞지 않는 동작은 보내지 않는다 (합격한 지원서의 불합격, 처리 대기의 불합격 취소)', () async {
      final http = serve(record: app(1, status: 'ACCEPTED', member: true));
      final n = ApplicationDetailNotifier(1);
      await n.load();
      http.requests.clear();
      expect(await n.reject(), ApplicationActionResult.ignored);
      expect(await n.cancelReject(), ApplicationActionResult.ignored);
      expect(await n.accept(), ApplicationActionResult.ignored);
      expect(http.requests, isEmpty);
    });

    test(
      '409 APPLICATION_ANONYMIZED는 anonymized이고 서버 값을 다시 받아 화면을 맞춘다 (이미 부원과 구분)',
      () async {
        final http = serve(
          onPatch: (o) async => err(409, 'APPLICATION_ANONYMIZED'),
          onGet: null,
        );
        final n = ApplicationDetailNotifier(1);
        await n.load();
        http.requests.clear();
        expect(await n.accept(), ApplicationActionResult.anonymized);
        expect(calls(http).first, 'PATCH /admin/applications/1/accept');
        expect(calls(http).last, 'GET /admin/applications/1');
        expect(n.state.acting, isFalse);
        expect(n.state.phase, isNot(DetailPhase.gone));
      },
    );

    test(
      '409라도 코드가 다르거나 없으면 이전처럼 alreadyMember이다 (모르는 코드는 기존 문구로 폴백)',
      () async {
        serve(onPatch: (o) async => err(409, 'SOMETHING_NEW'), onGet: null);
        var n = ApplicationDetailNotifier(1);
        await n.load();
        expect(await n.accept(), ApplicationActionResult.alreadyMember);

        serve(
          onPatch: (o) async => jsonResponse(409, {'success': false}),
          onGet: null,
        );
        n = ApplicationDetailNotifier(1);
        await n.load();
        expect(await n.accept(), ApplicationActionResult.alreadyMember);
      },
    );

    test('서버가 409로 막으면 alreadyMember이고 서버 값을 다시 받아 화면을 맞춘다', () async {
      final http = serve(
        onPatch: (o) async => err(409, 'ALREADY_EXISTS'),
        onGet: null,
      );
      final n = ApplicationDetailNotifier(1);
      await n.load();
      http.requests.clear();
      expect(await n.accept(), ApplicationActionResult.alreadyMember);
      expect(calls(http).last, 'GET /admin/applications/1');
      expect(n.state.acting, isFalse);
    });

    test(
      '404는 gone, 그 밖의 실패는 서버 값을 다시 받고 failedRechecked, 다시 못 받으면 failedUnverified',
      () async {
        serve(onPatch: (o) async => err(404, 'RESOURCE_NOT_FOUND'));
        var n = ApplicationDetailNotifier(1);
        await n.load();
        expect(await n.accept(), ApplicationActionResult.gone);
        expect(n.state.phase, DetailPhase.gone);

        serve(onPatch: (o) async => err(500));
        n = ApplicationDetailNotifier(1);
        await n.load();
        expect(await n.reject(), ApplicationActionResult.failedRechecked);
        expect(n.state.lastError, isNotNull);

        var getCalls = 0;
        serve(
          onPatch: (o) async => throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          ),
          onGet: (o) async {
            getCalls++;
            if (getCalls == 1) {
              return ok({
                ...app(1),
                'answers': <Object?>[],
                'memos': <Object?>[],
              });
            }
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          },
        );
        n = ApplicationDetailNotifier(1);
        await n.load();
        expect(await n.reject(), ApplicationActionResult.failedUnverified);
      },
    );

    test('처리 중에는 다시 보내지 않는다 (이중 탭 방지)', () async {
      final gate = Completer<void>();
      final http = serve(
        onPatch: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = ApplicationDetailNotifier(1);
      await n.load();
      final first = n.accept();
      await Future<void>.delayed(Duration.zero);
      expect(n.state.acting, isTrue);
      expect(await n.accept(), ApplicationActionResult.ignored);
      expect(await n.reject(), ApplicationActionResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    });

    test('처리하면 목록을 다시 받게 알린다', () async {
      serve();
      var notified = 0;
      final n = ApplicationDetailNotifier(1, onChanged: () => notified++);
      await n.load();
      await n.accept();
      expect(notified, 1);
    });

    test('메모 추가는 content를 쿼리로 보내고(서버 계약) 빈 메모는 보내지 않는다, 삭제는 DELETE', () async {
      final http = serve();
      final n = ApplicationDetailNotifier(1);
      await n.load();
      http.requests.clear();
      expect(await n.addMemo('   '), MemoResult.ignored);
      expect(http.requests, isEmpty);
      expect(await n.addMemo('  면접 좋음 '), MemoResult.done);
      final post = http.requests.firstWhere((r) => r.method == 'POST');
      expect(path(post), '/admin/applications/1/memos');
      expect(post.queryParameters, {'content': '면접 좋음'});
      expect(
        calls(http).last,
        'GET /admin/applications/1',
        reason: '끝나면 서버의 메모 목록을 다시 받는다',
      );
      http.requests.clear();
      expect(await n.deleteMemo(7), MemoResult.done);
      final del = http.requests.firstWhere((r) => r.method == 'DELETE');
      expect(path(del), '/admin/applications/memos/7');
    });

    test('메모 추가와 삭제 실패는 failed이고 오류를 남긴다. 추가 중에는 다시 추가하지 않는다', () async {
      final gate = Completer<void>();
      serve(
        onMemo: (o) async {
          await gate.future;
          return err(500);
        },
      );
      final n = ApplicationDetailNotifier(1);
      await n.load();
      final first = n.addMemo('가');
      await Future<void>.delayed(Duration.zero);
      expect(await n.addMemo('나'), MemoResult.ignored);
      gate.complete();
      expect(await first, MemoResult.failed);
      expect(n.state.lastError, isNotNull);
      expect(await n.deleteMemo(3), MemoResult.failed);
    });

    test(
      '불러오기 오류: 404는 gone, 서버 오류는 failed이고 조용한 새로고침 실패는 보이던 내용을 지킨다',
      () async {
        serve(onGet: (o) async => err(404));
        var n = ApplicationDetailNotifier(1);
        await n.load();
        expect(n.state.phase, DetailPhase.gone);

        var fail = false;
        serve(
          onGet: (o) async => fail
              ? err(500)
              : ok({...app(1), 'answers': <Object?>[], 'memos': <Object?>[]}),
        );
        n = ApplicationDetailNotifier(1);
        await n.load();
        fail = true;
        await n.refresh();
        expect(n.state.phase, DetailPhase.ready);
        await Future<void>.delayed(Duration.zero);
      },
    );

    test('오류 문구: 404, 409, 오프라인을 구분하고 개인정보와 예외 글자를 담지 않는다', () {
      DioException e(int status) => DioException(
        requestOptions: RequestOptions(path: '/x'),
        response: Response(
          requestOptions: RequestOptions(path: '/x'),
          statusCode: status,
          data: {
            'error': {'code': 'X', 'message': '홍길동 2026101001'},
          },
        ),
        type: DioExceptionType.badResponse,
      );
      expect(applicationErrorMessage(e(404)), contains('찾을 수 없어요'));
      expect(applicationErrorMessage(e(409)), contains('이미 부원'));
      expect(
        applicationErrorMessage(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
        contains('인터넷'),
      );
      expect(
        applicationErrorMessage(StateError('2026101001')),
        isNot(contains('2026101001')),
      );
    });
  });

  savePeriodTests();
}

/// 지원서 관리 화면의 접수 기간 저장과 접수 켜기 (서버 호출의 경로와 값, 순서, 재확인, 부분 실패)
void savePeriodTests() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  String path(RequestOptions o) => o.path.split('/api/v1').last;

  ResponseBody ok(Object? data) => ResponseBody.fromString(
    jsonEncode({'success': true, 'data': data}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  /// 서버가 가진 양식 값 (쓰기가 이 값을 바꾼다)
  FakeHttpAdapter serve({
    required Map<String, Object?> server,
    Future<ResponseBody> Function(RequestOptions)? onPeriod,
    Future<ResponseBody> Function(RequestOptions)? onToggle,
  }) {
    final http = FakeHttpAdapter((o) async {
      final p = path(o);
      if (p == '/admin/application-form' && o.method == 'GET') {
        return ok({
          'id': 1,
          'isActive': server['isActive'],
          'availability': server['availability'],
          'startDate': server['startDate'],
          'endDate': server['endDate'],
          'questions': <Object?>[],
        });
      }
      if (p == '/admin/applications' && o.method == 'GET') return ok([]);
      if (p == '/admin/application-form/period') {
        if (onPeriod != null) return onPeriod(o);
        server['startDate'] = (o.data as Map)['startDate'];
        server['endDate'] = (o.data as Map)['endDate'];
        return ok(null);
      }
      if (p == '/admin/application-form/toggle') {
        if (onToggle != null) return onToggle(o);
        server['isActive'] = o.queryParameters['isActive'];
        server['availability'] = 'OPEN';
        return ok(null);
      }
      return jsonResponse(404, {});
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  List<String> writes(FakeHttpAdapter h) => [
    for (final r in h.requests)
      if (r.method == 'PATCH') '${r.method} ${path(r)}',
  ];

  Map<String, Object?> ended() => {
    'isActive': true,
    'availability': 'ENDED',
    'startDate': '2026-12-01T09:00:00',
    'endDate': '2026-12-10T00:00:00',
  };

  group('접수 기간 저장과 접수 켜기 (지원서 관리)', () {
    test(
      'PATCH period 뒤 PATCH toggle?isActive=true, 각 호출 뒤에 양식을 다시 받아 상태를 갱신한다',
      () async {
        final server = ended();
        final http = serve(server: server);
        final n = ApplicationsNotifier();
        await n.load();
        expect(n.state.formAvailability, FormAvailability.ended);
        http.requests.clear();
        final r = await n.savePeriod(
          DateTime(2026, 12, 1, 9),
          DateTime(2026, 12, 24),
          alsoOpen: true,
        );
        expect(r.result, FormToggleResult.done);
        expect(r.periodSaved, isTrue);
        expect(writes(http), [
          'PATCH /admin/application-form/period',
          'PATCH /admin/application-form/toggle',
        ]);
        final period = http.requests.firstWhere(
          (o) => path(o) == '/admin/application-form/period',
        );
        expect(period.data, {
          'startDate': '2026-12-01T09:00:00.000',
          'endDate': '2026-12-24T00:00:00.000',
        });
        final toggle = http.requests.firstWhere(
          (o) => path(o) == '/admin/application-form/toggle',
        );
        expect(toggle.queryParameters, {'isActive': true});
        final order = [for (final q in http.requests) '${q.method} ${path(q)}'];
        expect(order, [
          'PATCH /admin/application-form/period',
          'GET /admin/application-form',
          'PATCH /admin/application-form/toggle',
          'GET /admin/application-form',
        ]);
        expect(n.state.formAvailability, FormAvailability.open);
        expect(n.state.toggling, isFalse);
      },
    );

    test('마감 없음(null)도 그대로 보낸다', () async {
      final server = ended();
      final http = serve(server: server);
      final n = ApplicationsNotifier();
      await n.load();
      http.requests.clear();
      await n.savePeriod(null, null, alsoOpen: false);
      expect(writes(http), ['PATCH /admin/application-form/period']);
      expect(http.requests.firstWhere((o) => o.method == 'PATCH').data, {
        'startDate': null,
        'endDate': null,
      });
    });

    test('기간 저장이 실패하면 접수 켜기는 부르지 않고 서버 값을 다시 받는다', () async {
      final http = serve(
        server: ended(),
        onPeriod: (o) async => jsonResponse(500, {
          'success': false,
          'error': {'code': 'X', 'message': 'm'},
        }),
      );
      final n = ApplicationsNotifier();
      await n.load();
      http.requests.clear();
      final r = await n.savePeriod(
        null,
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isFalse);
      expect(r.result, FormToggleResult.failedRechecked);
      expect(writes(http), ['PATCH /admin/application-form/period']);
      expect(http.requests.last.method, 'GET');
      expect(n.state.toggling, isFalse);
      expect(n.lastFormError, isNotNull);
    });

    test('기간은 저장됐고 접수 켜기가 실패하면 periodSaved true', () async {
      final server = ended();
      serve(
        server: server,
        onToggle: (o) async => jsonResponse(500, {
          'success': false,
          'error': {'code': 'X', 'message': 'm'},
        }),
      );
      final n = ApplicationsNotifier();
      await n.load();
      final r = await n.savePeriod(
        null,
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isTrue);
      expect(r.result, FormToggleResult.failedRechecked);
      expect(n.state.formPeriod!.end, DateTime(2026, 12, 24));
    });

    test('기간 저장 응답을 놓쳤어도 서버가 이미 그 기간이면 처리된 것으로 본다', () async {
      final server = ended();
      serve(
        server: server,
        onPeriod: (o) async {
          server['startDate'] = (o.data as Map)['startDate'];
          server['endDate'] = (o.data as Map)['endDate'];
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = ApplicationsNotifier();
      await n.load();
      final r = await n.savePeriod(
        DateTime(2026, 12, 1, 9),
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isTrue);
      expect(r.result, FormToggleResult.done);
      expect(n.state.formAvailability, FormAvailability.open);
    });

    test('처리 중에는 다시 부르지 않는다', () async {
      final server = ended();
      final gate = Completer<void>();
      final http = serve(
        server: server,
        onPeriod: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = ApplicationsNotifier();
      await n.load();
      http.requests.clear();
      final first = n.savePeriod(null, DateTime(2026, 12, 24), alsoOpen: false);
      await Future<void>.delayed(Duration.zero);
      final second = await n.savePeriod(null, null, alsoOpen: false);
      expect(second.result, FormToggleResult.ignored);
      gate.complete();
      await first;
      expect(writes(http).length, 1);
    });
  });
}

const _absent = Object();
