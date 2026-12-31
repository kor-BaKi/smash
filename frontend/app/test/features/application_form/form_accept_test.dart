import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/application_form/form_models.dart';
import 'package:app/features/application_form/form_provider.dart';
import 'package:app/features/application_form/form_period_sheet.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 접수 상태 세 가지(받는 중, 꺼 둠, 기간 때문에 받지 않음)와 accepting 읽기 (없는 서버면 isActive로 대신)
void main() {
  group('FormAvailability', () {
    test('서버 값 네 가지를 읽고, 모르는 값은 null이다', () {
      expect(FormAvailability.fromServer('OPEN'), FormAvailability.open);
      expect(
        FormAvailability.fromServer('INACTIVE'),
        FormAvailability.inactive,
      );
      expect(
        FormAvailability.fromServer('NOT_STARTED'),
        FormAvailability.notStarted,
      );
      expect(FormAvailability.fromServer('ENDED'), FormAvailability.ended);
      expect(FormAvailability.fromServer('PAUSED'), isNull);
      expect(FormAvailability.fromServer(null), isNull);
      expect(FormAvailability.fromServer(1), isNull);
    });

    test('스위치 모양: OPEN과 NOT_STARTED만 켜짐, ENDED는 isActive가 true여도 꺼진 모양', () {
      expect(FormAvailability.open.switchOn, isTrue);
      expect(FormAvailability.notStarted.switchOn, isTrue);
      expect(FormAvailability.inactive.switchOn, isFalse);
      expect(FormAvailability.ended.switchOn, isFalse);
    });

    test('네 상태는 글자와 아이콘이 모두 다르다 (색만으로 구분하지 않는다)', () {
      final labels = {for (final s in FormAvailability.values) s.pillLabel()};
      final icons = {for (final s in FormAvailability.values) s.icon};
      expect(labels.length, 4);
      expect(icons.length, 4);
      expect(FormAvailability.open.pillLabel(), '접수 중');
      expect(FormAvailability.inactive.pillLabel(), '접수 꺼짐');
      expect(FormAvailability.ended.pillLabel(), '접수 종료');
      expect(FormAvailability.notStarted.pillLabel(), '접수 예정');
      expect(
        FormAvailability.notStarted.pillLabel(DateTime(2026, 12, 20)),
        '접수 예정 · 12/20 00:00부터',
      );
    });

    test('옛 "기간 때문에 받지 않음" 문구는 어디에도 없다', () {
      for (final a in FormAvailability.values) {
        expect(a.pillLabel(DateTime(2026, 12, 20)).contains('기간 때문에'), isFalse);
        expect(a.switchDescription.contains('기간 때문에'), isFalse);
      }
    });

    test('parse: availability가 있으면 그 값을 따른다 (accepting과 isActive는 참고만)', () {
      var v = FormAvailability.parse({
        'isActive': true,
        'accepting': false,
        'availability': 'ENDED',
      });
      expect(v.availability, FormAvailability.ended);
      expect(v.isActive, isTrue);
      expect(v.accepting, isFalse);
      v = FormAvailability.parse({
        'isActive': true,
        'accepting': false,
        'availability': 'NOT_STARTED',
      });
      expect(v.availability, FormAvailability.notStarted);
      v = FormAvailability.parse({
        'isActive': false,
        'availability': 'INACTIVE',
      });
      expect(v.availability, FormAvailability.inactive);
      v = FormAvailability.parse({'isActive': true, 'availability': 'OPEN'});
      expect((v.availability, v.accepting), (FormAvailability.open, true));
    });

    test('parse: availability가 없으면 accepting과 isActive로 대신한다 (이전 서버)', () {
      FormAvailability of(Map<String, dynamic> j) =>
          FormAvailability.parse(j).availability;
      expect(of({'isActive': true, 'accepting': true}), FormAvailability.open);
      expect(of({'isActive': true}), FormAvailability.open);
      expect(
        of({'isActive': false, 'accepting': false}),
        FormAvailability.inactive,
      );
      expect(of({'isActive': false}), FormAvailability.inactive);
      expect(
        of({'isActive': true, 'accepting': false}),
        FormAvailability.ended,
        reason: '켜져 있는데 받지 않으면 마감을 다시 정하는 흐름으로 이어지는 ENDED로 본다',
      );
      expect(
        of({'isActive': true, 'availability': 'PAUSED'}),
        FormAvailability.open,
      );
      expect(of({'isActive': true, 'availability': 3}), FormAvailability.open);
      expect(of(<String, dynamic>{}), FormAvailability.inactive);
    });
  });

  group('기간 표시와 마감 변환', () {
    test('마감을 날짜로 고르면 다음 날 00:00으로 저장한다', () {
      expect(deadlineFromDay(DateTime(2026, 12, 25)), DateTime(2026, 12, 26));
      expect(deadlineFromDay(DateTime(2026, 12, 31)), DateTime(2027, 1, 1));
      expect(
        deadlineFromDay(DateTime(2026, 12, 25, 15, 30)),
        DateTime(2026, 12, 26),
        reason: '시각을 건드리지 않은 날짜 값이면 그날 끝까지',
      );
    });

    test('저장된 마감이 00:00이면 전날 끝까지로 보인다', () {
      expect(deadlineLabel(DateTime(2026, 12, 26)), '12/25(금) 끝까지');
      expect(deadlineLabel(DateTime(2027, 1, 1)), '12/31(목) 끝까지');
      expect(deadlineDay(DateTime(2026, 12, 26)), DateTime(2026, 12, 25));
    });

    test('저장된 마감이 00:00이 아니면 정확한 시각으로 보인다 (손실 없음)', () {
      expect(deadlineLabel(DateTime(2026, 12, 20, 18)), '12/20(일) 18:00까지');
      expect(deadlineLabel(DateTime(2026, 12, 20, 0, 30)), '12/20(일) 00:30까지');
      expect(isDayEndDeadline(DateTime(2026, 12, 20, 18)), isFalse);
      expect(isDayEndDeadline(DateTime(2026, 12, 21)), isTrue);
    });

    test('요일은 월부터 일까지 한 글자로 붙는다', () {
      const names = ['월', '화', '수', '목', '금', '토', '일'];
      for (var i = 0; i < 7; i++) {
        expect(
          shortDateWd(DateTime(2026, 12, 21 + i)),
          '12/${21 + i}(${names[i]})',
        );
      }
      expect(shortDateTimeWd(DateTime(2026, 1, 5, 9, 5)), '1/5(월) 09:05');
    });

    test('접수 예정 알약의 시작 시각은 요일 없이 그대로이다', () {
      expect(
        FormAvailability.notStarted.pillLabel(DateTime(2026, 12, 20)),
        '접수 예정 · 12/20 00:00부터',
      );
    });

    test('마감 시각을 직접 고를 때 00:00은 고를 수 없고 그 밖의 시각은 고를 수 있다', () {
      final c = formEndConstraints(firstDay: DateTime(2026, 12, 16));
      expect(c.isSelectable(DateTime(2026, 12, 25)), isFalse);
      expect(c.isSelectable(DateTime(2026, 12, 25, 0, 0)), isFalse);
      expect(c.isSelectable(DateTime(2026, 12, 25, 0, 1)), isTrue);
      expect(c.isSelectable(DateTime(2026, 12, 25, 17)), isTrue);
      expect(c.firstDate, DateTime(2026, 12, 16));
    });

    test('직접 고른 17:00과 날짜 단위 마감은 표시와 저장 값이 서로 다르다', () {
      expect(deadlineLabel(DateTime(2026, 12, 25, 17)), '12/25(금) 17:00까지');
      expect(
        deadlineLabel(deadlineFromDay(DateTime(2026, 12, 25))),
        '12/25(금) 끝까지',
      );
      expect(isDayEndDeadline(DateTime(2026, 12, 25, 17)), isFalse);
    });

    test('시작 표시', () {
      expect(startLabel(DateTime(2026, 12, 20)), '12/20(일) 시작');
      expect(startLabel(DateTime(2026, 12, 20, 9)), '12/20(일) 09:00 시작');
    });

    test('기간 요약은 사실만 말한다 (지났는지 판단하지 않는다)', () {
      expect(
        periodSummary(DateTime(2026, 12, 20), DateTime(2026, 12, 26)),
        '접수 기간 12/20(일) 시작 ~ 12/25(금) 끝까지',
      );
      expect(periodSummary(DateTime(2026, 12, 20), null), '접수 기간 12/20(일) 시작');
      expect(periodSummary(null, DateTime(2026, 12, 26)), '접수 기간 12/25(금) 끝까지');
      expect(
        periodSummary(null, DateTime(2026, 12, 20, 18)),
        '접수 기간 12/20(일) 18:00까지',
      );
      expect(periodSummary(null, null), isNull);
      final text = periodSummary(DateTime(2026, 12, 1), DateTime(2026, 12, 2))!;
      expect(text.contains('지났'), isFalse);
      expect(text.contains('끝났'), isFalse);
    });

    test('기간 안내 문구', () {
      expect(
        periodHelp,
        '기간을 저장하면 접수가 함께 켜지고, 시작·마감 시각에 맞춰 자동으로 열리고 닫혀요. 접수 스위치로 언제든 멈출 수 있어요. 기간을 정하지 않으면 스위치로만 열고 닫아요.',
      );
    });
  });

  group('ApplicationFormData', () {
    Map<String, dynamic> json({
      Object? accepting = _absent,
      Object? availability = _absent,
      bool active = true,
    }) => {
      'id': 3,
      'isActive': active,
      if (!identical(accepting, _absent)) 'accepting': accepting,
      if (!identical(availability, _absent)) 'availability': availability,
      'startDate': null,
      'endDate': '2026-12-20T18:00:00',
      'questions': <Object?>[],
    };

    test('availability가 있으면 그 값을 읽는다', () {
      final f = ApplicationFormData.fromJson(json(availability: 'ENDED'));
      expect(f.isActive, isTrue);
      expect(f.accepting, isFalse);
      expect(f.availability, FormAvailability.ended);
    });

    test('availability가 없으면 accepting으로 대신한다 (이전 서버)', () {
      expect(
        ApplicationFormData.fromJson(json(accepting: true)).availability,
        FormAvailability.open,
      );
      expect(
        ApplicationFormData.fromJson(json(accepting: false)).availability,
        FormAvailability.ended,
      );
    });

    test('accepting도 availability도 없는 이전 서버면 isActive로 대신한다', () {
      expect(
        ApplicationFormData.fromJson(json()).availability,
        FormAvailability.open,
      );
      expect(
        ApplicationFormData.fromJson(json(active: false)).availability,
        FormAvailability.inactive,
      );
    });

    test('코드로 만들 때도 accepting을 안 주면 isActive와 같다', () {
      const f = ApplicationFormData(id: 1, isActive: true, questions: []);
      expect(f.accepting, isTrue);
      expect(f.availability, FormAvailability.open);
    });

    test('코드로 availability를 주면 그 값이다', () {
      const f = ApplicationFormData(
        id: 1,
        isActive: true,
        availability: FormAvailability.notStarted,
        questions: [],
      );
      expect(f.accepting, isFalse);
    });
  });

  group('불러오기', () {
    late HttpClientAdapter original;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      original = ApiClient.instance.httpClientAdapter;
    });
    tearDown(() => ApiClient.instance.httpClientAdapter = original);

    test(
      'GET /admin/application-form 응답의 availability를 담고, 경로는 그대로이다',
      () async {
        final http = FakeHttpAdapter((o) async {
          if (o.path.endsWith('/admin/application-form')) {
            return ResponseBody.fromString(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 1,
                  'isActive': true,
                  'accepting': false,
                  'availability': 'NOT_STARTED',
                  'questions': <Object?>[],
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return jsonResponse(500);
        });
        ApiClient.instance.httpClientAdapter = http;
        final n = FormManagementNotifier();
        await n.load();
        expect(http.requests.first.method, 'GET');
        expect(
          http.requests.first.path.endsWith('/admin/application-form'),
          isTrue,
        );
        expect(n.state.form!.availability, FormAvailability.notStarted);
      },
    );
  });
}

const _absent = Object();
