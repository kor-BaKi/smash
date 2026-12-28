import 'package:app/core/api/api_client.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 내 정보의 조 이름이 실제로 부르는 서버: `GET /groups`
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  test('GET /groups로 조 번호와 이름을 받고, 모양이 다른 항목은 건너뛴다', () async {
    final http = FakeHttpAdapter(
      (o) async => jsonResponse(200, {
        'success': true,
        'data': [
          {
            'id': 3,
            'label': '금 1-3시',
            'dayOfWeek': 'FRI',
            'timeSlot': 'SLOT_13_15',
          },
          {'label': '번호 없음'},
        ],
      }),
    );
    ApiClient.instance.httpClientAdapter = http;
    final groups = await const ApiProfileDataSource().loadGroups();
    expect(groups.map((g) => (g.id, g.label)), [(3, '금 1-3시')]);
    expect(http.requests.single.method, 'GET');
    expect(http.requests.single.path, endsWith('/groups'));
  });

  test('실패하면 예외를 던진다', () async {
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
    await expectLater(
      const ApiProfileDataSource().loadGroups(),
      throwsA(isA<DioException>()),
    );
  });
}
