import 'dart:convert';

import 'package:app/core/api/api_client.dart';
import 'package:app/features/application_form/form_models.dart';
import 'package:app/features/application_form/form_provider.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 접수 상태 세 가지(받는 중, 꺼 둠, 기간 때문에 받지 않음)와 accepting 읽기 (없는 서버면 isActive로 대신)
void main() {
  group('FormAcceptStatus', () {
    test('accepting이 true면 받는 중, false이면 스위치에 따라 꺼짐 또는 기간 때문에 받지 않음', () {
      expect(
        FormAcceptStatus.of(isActive: true, accepting: true),
        FormAcceptStatus.accepting,
      );
      expect(
        FormAcceptStatus.of(isActive: false, accepting: false),
        FormAcceptStatus.off,
      );
      expect(
        FormAcceptStatus.of(isActive: true, accepting: false),
        FormAcceptStatus.outOfPeriod,
      );
    });

    test('세 상태는 이름과 아이콘이 모두 다르다 (색만으로 구분하지 않는다)', () {
      final labels = {for (final s in FormAcceptStatus.values) s.label};
      final icons = {for (final s in FormAcceptStatus.values) s.icon};
      expect(labels.length, 3);
      expect(icons.length, 3);
      expect(FormAcceptStatus.off.label, '접수 꺼짐');
      expect(FormAcceptStatus.outOfPeriod.label, '기간 때문에 받지 않음');
    });

    test('parse: accepting이 있으면 그 값, 없거나 불리언이 아니면 isActive', () {
      var v = FormAcceptStatus.parse({'isActive': true, 'accepting': false});
      expect((v.isActive, v.accepting), (true, false));
      v = FormAcceptStatus.parse({'isActive': true});
      expect((v.isActive, v.accepting), (true, true));
      v = FormAcceptStatus.parse({'isActive': false});
      expect((v.isActive, v.accepting), (false, false));
      v = FormAcceptStatus.parse({'isActive': true, 'accepting': 'x'});
      expect(v.accepting, isTrue);
      v = FormAcceptStatus.parse({'isActive': true, 'accepting': null});
      expect(v.accepting, isTrue);
      v = FormAcceptStatus.parse(<String, dynamic>{});
      expect((v.isActive, v.accepting), (false, false));
    });

    test('안내 문구: 기간 때문에 받지 않음과 기간 설명', () {
      expect(
        outOfPeriodNotice,
        '접수는 켜져 있지만 지금은 지원 기간이 아니라서 받지 않아요. 기간을 바꾸거나 정하지 않음으로 해 주세요.',
      );
      expect(
        periodHelp,
        '마감 시각이 되면 자동으로 접수가 닫혀요. 시작 시각을 정하면 그 시각부터 받아요. 기간을 정하지 않으면 접수 스위치로만 열고 닫아요.',
      );
      expect(periodHelp.contains('자동으로 열고 닫지 않'), isFalse);
      expect(periodHelp.contains('보여 주기만'), isFalse);
    });
  });

  group('ApplicationFormData', () {
    Map<String, dynamic> json({
      Object? accepting = _absent,
      bool active = true,
    }) => {
      'id': 3,
      'isActive': active,
      if (!identical(accepting, _absent)) 'accepting': accepting,
      'startDate': null,
      'endDate': '2026-12-20T18:00:00',
      'questions': <Object?>[],
    };

    test('accepting이 있으면 읽는다', () {
      final f = ApplicationFormData.fromJson(json(accepting: false));
      expect(f.isActive, isTrue);
      expect(f.accepting, isFalse);
      expect(f.acceptStatus, FormAcceptStatus.outOfPeriod);
    });

    test('accepting이 없는 이전 서버면 isActive로 대신한다', () {
      expect(
        ApplicationFormData.fromJson(json()).acceptStatus,
        FormAcceptStatus.accepting,
      );
      expect(
        ApplicationFormData.fromJson(json(active: false)).acceptStatus,
        FormAcceptStatus.off,
      );
    });

    test('코드로 만들 때도 accepting을 안 주면 isActive와 같다', () {
      const f = ApplicationFormData(id: 1, isActive: true, questions: []);
      expect(f.accepting, isTrue);
    });
  });

  group('불러오기', () {
    late HttpClientAdapter original;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      original = ApiClient.instance.httpClientAdapter;
    });
    tearDown(() => ApiClient.instance.httpClientAdapter = original);

    test('GET /admin/application-form 응답의 accepting을 담고, 경로는 그대로이다', () async {
      final http = FakeHttpAdapter((o) async {
        if (o.path.endsWith('/admin/application-form')) {
          return ResponseBody.fromString(
            jsonEncode({
              'success': true,
              'data': {
                'id': 1,
                'isActive': true,
                'accepting': false,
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
      expect(n.state.form!.acceptStatus, FormAcceptStatus.outOfPeriod);
    });
  });
}

const _absent = Object();
