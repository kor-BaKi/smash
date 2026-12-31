import 'package:dio/dio.dart';

import 'api_client.dart';

class TaxiSettlementApi {
  static final Dio _dio = ApiClient.instance;

  // 정산 생성
  static Future<Map<String, dynamic>> create(
    int activityId,
    int groupId,
    int totalAmount,
    String accountBank,
    String accountNumber, {
    bool sendNotification = true,
  }) async {
    final response = await _dio.post(
      '/activities/$activityId/transport-groups/$groupId/settlement',
      data: {
        'totalAmount': totalAmount,
        'accountBank': accountBank,
        'accountNumber': accountNumber,
        'sendNotification': sendNotification,
      },
    );
    return response.data['data'];
  }

  // 납부 확인. 뒤집기가 아니라 바꿀 값을 보내서, 두 번 보내도 결과가 같다
  static Future<void> setPayment(
    int settlementId,
    int userId,
    bool paid,
  ) async {
    await _dio.patch(
      '/settlements/$settlementId/payments/$userId',
      data: {'paid': paid},
    );
  }

  // 정산 삭제
  static Future<void> delete(int settlementId) async {
    await _dio.delete('/settlements/$settlementId');
  }
}
