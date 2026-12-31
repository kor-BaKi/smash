import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/settlement/settlement_model.dart';
import 'package:app/features/settlement/settlement_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 정산 서버 호출 4개의 경로, 값, 순서와 실패별 동작 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  late SettlementNotifier notifier;
  const key = (activityId: 1, groupId: 3);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    notifier = SettlementNotifier(key);
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    notifier.dispose();
  });

  FakeHttpAdapter serve(Future<ResponseBody> Function(RequestOptions o) h) {
    final adapter = FakeHttpAdapter(h);
    ApiClient.instance.httpClientAdapter = adapter;
    return adapter;
  }

  Map<String, Object?> json({
    List<Map<String, Object?>>? payments,
    String bank = '국민은행',
    String number = '123-456',
  }) => {
    'id': 7,
    'payerName': '김결제',
    'payerUserId': 9,
    'totalAmount': 12000,
    'amountPerPerson': 3000,
    'accountBank': bank,
    'accountNumber': number,
    'payments':
        payments ??
        [
          {'userId': 1, 'userName': '테스트', 'isPaid': false, 'paidAt': null},
          {
            'userId': 2,
            'userName': '하늘',
            'isPaid': true,
            'paidAt': '2026-12-09T14:30',
          },
        ],
  };

  ResponseBody ok(Object? data) =>
      jsonResponse(200, {'success': true, 'data': data});
  ResponseBody err(int status, String code) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  const input = SettlementInput(
    totalAmount: 12000,
    bank: '국민은행',
    account: '123-456-789012',
    notify: true,
  );

  List<String> calls(FakeHttpAdapter http) => [
    for (final r in http.requests)
      '${r.method} ${r.path.split('/api/v1').last}',
  ];

  group('조회 GET', () {
    test('경로는 활동과 호차이고 응답을 읽는다', () async {
      final http = serve((o) async => ok(json()));
      await notifier.load();
      expect(calls(http), ['GET /activities/1/transport-groups/3/settlement']);
      final s = notifier.state;
      expect(s.phase, SettlementPhase.ready);
      expect(s.info!.payerName, '김결제');
      expect(s.info!.payerUserId, 9);
      expect(s.info!.amountPerPerson, 3000);
      expect(s.info!.payments.map((p) => p.userName), ['테스트', '하늘']);
      expect(s.info!.payments[1].isPaid, isTrue);
      expect(s.info!.payments[1].paidAt, '2026-12-09T14:30');
    });

    test('404는 아직 정산이 없다는 뜻이다 (오류가 아니다)', () async {
      serve((o) async => err(404, 'RESOURCE_NOT_FOUND'));
      await notifier.load();
      expect(notifier.state.phase, SettlementPhase.none);
      expect(notifier.state.info, isNull);
    });

    test('403은 탑승자가 아니다', () async {
      serve((o) async => err(403, 'FORBIDDEN'));
      await notifier.load();
      expect(notifier.state.phase, SettlementPhase.forbidden);
    });

    test('500과 네트워크 오류는 불러오지 못함이다', () async {
      serve((o) async => err(500, 'SERVER_ERROR'));
      await notifier.load();
      expect(notifier.state.phase, SettlementPhase.failed);
      expect(notifier.state.loadError, isA<DioException>());
      serve(
        (o) async => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      await notifier.load();
      expect(notifier.state.phase, SettlementPhase.failed);
    });

    test('이미 정산을 보고 있을 때의 조용한 갱신 실패는 보이던 정산을 그대로 둔다', () async {
      serve((o) async => ok(json()));
      await notifier.load();
      serve((o) async => err(500, 'SERVER_ERROR'));
      await notifier.load(silent: true);
      expect(notifier.state.phase, SettlementPhase.ready);
      expect(notifier.state.info, isNotNull);
    });

    test('갱신에서 정산이 사라졌으면(404) 정산 없음으로 바뀐다', () async {
      serve((o) async => ok(json()));
      await notifier.load();
      serve((o) async => err(404, 'RESOURCE_NOT_FOUND'));
      await notifier.load(silent: true);
      expect(notifier.state.phase, SettlementPhase.none);
    });

    test('늦게 온 옛 응답이 새 응답을 덮어쓰지 않는다', () async {
      final first = Completer<ResponseBody>();
      final second = Completer<ResponseBody>();
      var n = 0;
      serve((o) => (++n == 1 ? first : second).future);
      final a = notifier.load();
      final b = notifier.load(silent: true);
      second.complete(ok(json(payments: [])));
      await b;
      first.complete(err(404, 'RESOURCE_NOT_FOUND'));
      await a;
      expect(notifier.state.phase, SettlementPhase.ready);
    });
  });

  group('등록 POST', () {
    test('경로와 보내는 값이 서버 계약 그대로이다', () async {
      final http = serve((o) async => ok(json()));
      final result = await notifier.create(input);
      expect(result, SettlementCreateResult.created);
      final r = http.requests.single;
      expect(r.method, 'POST');
      expect(r.path, endsWith('/activities/1/transport-groups/3/settlement'));
      expect(r.data, {
        'totalAmount': 12000,
        'accountBank': '국민은행',
        'accountNumber': '123-456-789012',
        'sendNotification': true,
      });
      expect(notifier.state.phase, SettlementPhase.ready);
      expect(notifier.state.info!.id, 7);
    });

    test('알림을 끄면 sendNotification이 false이다', () async {
      final http = serve((o) async => ok(json()));
      await notifier.create(
        const SettlementInput(
          totalAmount: 5000,
          bank: '신한은행',
          account: '110-123-456789',
          notify: false,
        ),
      );
      expect((http.requests.single.data as Map)['sendNotification'], false);
    });

    test('등록 중에 다시 부르면 아무 요청도 만들지 않는다 (busy)', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        await gate.future;
        return ok(json());
      });
      final first = notifier.create(input);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifier.state.submitting, isTrue);
      expect(await notifier.create(input), SettlementCreateResult.busy);
      gate.complete();
      expect(await first, SettlementCreateResult.created);
      expect(http.requests, hasLength(1));
      expect(notifier.state.submitting, isFalse);
    });

    test('409면 등록하지 않고 정산을 다시 불러와 보인다', () async {
      var posts = 0;
      final http = serve((o) async {
        if (o.method == 'POST') {
          posts++;
          return err(409, 'ALREADY_EXISTS');
        }
        return ok(json());
      });
      final result = await notifier.create(input);
      expect(result, SettlementCreateResult.alreadyExisted);
      expect(posts, 1);
      expect(calls(http), [
        'POST /activities/1/transport-groups/3/settlement',
        'GET /activities/1/transport-groups/3/settlement',
      ]);
      expect(notifier.state.phase, SettlementPhase.ready);
      expect(notifier.state.info, isNotNull);
      expect(notifier.state.submitting, isFalse);
    });

    test('403은 탑승자가 아님, 404는 호차 없음, 400은 입력 오류', () async {
      serve((o) async => err(403, 'FORBIDDEN'));
      expect(await notifier.create(input), SettlementCreateResult.forbidden);
      expect(notifier.state.phase, SettlementPhase.forbidden);
      notifier = SettlementNotifier(key);
      serve((o) async => err(404, 'RESOURCE_NOT_FOUND'));
      expect(await notifier.create(input), SettlementCreateResult.groupGone);
      serve((o) async => err(400, 'INVALID_INPUT'));
      expect(await notifier.create(input), SettlementCreateResult.invalid);
    });

    test('네트워크 실패 뒤 다시 등록하면 먼저 GET으로 이미 등록됐는지 확인하고, 있으면 등록하지 않는다', () async {
      var registered = false;
      final http = serve((o) async {
        if (o.method == 'POST') {
          registered = true; // 서버에는 등록됐지만 응답이 끊겼다
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return registered ? ok(json()) : err(404, 'RESOURCE_NOT_FOUND');
      });
      expect(await notifier.create(input), SettlementCreateResult.failed);
      expect(calls(http), ['POST /activities/1/transport-groups/3/settlement']);

      expect(
        await notifier.create(input),
        SettlementCreateResult.alreadyExisted,
      );
      expect(calls(http).skip(1), [
        'GET /activities/1/transport-groups/3/settlement',
      ]);
      expect(
        http.requests.where((r) => r.method == 'POST'),
        hasLength(1),
        reason: '두 번째 POST가 없다',
      );
      expect(notifier.state.phase, SettlementPhase.ready);
    });

    test('실패 뒤 조회가 404면(등록되지 않음) 이어서 등록한다', () async {
      var attempt = 0;
      final http = serve((o) async {
        if (o.method == 'POST') {
          if (++attempt == 1) return err(500, 'SERVER_ERROR');
          return ok(json());
        }
        return err(404, 'RESOURCE_NOT_FOUND');
      });
      expect(await notifier.create(input), SettlementCreateResult.failed);
      expect(await notifier.create(input), SettlementCreateResult.created);
      expect(calls(http), [
        'POST /activities/1/transport-groups/3/settlement',
        'GET /activities/1/transport-groups/3/settlement',
        'POST /activities/1/transport-groups/3/settlement',
      ]);
    });

    test('실패 뒤 조회도 실패하면 등록하지 않고 실패로 돌려준다 (여전히 모른다)', () async {
      final http = serve((o) async => err(500, 'SERVER_ERROR'));
      expect(await notifier.create(input), SettlementCreateResult.failed);
      expect(await notifier.create(input), SettlementCreateResult.failed);
      expect(http.requests.where((r) => r.method == 'POST'), hasLength(1));
    });

    test('실패 뒤 조회가 403이면 탑승자가 아니다', () async {
      var first = true;
      serve((o) async {
        if (o.method == 'POST' && first) {
          first = false;
          return err(500, 'SERVER_ERROR');
        }
        return err(403, 'FORBIDDEN');
      });
      await notifier.create(input);
      expect(await notifier.create(input), SettlementCreateResult.forbidden);
    });

    test('등록 성공 뒤에는 다음 등록(삭제 후 재등록)에서 먼저 조회하지 않는다', () async {
      final http = serve((o) async => ok(json()));
      await notifier.create(input);
      await notifier.create(input);
      expect(http.requests.where((r) => r.method == 'GET'), isEmpty);
    });
  });

  group('납부 확인 PATCH', () {
    SettlementNotifier loaded() => notifier;

    test('경로는 정산 id와 탑승자 id이고, 본문은 바꿀 값이며, 뒤에 GET으로 다시 받는다', () async {
      final http = serve((o) async {
        if (o.method == 'PATCH') return ok(null);
        return ok(json());
      });
      await loaded().load();
      http.requests.clear();
      final result = await notifier.togglePayment(1);
      expect(result, SettlementToggleResult.done);
      expect(calls(http), [
        'PATCH /settlements/7/payments/1',
        'GET /activities/1/transport-groups/3/settlement',
      ]);
      expect(http.requests.first.data, {'paid': true});

      http.requests.clear();
      await notifier.togglePayment(2); // 이미 확인된 사람은 되돌린다
      expect(calls(http).first, 'PATCH /settlements/7/payments/2');
      expect(http.requests.first.data, {'paid': false});
    });

    test('요청 중에는 화면이 바로 바뀌고(낙관적), 서버 응답이 오면 서버 값으로 맞춘다', () async {
      final gate = Completer<void>();
      var paid = false;
      serve((o) async {
        if (o.method == 'PATCH') {
          await gate.future;
          paid = true;
          return ok(null);
        }
        return ok(
          json(
            payments: [
              {
                'userId': 1,
                'userName': '테스트',
                'isPaid': paid,
                'paidAt': paid ? '2026-12-09T15:00' : null,
              },
            ],
          ),
        );
      });
      await notifier.load();
      final future = notifier.togglePayment(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifier.state.busyUserIds, {1});
      expect(
        notifier.state.info!.paymentOf(1)!.isPaid,
        isTrue,
        reason: '바로 바뀌어 보인다',
      );
      gate.complete();
      await future;
      expect(notifier.state.busyUserIds, isEmpty);
      expect(notifier.state.info!.paymentOf(1)!.paidAt, '2026-12-09T15:00');
    });

    test('같은 사람의 확인이 진행 중이면 다시 눌러도 무시한다 (null, 호출 없음)', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        if (o.method == 'PATCH') {
          await gate.future;
          return ok(null);
        }
        return ok(json());
      });
      await notifier.load();
      final first = notifier.togglePayment(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(await notifier.togglePayment(1), SettlementToggleResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    });

    test('다른 사람은 동시에 처리할 수 있다', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        if (o.method == 'PATCH') {
          await gate.future;
          return ok(null);
        }
        return ok(json());
      });
      await notifier.load();
      final a = notifier.togglePayment(1);
      final b = notifier.togglePayment(2);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifier.state.busyUserIds, {1, 2});
      gate.complete();
      await Future.wait([a, b]);
      expect(
        {
          for (final r in http.requests)
            if (r.method == 'PATCH') r.path.split('/').last: r.data,
        },
        {
          '1': {'paid': true},
          '2': {'paid': false},
        },
      );
    });

    // 서버가 처리했는지 모르는 실패 (시간 초과, 연결 끊김, 서버 오류)
    final failures = <String, Future<ResponseBody> Function(RequestOptions)>{
      '시간 초과': (o) async => throw DioException(
        requestOptions: o,
        type: DioExceptionType.receiveTimeout,
      ),
      '연결 끊김': (o) async => throw DioException(
        requestOptions: o,
        type: DioExceptionType.connectionError,
      ),
      '서버 오류(500)': (o) async => err(500, 'SERVER_ERROR'),
      '권한 없음(403)': (o) async => err(403, 'FORBIDDEN'),
    };
    for (final entry in failures.entries) {
      test(
        '${entry.key}: 되돌리기 전에 GET으로 서버 상태를 받는다 (처리 안 됨 → 서버 값으로 맞춘다)',
        () async {
          final http = serve((o) async {
            if (o.method == 'PATCH') return entry.value(o);
            return ok(json());
          });
          await notifier.load();
          http.requests.clear();
          expect(
            await notifier.togglePayment(1),
            SettlementToggleResult.notApplied,
          );
          expect(notifier.state.info!.paymentOf(1)!.isPaid, isFalse);
          expect(notifier.state.busyUserIds, isEmpty);
          expect(calls(http), [
            'PATCH /settlements/7/payments/1',
            'GET /activities/1/transport-groups/3/settlement',
          ]);
          expect(http.requests.first.data, {'paid': true});
        },
      );
    }

    test('응답만 실패하고 서버는 처리했으면 서버 값(확인됨)을 보이고 되돌리지 않는다', () async {
      var applied = false;
      final http = serve((o) async {
        if (o.method == 'PATCH') {
          applied = true;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return ok(
          json(
            payments: [
              {
                'userId': 1,
                'userName': '테스트',
                'isPaid': applied,
                'paidAt': applied ? '2026-12-09T15:00' : null,
              },
            ],
          ),
        );
      });
      await notifier.load();
      http.requests.clear();
      expect(
        await notifier.togglePayment(1),
        SettlementToggleResult.appliedDespiteError,
      );
      expect(notifier.state.info!.paymentOf(1)!.isPaid, isTrue);
      expect(notifier.state.info!.paymentOf(1)!.paidAt, '2026-12-09T15:00');
      expect(calls(http).last, startsWith('GET '));
    });

    test('확인한 사람을 되돌리다 응답만 실패해도 서버가 되돌렸으면 그대로 맞춘다', () async {
      var applied = false;
      serve((o) async {
        if (o.method == 'PATCH') {
          applied = true;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return ok(
          json(
            payments: [
              {
                'userId': 2,
                'userName': '하늘',
                'isPaid': !applied,
                'paidAt': applied ? null : '2026-12-09T14:30',
              },
            ],
          ),
        );
      });
      await notifier.load();
      expect(
        await notifier.togglePayment(2),
        SettlementToggleResult.appliedDespiteError,
      );
      expect(notifier.state.info!.paymentOf(2)!.isPaid, isFalse);
      expect(notifier.state.info!.paymentOf(2)!.paidAt, isNull);
    });

    test('GET도 실패할 때만 눌렀던 것을 되돌린다 (확인한 시각도 그대로)', () async {
      var loads = 0;
      serve((o) async {
        if (o.method == 'PATCH') return err(500, 'SERVER_ERROR');
        loads++;
        return loads == 1 ? ok(json()) : err(500, 'SERVER_ERROR');
      });
      await notifier.load();
      expect(
        await notifier.togglePayment(1),
        SettlementToggleResult.revertedUnverified,
      );
      expect(notifier.state.info!.paymentOf(1)!.isPaid, isFalse);
      expect(notifier.state.busyUserIds, isEmpty);
      expect(
        await notifier.togglePayment(2),
        SettlementToggleResult.revertedUnverified,
      );
      expect(notifier.state.info!.paymentOf(2)!.isPaid, isTrue);
      expect(notifier.state.info!.paymentOf(2)!.paidAt, '2026-12-09T14:30');
    });

    test('서버 상태를 받는 동안에도 같은 사람은 잠겨 있어 다시 눌러도 PATCH가 한 번뿐이다', () async {
      final gate = Completer<void>();
      var loads = 0;
      final http = serve((o) async {
        if (o.method == 'PATCH') return err(500, 'SERVER_ERROR');
        loads++;
        if (loads == 2) await gate.future;
        return ok(json());
      });
      await notifier.load();
      final first = notifier.togglePayment(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifier.state.busyUserIds, {1});
      expect(await notifier.togglePayment(1), SettlementToggleResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'PATCH'), hasLength(1));
      expect(notifier.state.busyUserIds, isEmpty);
    });

    test('실패한 사이 정산이 없어졌으면(404) 화면이 그 상태를 보인다', () async {
      var loads = 0;
      serve((o) async {
        if (o.method == 'PATCH') return err(404, 'RESOURCE_NOT_FOUND');
        loads++;
        return loads == 1 ? ok(json()) : err(404, 'RESOURCE_NOT_FOUND');
      });
      await notifier.load();
      expect(await notifier.togglePayment(1), SettlementToggleResult.ignored);
      expect(notifier.state.phase, SettlementPhase.none);
    });

    test('없는 탑승자나 정산이 없을 때는 아무것도 하지 않는다', () async {
      final http = serve((o) async => ok(json()));
      expect(await notifier.togglePayment(1), SettlementToggleResult.ignored);
      await notifier.load();
      http.requests.clear();
      expect(await notifier.togglePayment(99), SettlementToggleResult.ignored);
      expect(http.requests, isEmpty);
    });
  });

  group('삭제 DELETE', () {
    test('경로는 정산 id이고 삭제하면 정산 없음이 된다 (본문과 알림 호출이 없다)', () async {
      final http = serve(
        (o) async => o.method == 'DELETE' ? ok(null) : ok(json()),
      );
      await notifier.load();
      http.requests.clear();
      expect(await notifier.delete(), SettlementDeleteResult.deleted);
      expect(calls(http), ['DELETE /settlements/7']);
      expect(notifier.state.phase, SettlementPhase.none);
      expect(notifier.state.info, isNull);
    });

    test('이미 없으면(404) 삭제된 것과 같다', () async {
      serve(
        (o) async =>
            o.method == 'DELETE' ? err(404, 'RESOURCE_NOT_FOUND') : ok(json()),
      );
      await notifier.load();
      expect(await notifier.delete(), SettlementDeleteResult.deleted);
      expect(notifier.state.phase, SettlementPhase.none);
    });

    test('403과 실패는 정산을 그대로 둔다', () async {
      serve(
        (o) async => o.method == 'DELETE' ? err(403, 'FORBIDDEN') : ok(json()),
      );
      await notifier.load();
      expect(await notifier.delete(), SettlementDeleteResult.forbidden);
      expect(notifier.state.info, isNotNull);
      serve(
        (o) async =>
            o.method == 'DELETE' ? err(500, 'SERVER_ERROR') : ok(json()),
      );
      expect(await notifier.delete(), SettlementDeleteResult.failed);
      expect(notifier.state.phase, SettlementPhase.ready);
      expect(notifier.state.deleting, isFalse);
    });

    test('시간 초과로 실패해도 서버에서 지워졌으면 지워진 것으로 본다 (GET이 404)', () async {
      var deleted = false;
      final http = serve((o) async {
        if (o.method == 'DELETE') {
          deleted = true;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return deleted ? err(404, 'RESOURCE_NOT_FOUND') : ok(json());
      });
      await notifier.load();
      http.requests.clear();
      expect(await notifier.delete(), SettlementDeleteResult.deleted);
      expect(notifier.state.phase, SettlementPhase.none);
      expect(calls(http), [
        'DELETE /settlements/7',
        'GET /activities/1/transport-groups/3/settlement',
      ]);
    });

    test('시간 초과로 실패했고 서버에 정산이 남아 있으면 실패이고 다시 지울 수 있다', () async {
      var timeouts = 1;
      final http = serve((o) async {
        if (o.method == 'DELETE') {
          if (timeouts-- > 0) {
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.receiveTimeout,
            );
          }
          return ok(null);
        }
        return ok(json());
      });
      await notifier.load();
      expect(await notifier.delete(), SettlementDeleteResult.failed);
      expect(notifier.state.info, isNotNull);
      expect(notifier.state.deleting, isFalse);
      expect(await notifier.delete(), SettlementDeleteResult.deleted);
      expect(http.requests.where((r) => r.method == 'DELETE'), hasLength(2));
    });

    test('삭제 중에 또 부르면 무시한다', () async {
      final gate = Completer<void>();
      final http = serve((o) async {
        if (o.method == 'DELETE') {
          await gate.future;
          return ok(null);
        }
        return ok(json());
      });
      await notifier.load();
      final first = notifier.delete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(await notifier.delete(), SettlementDeleteResult.busy);
      gate.complete();
      await first;
      expect(http.requests.where((r) => r.method == 'DELETE'), hasLength(1));
    });
  });

  group('계좌번호 보호와 모델', () {
    test('정산과 입력을 글자로 바꿔도 계좌번호가 나오지 않는다 (로그와 오류 보고에 섞이지 않게)', () {
      final info = SettlementInfo.fromJson(json(number: '123-456-789'));
      expect(info.toString(), isNot(contains('123-456')));
      expect(input.toString(), isNot(contains('123-456')));
    });

    test('계좌 정보가 "-"이면 계좌 없음이다 (탈퇴한 결제자)', () {
      expect(
        SettlementInfo.fromJson(json(bank: '-', number: '-')).hasAccount,
        isFalse,
      );
      expect(
        SettlementInfo.fromJson(json(bank: '', number: '')).hasAccount,
        isFalse,
      );
      expect(SettlementInfo.fromJson(json()).hasAccount, isTrue);
    });

    test('받을 금액과 확인한 금액은 1인당 금액 × 사람 수이다', () {
      final info = SettlementInfo.fromJson(json());
      expect(info.riderCount, 2);
      expect(info.confirmedCount, 1);
      expect(info.receivableTotal, 6000);
      expect(info.confirmedTotal, 3000);
    });
  });
}
