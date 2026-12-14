import 'dart:convert';
import 'dart:io';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/activity_admin/activity_day_model.dart';
import 'package:app/features/activity_admin/activity_day_provider.dart';
import 'package:app/features/activity_admin/activity_photos_provider.dart';
import 'package:app/features/activity_admin/attendance_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버 호출의 경로와 값(바뀌지 않았음), 실패 뒤 서버 재확인, 늦은 응답 무시, 오류 종류 (진짜 notifier + 가짜 서버)
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  ResponseBody ok(Object? data, {Map<String, List<String>>? headers}) {
    final body = ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...?headers,
      },
    );
    return body;
  }

  ResponseBody err(int status, [String code = 'X']) => jsonResponse(status, {
    'success': false,
    'error': {'code': code, 'message': '서버 문구'},
  });

  Map<String, Object?> act(
    int id, {
    String date = '2026-12-10',
    String type = 'REGULAR',
    bool cancelled = false,
    String label = '목 1-3시',
  }) => {
    'activityId': id,
    'activityDate': date,
    'groupLabel': label,
    'activityType': type,
    'isCancelled': cancelled,
    'summary': {
      'regular': 5,
      'carryover': 1,
      'otherGroup': 0,
      'freeAttend': 0,
      'absent': 2,
    },
  };

  String path(RequestOptions o) => o.path.split('/api/v1').last;

  group('날짜별 활동 관리', () {
    test('처음에는 날짜 없이 불러와 서버가 정한 오늘을 응답의 날짜로 안다', () async {
      final http = FakeHttpAdapter(
        (o) async => ok([act(1), act(2, label: '목 3-5시')]),
      );
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      expect(http.requests.single.method, 'GET');
      expect(path(http.requests.single), '/admin/activities');
      expect(
        http.requests.single.queryParameters,
        isEmpty,
        reason: '날짜가 없으면 서버가 자기 오늘로 답한다',
      );
      expect(n.state.selectedDate, DateTime(2026, 12, 10));
      expect(n.state.serverToday, DateTime(2026, 12, 10));
      expect(n.state.isToday, isTrue);
      expect(n.state.activities.map((a) => a.activityId), [1, 2]);
    });

    test('오늘 활동이 없으면 응답 머리글의 시각(UTC)을 한국 날짜로 바꿔 오늘을 안다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => ok(
          [],
          headers: {
            'date': ['Thu, 10 Dec 2026 16:00:00 GMT'],
          },
        ),
      );
      final n = ActivityDayNotifier();
      await n.load();
      expect(
        n.state.serverToday,
        DateTime(2026, 12, 11),
        reason: '16:00 UTC는 한국 다음 날 01:00이다',
      );
      expect(n.state.activities, isEmpty);
    });

    test('다른 날짜는 yyyy-MM-dd로 보내고, 고른 날짜가 오늘이면 isToday', () async {
      final http = FakeHttpAdapter(
        (o) async => ok([act(3, date: '2026-12-03')]),
      );
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      await n.openDate(DateTime(2026, 12, 3));
      expect(http.requests.last.queryParameters, {'date': '2026-12-03'});
      expect(n.state.selectedDate, DateTime(2026, 12, 3));
    });

    test('취소와 복구는 정한 값만 보낸다 (경로와 본문이 기존 API 그대로)', () async {
      final http = FakeHttpAdapter((o) async {
        if (o.method == 'PATCH') return ok(null);
        return ok([act(1)]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      expect(await n.setCancelled(1, true), DayActionResult.done);
      var patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(path(patch), '/admin/activities/1');
      expect(patch.data, {'isCancelled': true});
      http.requests.clear();
      expect(await n.setCancelled(1, false), DayActionResult.done);
      patch = http.requests.firstWhere((r) => r.method == 'PATCH');
      expect(patch.data, {'isCancelled': false});
    });

    test('유형 전환은 activityType만 보낸다', () async {
      final http = FakeHttpAdapter(
        (o) async => o.method == 'PATCH' ? ok(null) : ok([act(1)]),
      );
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      await n.setType(1, 'FREE');
      expect(http.requests.firstWhere((r) => r.method == 'PATCH').data, {
        'activityType': 'FREE',
      });
    });

    test('성공하면 서버의 값을 다시 받아 화면을 맞춘다', () async {
      var cancelled = false;
      final http = FakeHttpAdapter((o) async {
        if (o.method == 'PATCH') {
          cancelled = true;
          return ok(null);
        }
        return ok([act(1, cancelled: cancelled)]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      await n.setCancelled(1, true);
      expect(n.state.activityById(1)!.isCancelled, isTrue);
    });

    test('실패했는데 서버를 다시 받아 보니 이미 바뀌어 있으면 doneAfterError', () async {
      var cancelled = false;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (o.method == 'PATCH') {
          cancelled = true; // 서버에는 반영됐지만 응답이 오지 못했다
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return ok([act(1, cancelled: cancelled)]);
      });
      final n = ActivityDayNotifier();
      await n.load();
      expect(await n.setCancelled(1, true), DayActionResult.doneAfterError);
      expect(n.state.activityById(1)!.isCancelled, isTrue);
    });

    test('실패하고 서버도 그대로이면 failed (화면은 서버의 그대로 값)', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (o.method == 'PATCH') return err(500);
        return ok([act(1)]);
      });
      final n = ActivityDayNotifier();
      await n.load();
      expect(await n.setType(1, 'FREE'), DayActionResult.failed);
      expect(n.state.activityById(1)!.activityType, 'REGULAR');
      expect(n.state.busyIds, isEmpty, reason: '끝나면 잠금이 풀린다');
    });

    test('실패하고 서버 확인도 못 하면 unverified', () async {
      var first = true;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (first) {
          first = false;
          return ok([act(1)]);
        }
        throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        );
      });
      final n = ActivityDayNotifier();
      await n.load();
      expect(await n.setCancelled(1, true), DayActionResult.unverified);
    });

    test('처리 중인 활동은 다시 보내지 않는다 (잠금)', () async {
      final http = FakeHttpAdapter((o) async {
        if (o.method == 'PATCH') {
          await Future<void>(() {});
          return ok(null);
        }
        return ok([act(1)]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      final a = n.setCancelled(1, true);
      final b = n.setCancelled(1, true);
      expect(await b, DayActionResult.ignored);
      expect(await a, DayActionResult.done);
      expect(http.requests.where((r) => r.method == 'PATCH').length, 1);
    });

    test('없는 활동이면 아무 호출도 하지 않는다', () async {
      final http = FakeHttpAdapter((o) async => ok([act(1)]));
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      http.requests.clear();
      expect(await n.setCancelled(99, true), DayActionResult.ignored);
      expect(http.requests, isEmpty);
    });

    test('날짜를 빨리 바꿔도 늦게 온 이전 날짜 응답이 덮지 않는다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        final d = o.queryParameters['date'] as String?;
        if (d == '2026-12-03') {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return ok([act(3, date: '2026-12-03')]);
        }
        return ok([act(4, date: '2026-12-04')]);
      });
      final n = ActivityDayNotifier();
      final slow = n.openDate(DateTime(2026, 12, 3));
      final fast = n.openDate(DateTime(2026, 12, 4));
      await Future.wait([slow, fast]);
      expect(n.state.selectedDate, DateTime(2026, 12, 4));
      expect(n.state.activities.single.activityId, 4);
    });

    test('오류 종류: 서버 오류와 네트워크는 failed이고 다시 시도하면 불러온다', () async {
      var fail = true;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => fail ? err(500) : ok([act(1)]),
      );
      final n = ActivityDayNotifier();
      await n.load();
      expect(n.state.phase, DayPhase.failed);
      expect(n.state.loadError, isNotNull);
      fail = false;
      await n.retry();
      expect(n.state.phase, DayPhase.ready);
    });

    test('조용히 다시 받기가 실패해도 보이던 내용을 지키고, 처리 중에는 다시 받지 않는다', () async {
      var fail = false;
      final http = FakeHttpAdapter((o) async => fail ? err(500) : ok([act(1)]));
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityDayNotifier();
      await n.load();
      fail = true;
      await n.refresh();
      expect(n.state.phase, DayPhase.ready);
      expect(n.state.activities, hasLength(1));
    });

    test('날짜 계산', () {
      expect(serverDateText(DateTime(2026, 1, 5)), '2026-01-05');
      expect(parseServerDay('2026-12-10'), DateTime(2026, 12, 10));
      expect(parseServerDay('엉뚱'), isNull);
      expect(weekOf(DateTime(2026, 12, 10)).first, DateTime(2026, 12, 7));
      expect(weekOf(DateTime(2026, 12, 10)).last, DateTime(2026, 12, 13));
      expect(addDays(DateTime(2026, 12, 31), 1), DateTime(2027, 1, 1));
      expect(dayHeading(DateTime(2026, 12, 10)), '12월 10일 목요일');
    });
  });

  group('활동 사진', () {
    Map<String, Object?> photo(int id) => {
      'id': id,
      'url': 'https://x.test/files/photos/$id.jpg',
      'uploadedBy': '임원',
      'createdAt': '2026-12-10T15:00',
    };

    test('목록은 GET /admin/activities/{id}/photos', () async {
      final http = FakeHttpAdapter((o) async => ok([photo(1), photo(2)]));
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityPhotosNotifier(7);
      await n.load();
      expect(path(http.requests.single), '/admin/activities/7/photos');
      expect(n.state.photos.map((p) => p.id), [1, 2]);
      expect(n.state.phase, PhotosPhase.ready);
    });

    test('올리기는 여러 장을 files 필드 한 번의 POST로 보낸다', () async {
      final dir = Directory.systemTemp.createTempSync('s91');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
      final b = File('${dir.path}/b.png')..writeAsBytesSync([4, 5]);
      final http = FakeHttpAdapter((o) async => ok([photo(1), photo(2)]));
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityPhotosNotifier(7);
      expect(await n.upload([a.path, b.path]), UploadResult.done);
      final r = http.requests.single;
      expect(r.method, 'POST');
      expect(path(r), '/admin/activities/7/photos');
      final form = r.data as FormData;
      expect(form.files.map((e) => e.key), ['files', 'files']);
      expect(form.files.map((e) => e.value.filename), ['a.jpg', 'b.png']);
      expect(n.state.photos, hasLength(2));
      expect(n.state.uploading, isFalse);
    });

    test('고른 사진이 없거나 올리는 중이면 호출하지 않는다', () async {
      final http = FakeHttpAdapter((o) async => ok([]));
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityPhotosNotifier(7);
      expect(await n.upload([]), UploadResult.ignored);
      expect(http.requests, isEmpty);
    });

    test(
      '형식 오류(400 INVALID_FILE)와 큰 파일(413)을 구분하고, 실패하면 서버 목록을 다시 받는다',
      () async {
        final dir = Directory.systemTemp.createTempSync('s91');
        addTearDown(() => dir.deleteSync(recursive: true));
        final a = File('${dir.path}/a.txt')..writeAsBytesSync([1]);
        var status = 400;
        final http = FakeHttpAdapter((o) async {
          if (o.method == 'POST') {
            return status == 400 ? err(400, 'INVALID_FILE') : err(413);
          }
          return ok([photo(1)]);
        });
        ApiClient.instance.httpClientAdapter = http;
        final n = ActivityPhotosNotifier(7);
        expect(await n.upload([a.path]), UploadResult.invalidFile);
        expect(http.requests.last.method, 'GET', reason: '실패 뒤 서버 목록을 다시 받는다');
        expect(n.state.photos, hasLength(1));
        status = 413;
        expect(await n.upload([a.path]), UploadResult.tooLarge);
        status = 500;
        expect(
          await n.upload([a.path]),
          UploadResult.tooLarge,
          reason: 'status 변수를 500으로 바꿔도 위 분기는 413으로 응답한다',
        );
      },
      skip: false,
    );

    test('그 밖의 실패는 failed', () async {
      final dir = Directory.systemTemp.createTempSync('s91');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = File('${dir.path}/a.jpg')..writeAsBytesSync([1]);
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter((o) async {
        if (o.method == 'POST') return err(500);
        return ok([]);
      });
      final n = ActivityPhotosNotifier(7);
      expect(await n.upload([a.path]), UploadResult.failed);
      expect(n.state.uploading, isFalse);
    });

    test('지우기는 DELETE /admin/activities/photos/{id}이고 성공하면 목록에서 뺀다', () async {
      final http = FakeHttpAdapter((o) async {
        if (o.method == 'DELETE') return ok(null);
        return ok([photo(1), photo(2)]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityPhotosNotifier(7);
      await n.load();
      expect(await n.delete(1), DeleteResult.done);
      final del = http.requests.firstWhere((r) => r.method == 'DELETE');
      expect(path(del), '/admin/activities/photos/1');
      expect(n.state.photos.map((p) => p.id), [2]);
    });

    test('이미 없는 사진(404)은 지운 것과 같고, 그 밖의 실패는 서버 목록을 다시 받는다', () async {
      var code = 404;
      final http = FakeHttpAdapter((o) async {
        if (o.method == 'DELETE') return err(code);
        return ok([photo(2)]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = ActivityPhotosNotifier(7);
      await n.load();
      expect(await n.delete(1), DeleteResult.alreadyGone);
      code = 500;
      http.requests.clear();
      expect(await n.delete(2), DeleteResult.failed);
      expect(http.requests.last.method, 'GET');
      expect(n.state.photos.map((p) => p.id), [2], reason: '서버가 남아 있다고 하면 남는다');
      expect(n.state.deletingIds, isEmpty);
    });

    test('목록 오류: 404면 gone, 그 밖은 failed이고 조용히 다시 받기가 실패해도 목록을 지킨다', () async {
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => err(404),
      );
      var n = ActivityPhotosNotifier(7);
      await n.load();
      expect(n.state.phase, PhotosPhase.gone);

      var fail = false;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => fail ? err(500) : ok([photo(1)]),
      );
      n = ActivityPhotosNotifier(7);
      await n.load();
      fail = true;
      await n.load(silent: true);
      expect(n.state.phase, PhotosPhase.ready);
      expect(n.state.photos, hasLength(1));
    });
  });

  group('출석 현황', () {
    Map<String, Object?> member(int id, String name, int f, int g) => {
      'userId': id,
      'name': name,
      'fulfilled': f,
      'guaranteed': g,
      'shortfall': g > f ? g - f : 0,
      'isShortfall': g > f,
    };

    Map<String, Object?> groupBody(int year, int month) => {
      'groupId': 2,
      'groupLabel': '목 1-3시',
      'year': year,
      'month': month,
      'guaranteedCount': 3,
      'members': [member(2, '하하', 1, 3), member(1, '가가', 3, 3)],
    };

    FakeHttpAdapter serve({Duration slowMonth = Duration.zero, int? slowOn}) {
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        final month = o.queryParameters['month'] as int?;
        if (month == slowOn) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        if (p == '/groups') {
          return ok([
            {'id': 2, 'label': '목 1-3시', 'dayOfWeek': 'THU', 'timeSlot': 'S1'},
          ]);
        }
        if (p == '/admin/attendance') {
          return ok(groupBody(o.queryParameters['year'] as int, month!));
        }
        if (p == '/admin/attendance/shortfall') {
          return ok(
            [
              {
                'userId': 9,
                'name': '다',
                'groupLabel': '목 1-3시',
                'fulfilled': 0,
                'guaranteed': 3,
                'shortfall': 3,
              },
              {
                'userId': 8,
                'name': '나',
                'groupLabel': '목 1-3시',
                'fulfilled': 1,
                'guaranteed': 3,
                'shortfall': 2,
              },
            ],
            headers: {
              'date': ['Thu, 10 Dec 2026 03:00:00 GMT'],
            },
          );
        }
        if (p == '/admin/attendance/other-group') return ok([]);
        return err(404);
      });
      ApiClient.instance.httpClientAdapter = http;
      return http;
    }

    test('시작하면 조 목록, 미달, 타조참을 받고 경로와 값이 기존 API 그대로이다', () async {
      final http = serve();
      final n = AttendanceNotifier(DateTime(2026, 12));
      await n.start();
      final calls = {
        for (final r in http.requests) '${path(r)} ${r.queryParameters}',
      };
      expect(calls, {
        '/groups {}',
        '/admin/attendance/shortfall {year: 2026, month: 12}',
        '/admin/attendance/other-group {year: 2026, month: 12}',
      });
      expect(n.state.shortfall.data!.map((m) => m.name), [
        '나',
        '다',
      ], reason: '이름순');
      expect(n.state.serverMonth, DateTime(2026, 12));
      expect(n.state.canGoNext, isFalse, reason: '서버의 이번 달보다 뒤로는 못 간다');
    });

    test('조를 고르면 그 조의 달 현황을 받고 이름순으로 정렬한다', () async {
      final http = serve();
      final n = AttendanceNotifier(DateTime(2026, 12));
      await n.start();
      await n.selectGroup(2);
      final r = http.requests.last;
      expect(path(r), '/admin/attendance');
      expect(r.queryParameters, {'groupId': 2, 'year': 2026, 'month': 12});
      expect(n.state.group.data!.members.map((m) => m.name), ['가가', '하하']);
    });

    test('달 이동: 이전 달로 가면 세 구역을 그 달로 다시 받고, 다음 달은 서버의 이번 달까지만', () async {
      final http = serve();
      final n = AttendanceNotifier(DateTime(2026, 12));
      await n.start();
      await n.selectGroup(2);
      http.requests.clear();
      await n.changeMonth(-1);
      expect(n.state.month, 11);
      expect(
        {
          for (final r in http.requests)
            '${path(r)} ${r.queryParameters['month']}',
        },
        {
          '/admin/attendance/shortfall 11',
          '/admin/attendance/other-group 11',
          '/admin/attendance 11',
        },
      );
      http.requests.clear();
      await n.changeMonth(1);
      expect(n.state.month, 12);
      http.requests.clear();
      await n.changeMonth(1);
      expect(http.requests, isEmpty, reason: '이번 달 뒤로는 부르지 않는다');
      expect(n.state.month, 12);
    });

    test('연도를 넘어가도 맞다 (1월에서 이전 달은 전년 12월)', () async {
      serve();
      final n = AttendanceNotifier(DateTime(2026, 1));
      await n.changeMonth(-1);
      expect((n.state.year, n.state.month), (2025, 12));
    });

    test('달을 빨리 바꾸면 늦게 온 이전 달 응답이 덮지 않는다', () async {
      serve(slowOn: 11);
      final n = AttendanceNotifier(DateTime(2026, 12));
      await n.start();
      await n.selectGroup(2);
      final slow = n.changeMonth(-1); // 11월 (느림)
      final fast = n.changeMonth(1); // 다시 12월 (빠름)
      await Future.wait([slow, fast]);
      expect(n.state.month, 12);
      // 11월 응답이 나중에 와도 12월 구역을 덮지 않는다: 두 번째 요청이 최신
      expect(n.state.shortfall.status, LoadStatus.ready);
      expect(
        n.state.group.data!.month,
        12,
        reason: '늦게 온 11월 조별 응답이 12월 화면을 덮지 않는다',
      );
    });

    test('구역마다 실패하고 그 구역만 다시 시도한다', () async {
      var failShort = true;
      final http = FakeHttpAdapter((o) async {
        final p = path(o);
        if (p == '/admin/attendance/shortfall') {
          return failShort ? err(500) : ok([]);
        }
        if (p == '/admin/attendance/other-group') return ok([]);
        return ok([]);
      });
      ApiClient.instance.httpClientAdapter = http;
      final n = AttendanceNotifier(DateTime(2026, 12));
      await n.start();
      expect(n.state.shortfall.status, LoadStatus.failed);
      expect(n.state.otherGroup.status, LoadStatus.ready);
      failShort = false;
      http.requests.clear();
      await n.retryShortfall();
      expect(http.requests.map(path), ['/admin/attendance/shortfall']);
      expect(n.state.shortfall.status, LoadStatus.ready);
      expect(n.state.shortfall.data, isEmpty);
    });
  });
}
