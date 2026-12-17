import 'dart:async';
import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/application_form/form_models.dart';
import 'package:app/features/application_form/form_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출의 경로와 값(바뀌지 않았음), 이중 실행 방지, 실패 뒤 서버 재확인, 오류 종류 (진짜 notifier + 가짜 서버)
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

  Map<String, Object?> q(
    int id,
    String content, {
    String type = 'TEXT',
    bool required = true,
    String? options,
    int? order,
  }) => {
    'id': id,
    'content': content,
    'questionType': type,
    'isRequired': required,
    'orderIndex': order ?? id - 1,
    'options': options,
  };

  /// 서버의 현재 양식 (함수라서 테스트 중에 바꿀 수 있다)
  Map<String, Object?> formJson({
    int id = 7,
    bool active = true,
    List<Map<String, Object?>>? questions,
  }) => {
    'id': id,
    'isActive': active,
    'startDate': '2026-12-01T09:00:00',
    'endDate': '2026-12-20T18:00:00',
    'questions': questions ?? [q(1, '가'), q(2, '나'), q(3, '다')],
  };

  String path(RequestOptions o) => o.path.split('/api/v1').last;
  List<String> calls(FakeHttpAdapter h) => [
    for (final r in h.requests) '${r.method} ${path(r)}',
  ];

  FakeHttpAdapter serve({
    required Map<String, Object?> Function() form,
    List<Object?> Function()? applications,
    Future<ResponseBody> Function(RequestOptions)? onWrite,
    Future<ResponseBody> Function(RequestOptions)? onGetForm,
  }) {
    final http = FakeHttpAdapter((o) async {
      final p = path(o);
      if (o.method == 'GET' && p == '/admin/application-form') {
        return onGetForm != null ? onGetForm(o) : ok(form());
      }
      if (o.method == 'GET' && p == '/admin/applications') {
        return applications == null ? err(500) : ok(applications());
      }
      if (onWrite != null) return onWrite(o);
      return ok(form());
    });
    ApiClient.instance.httpClientAdapter = http;
    return http;
  }

  group('불러오기', () {
    test('양식과 지원서를 받아 질문을 순서대로 놓고, 모르는 질문 종류는 건너뛴다', () async {
      final http = serve(
        form: () => formJson(
          questions: [
            q(2, '둘째'),
            q(1, '첫째'),
            q(9, '새 종류', type: 'FILE'),
          ],
        ),
        applications: () => [
          {'status': 'PENDING'},
          {'status': 'PENDING'},
          {'status': 'ACCEPTED'},
        ],
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(calls(http), [
        'GET /admin/application-form',
        'GET /admin/applications',
      ]);
      expect(n.state.phase, FormPhase.ready);
      expect(
        [for (final x in n.state.form!.questions) x.content],
        ['첫째', '둘째'],
      );
      expect(n.state.form!.isActive, isTrue);
      expect(n.state.counts!.total, 3);
      expect(n.state.counts!.pending, 2);
    });

    test('지원서 수를 못 받아도 양식은 보인다', () async {
      serve(form: () => formJson());
      final n = FormManagementNotifier();
      await n.load();
      expect(n.state.phase, FormPhase.ready);
      expect(n.state.counts, isNull);
    });

    test('404는 양식이 없는 상태로, 500은 불러오기 실패로 구분한다', () async {
      serve(form: () => formJson(), onGetForm: (_) async => err(404));
      final n = FormManagementNotifier();
      await n.load();
      expect(n.state.phase, FormPhase.failed);
      expect(isFormNotFound(n.state.loadError), isTrue);

      serve(form: () => formJson(), onGetForm: (_) async => err(500));
      final n2 = FormManagementNotifier();
      await n2.load();
      expect(n2.state.phase, FormPhase.failed);
      expect(isFormNotFound(n2.state.loadError), isFalse);
    });

    test('조용한 새로고침이 실패해도 보이던 양식을 지우지 않는다', () async {
      var fail = false;
      serve(
        form: () => formJson(),
        onGetForm: (_) async => fail ? err(500) : ok(formJson()),
      );
      final n = FormManagementNotifier();
      await n.load();
      fail = true;
      await n.refresh();
      expect(n.state.phase, FormPhase.ready);
      expect(n.state.form!.questions.length, 3);
    });
  });

  group('요청 경로와 값', () {
    test('질문 추가: 하나 고르기는 선택지를 보내고 글은 보내지 않는다', () async {
      var added = <Map<String, Object?>>[];
      final http = serve(
        form: () => formJson(questions: [q(1, '가'), ...added]),
        onWrite: (o) async {
          added = [q(2, '새 질문', type: 'SELECT', options: '있음, 없음')];
          return ok(formJson());
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final r = await n.addQuestion(
        const NewQuestionInput(
          content: ' 새 질문 ',
          kind: QuestionKind.select,
          isRequired: false,
          options: ' 있음, 없음 ',
        ),
      );
      expect(r, FormWriteResult.done);
      final post = http.requests.firstWhere((o) => o.method == 'POST');
      expect(path(post), '/admin/application-form/questions');
      expect(post.data, {
        'content': '새 질문',
        'questionType': 'SELECT',
        'isRequired': false,
        'orderIndex': 0,
        'options': '있음, 없음',
      });

      await n.addQuestion(
        const NewQuestionInput(
          content: '글',
          kind: QuestionKind.text,
          isRequired: true,
          options: '남은 선택지',
        ),
      );
      final text = http.requests.where((o) => o.method == 'POST').last;
      expect((text.data as Map).containsKey('options'), isFalse);
      expect((text.data as Map)['questionType'], 'TEXT');
    });

    test('질문 삭제: DELETE /admin/application-form/questions/{id}', () async {
      final http = serve(form: () => formJson());
      final n = FormManagementNotifier();
      await n.load();
      await n.deleteQuestion(2);
      final d = http.requests.firstWhere((o) => o.method == 'DELETE');
      expect(path(d), '/admin/application-form/questions/2');
    });

    test('위로 옮기기: 옮긴 뒤의 질문 id 순서를 통째로 PATCH로 보낸다', () async {
      final http = serve(form: () => formJson());
      final n = FormManagementNotifier();
      await n.load();
      await n.moveQuestion(3, -1);
      final p = http.requests.firstWhere((o) => o.method == 'PATCH');
      expect(path(p), '/admin/application-form/questions/order');
      expect(p.data, [1, 3, 2]);
    });

    test('아래로 옮기기와 맨 위, 맨 아래는 서버를 부르지 않는다', () async {
      final http = serve(form: () => formJson());
      final n = FormManagementNotifier();
      await n.load();
      await n.moveQuestion(1, 1);
      expect(http.requests.firstWhere((o) => o.method == 'PATCH').data, [
        2,
        1,
        3,
      ]);
      final before = http.requests.length;
      expect(await n.moveQuestion(1, -1), FormWriteResult.ignored);
      expect(await n.moveQuestion(3, 1), FormWriteResult.ignored);
      expect(await n.moveQuestion(99, 1), FormWriteResult.ignored);
      expect(http.requests.length, before);
    });

    test('지원 기간: PATCH /admin/application-form/period에 시작과 마감을 보낸다', () async {
      final http = serve(form: () => formJson());
      final n = FormManagementNotifier();
      await n.load();
      await n.setPeriod(DateTime(2026, 12, 2, 9), null);
      final p = http.requests.firstWhere((o) => o.method == 'PATCH');
      expect(path(p), '/admin/application-form/period');
      expect(p.data, {'startDate': '2026-12-02T09:00:00.000', 'endDate': null});
    });

    test('새 양식 만들기: POST /admin/application-form에 이전 질문 복사 여부를 보낸다', () async {
      var id = 7;
      final http = serve(
        form: () => formJson(id: id),
        onWrite: (o) async {
          id = 8;
          return ok(formJson(id: 8));
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.createForm(copyQuestions: false), FormWriteResult.done);
      final post = http.requests.firstWhere((o) => o.method == 'POST');
      expect(path(post), '/admin/application-form');
      expect(post.data, {'copyQuestions': false});
      expect(n.state.form!.id, 8);
    });

    test('양식이 하나도 없을 때 첫 양식을 만들 수 있다', () async {
      var created = false;
      final http = serve(
        form: () => formJson(),
        onGetForm: (_) async => created ? ok(formJson()) : err(404),
        onWrite: (o) async {
          created = true;
          return ok(formJson());
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(n.state.phase, FormPhase.failed);
      expect(await n.createForm(copyQuestions: true), FormWriteResult.done);
      final post = http.requests.firstWhere((o) => o.method == 'POST');
      expect(post.data, {'copyQuestions': false});
      expect(n.state.phase, FormPhase.ready);
    });
  });

  group('지원 접수 열기와 마감', () {
    test(
      'PATCH /admin/application-form/toggle?isActive=값 (지원서 관리와 같은 호출)',
      () async {
        var active = true;
        final http = serve(
          form: () => formJson(active: active),
          onWrite: (o) async {
            active = o.queryParameters['isActive'] as bool;
            return ok(null);
          },
        );
        final n = FormManagementNotifier();
        await n.load();
        expect(await n.setActive(false), FormWriteResult.done);
        final p = http.requests.firstWhere((o) => o.method == 'PATCH');
        expect(path(p), '/admin/application-form/toggle');
        expect(p.queryParameters, {'isActive': false});
        expect(p.data, isNull);
        expect(n.state.form!.isActive, isFalse, reason: '끝나면 서버 값을 다시 받는다');

        expect(await n.setActive(true), FormWriteResult.done);
        expect(
          http.requests.where((o) => o.method == 'PATCH').last.queryParameters,
          {'isActive': true},
        );
        expect(n.state.form!.isActive, isTrue);
      },
    );

    test('응답을 놓쳤어도 서버가 이미 원하는 값이면 처리된 것으로 본다', () async {
      var active = true;
      serve(
        form: () => formJson(active: active),
        onWrite: (o) async {
          active = false;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.setActive(false), FormWriteResult.doneAfterError);
    });

    test('실패하면 서버 값을 다시 받아 맞추고, 처리 중에는 한 번만 간다', () async {
      final gate = Completer<void>();
      final http = serve(
        form: () => formJson(),
        onWrite: (o) async {
          await gate.future;
          return err(500, 'SERVER_ERROR');
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final first = n.setActive(false);
      await Future<void>.delayed(Duration.zero);
      expect(await n.setActive(false), FormWriteResult.ignored);
      gate.complete();
      expect(await first, FormWriteResult.failedRechecked);
      expect(http.requests.where((o) => o.method == 'PATCH').length, 1);
      expect(n.state.form!.isActive, isTrue);
    });
  });

  group('기간 저장과 접수 켜기', () {
    List<String> writes(FakeHttpAdapter h) => [
      for (final r in h.requests)
        if (r.method != 'GET') '${r.method} ${path(r)}',
    ];

    test(
      '기간 저장 뒤 접수 켜기: PATCH period, PATCH toggle?isActive=true 순서이고 각각 뒤에 다시 받는다',
      () async {
        var active = false;
        var end = '2026-12-10T00:00:00';
        final http = serve(
          form: () => {...formJson(active: active), 'endDate': end},
          onWrite: (o) async {
            if (path(o) == '/admin/application-form/period') {
              end = (o.data as Map)['endDate'] as String;
            } else {
              active = o.queryParameters['isActive'] as bool;
            }
            return ok(null);
          },
        );
        final n = FormManagementNotifier();
        await n.load();
        http.requests.clear();
        final r = await n.savePeriod(
          DateTime(2026, 12, 1, 9),
          DateTime(2026, 12, 24),
          alsoOpen: true,
        );
        expect(r.result, FormWriteResult.done);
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
        final order = [for (final r in http.requests) '${r.method} ${path(r)}'];
        expect(
          order.indexOf('PATCH /admin/application-form/period') <
              order.indexOf('PATCH /admin/application-form/toggle'),
          isTrue,
        );
        expect(
          order
              .skip(order.indexOf('PATCH /admin/application-form/period') + 1)
              .first,
          'GET /admin/application-form',
          reason: '기간 저장 뒤에 서버 양식을 다시 받는다',
        );
        expect(
          order.last == 'GET /admin/applications' ||
              order.last == 'GET /admin/application-form',
          isTrue,
        );
        expect(n.state.form!.isActive, isTrue);
      },
    );

    test('접수도 함께 켜기가 꺼져 있으면 기간만 저장하고 toggle은 부르지 않는다', () async {
      final http = serve(form: () => formJson(active: false));
      final n = FormManagementNotifier();
      await n.load();
      http.requests.clear();
      final r = await n.savePeriod(null, null, alsoOpen: false);
      expect(r.result, FormWriteResult.done);
      expect(writes(http), ['PATCH /admin/application-form/period']);
      expect(http.requests.firstWhere((o) => o.method == 'PATCH').data, {
        'startDate': null,
        'endDate': null,
      });
    });

    test('기간 저장이 실패하면 접수 켜기는 부르지 않는다 (periodSaved false)', () async {
      final http = serve(
        form: () => formJson(active: false),
        onWrite: (o) async => err(500, 'SERVER_ERROR'),
      );
      final n = FormManagementNotifier();
      await n.load();
      http.requests.clear();
      final r = await n.savePeriod(
        null,
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isFalse);
      expect(r.result, FormWriteResult.failedRechecked);
      expect(writes(http), ['PATCH /admin/application-form/period']);
      expect(
        http.count('/admin/application-form') > 0,
        isTrue,
        reason: '실패해도 서버 값을 다시 받는다',
      );
    });

    test('기간은 저장됐고 접수 켜기가 실패하면 periodSaved true로 알리고 서버 값을 다시 받는다', () async {
      var end = '2026-12-10T00:00:00';
      final http = serve(
        form: () => {...formJson(active: false), 'endDate': end},
        onWrite: (o) async {
          if (path(o) == '/admin/application-form/period') {
            end = (o.data as Map)['endDate'] as String;
            return ok(null);
          }
          return err(500, 'SERVER_ERROR');
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final r = await n.savePeriod(
        null,
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isTrue);
      expect(r.result, FormWriteResult.failedRechecked);
      expect(n.state.form!.endDate, '2026-12-24T00:00:00.000');
      expect(writes(http).length, 2);
    });

    test('기간 저장 응답을 놓쳤어도 서버가 이미 그 기간이면 처리된 것으로 보고 접수 켜기로 이어진다', () async {
      String? start = '2026-12-01T09:00:00';
      var end = '2026-12-10T00:00:00';
      var active = false;
      serve(
        form: () => {
          ...formJson(active: active),
          'startDate': start,
          'endDate': end,
        },
        onWrite: (o) async {
          if (path(o) == '/admin/application-form/period') {
            start = (o.data as Map)['startDate'] as String?;
            end = (o.data as Map)['endDate'] as String;
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.receiveTimeout,
            );
          }
          active = true;
          return ok(null);
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final r = await n.savePeriod(
        null,
        DateTime(2026, 12, 24),
        alsoOpen: true,
      );
      expect(r.periodSaved, isTrue);
      expect(r.result, FormWriteResult.done);
      expect(n.state.form!.isActive, isTrue);
    });

    test('불러올 때 응답 머리글의 서버 오늘을 한국 날짜로 담는다', () async {
      final http = FakeHttpAdapter((o) async {
        if (o.path.endsWith('/admin/application-form')) {
          return ResponseBody.fromString(
            jsonEncode({'success': true, 'data': formJson()}),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
              'date': ['Tue, 15 Dec 2026 16:30:00 GMT'],
            },
          );
        }
        return err(500);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = FormManagementNotifier();
      await n.load();
      expect(
        n.state.serverToday,
        DateTime(2026, 12, 16),
        reason: 'UTC 16:30은 한국 다음 날 01:30',
      );
    });
  });

  group('이중 실행 방지와 실패 뒤 재확인', () {
    test('처리 중에 같은 동작을 또 눌러도 서버에는 한 번만 간다', () async {
      final gate = Completer<void>();
      final http = serve(
        form: () => formJson(),
        onWrite: (o) async {
          await gate.future;
          return ok(null);
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final first = n.deleteQuestion(1);
      await Future<void>.delayed(Duration.zero);
      expect(n.state.busy, isTrue);
      expect(await n.deleteQuestion(2), FormWriteResult.ignored);
      expect(await n.createForm(copyQuestions: true), FormWriteResult.ignored);
      gate.complete();
      await first;
      expect(http.requests.where((o) => o.method == 'DELETE').length, 1);
      expect(http.requests.where((o) => o.method == 'POST').length, 0);
      expect(n.state.busy, isFalse);
    });

    test('끝나면 성공이든 실패든 양식을 다시 받는다', () async {
      final http = serve(
        form: () => formJson(),
        onWrite: (o) async => err(500, 'SERVER_ERROR'),
      );
      final n = FormManagementNotifier();
      await n.load();
      final before = http.count('/admin/application-form');
      final r = await n.deleteQuestion(2);
      expect(r, FormWriteResult.failedRechecked);
      expect(http.count('/admin/application-form') > before, isTrue);
      expect(n.state.busy, isFalse);
    });

    test('응답을 못 받았는데 서버에 이미 반영돼 있으면 처리된 것으로 본다 (중복 추가 방지)', () async {
      var added = false;
      serve(
        form: () => formJson(questions: [q(1, '가'), if (added) q(2, '새 질문')]),
        onWrite: (o) async {
          added = true; // 서버는 처리했는데 응답이 끊겼다
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      final r = await n.addQuestion(
        const NewQuestionInput(
          content: '새 질문',
          kind: QuestionKind.text,
          isRequired: true,
        ),
      );
      expect(r, FormWriteResult.doneAfterError);
      expect(n.state.form!.questions.length, 2);
    });

    test('네트워크가 끊겨 다시 받지도 못하면 확인하지 못했다고 알린다', () async {
      var down = false;
      serve(
        form: () => formJson(),
        onGetForm: (o) async {
          if (down) {
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          }
          return ok(formJson());
        },
        onWrite: (o) async {
          down = true;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.deleteQuestion(1), FormWriteResult.failedUnverified);
      expect(n.state.busy, isFalse);
    });

    test('새 양식: 응답은 못 받았지만 서버 양식 번호가 바뀌었으면 만들어진 것이다', () async {
      var id = 7;
      serve(
        form: () => formJson(id: id),
        onWrite: (o) async {
          id = 8;
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(
        await n.createForm(copyQuestions: true),
        FormWriteResult.doneAfterError,
      );
    });

    test('순서 변경: 응답을 놓쳤어도 서버 순서가 이미 바뀌어 있으면 처리된 것이다', () async {
      var order = [1, 2, 3];
      serve(
        form: () => formJson(
          questions: [
            for (var k = 0; k < order.length; k++)
              q(order[k], '질문${order[k]}', order: k),
          ],
        ),
        onWrite: (o) async {
          order = [1, 3, 2];
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        },
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.moveQuestion(3, -1), FormWriteResult.doneAfterError);
    });
  });

  group('오류 종류', () {
    test(
      '409 QUESTION_HAS_ANSWERS는 hasAnswers이고 양식을 다시 받아 질문이 그대로 있다',
      () async {
        final http = serve(
          form: () => formJson(),
          onWrite: (o) async => err(409, 'QUESTION_HAS_ANSWERS'),
        );
        final n = FormManagementNotifier();
        await n.load();
        http.requests.clear();
        expect(await n.deleteQuestion(2), FormWriteResult.hasAnswers);
        final order = [for (final r in http.requests) '${r.method} ${path(r)}'];
        expect(order.first, 'DELETE /admin/application-form/questions/2');
        expect(
          order.contains('GET /admin/application-form'),
          isTrue,
          reason: '양식을 다시 받는다',
        );
        expect(n.state.form!.questions.length, 3);
        expect(n.state.busy, isFalse);
      },
    );

    test('409라도 코드가 다르거나 없으면 일반 실패이다 (모르는 코드는 기존 문구로 폴백)', () async {
      serve(
        form: () => formJson(),
        onWrite: (o) async => err(409, 'SOMETHING_NEW'),
      );
      var n = FormManagementNotifier();
      await n.load();
      expect(await n.deleteQuestion(1), FormWriteResult.failedRechecked);

      serve(
        form: () => formJson(),
        onWrite: (o) async => jsonResponse(409, {'success': false}),
      );
      n = FormManagementNotifier();
      await n.load();
      expect(await n.deleteQuestion(1), FormWriteResult.failedRechecked);
    });

    test('500도 이전처럼 일반 실패이다', () async {
      serve(
        form: () => formJson(),
        onWrite: (o) async => err(500, 'SERVER_ERROR'),
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.deleteQuestion(1), FormWriteResult.failedRechecked);
    });

    test('400은 입력 거절로, 404는 대상 없음으로 구분한다', () async {
      serve(
        form: () => formJson(),
        onWrite: (o) async => err(400, 'INVALID_PERIOD'),
      );
      final n = FormManagementNotifier();
      await n.load();
      expect(await n.setPeriod(null, null), FormWriteResult.invalid);

      serve(
        form: () => formJson(),
        onWrite: (o) async => err(404, 'RESOURCE_NOT_FOUND'),
      );
      final n2 = FormManagementNotifier();
      await n2.load();
      expect(await n2.deleteQuestion(1), FormWriteResult.gone);
    });

    test(
      '서버 문구에 질문 내용이 들어 있어도 lastError는 서버 오류 그대로 담고 화면은 ErrorMessages로만 쓴다',
      () async {
        serve(
          form: () => formJson(),
          onWrite: (o) async => err(409, 'ALREADY_EXISTS'),
        );
        final n = FormManagementNotifier();
        await n.load();
        expect(await n.deleteQuestion(1), FormWriteResult.failedRechecked);
        expect(n.state.lastError, isA<DioException>());
      },
    );
  });

  group('입력 규칙', () {
    test('질문은 비어 있으면 안 되고, 하나 고르기는 서로 다른 선택지가 둘 이상이어야 한다', () {
      expect(QuestionRules.contentError('  '), isNotNull);
      expect(QuestionRules.contentError('질문'), isNull);
      expect(QuestionRules.optionsError(QuestionKind.select, '있음'), isNotNull);
      expect(
        QuestionRules.optionsError(QuestionKind.select, '있음, 있음'),
        isNotNull,
      );
      expect(
        QuestionRules.optionsError(QuestionKind.select, '있음, ,'),
        isNotNull,
      );
      expect(QuestionRules.optionsError(QuestionKind.select, '있음, 없음'), isNull);
      expect(QuestionRules.optionsError(QuestionKind.text, ''), isNull);
    });
  });
}
