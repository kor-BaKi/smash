import 'package:dio/dio.dart';

import 'api_client.dart';

class ActivityAdminApi {
  static final Dio _dio = ApiClient.instance;

  // 활동 수동 제어 (취소/복구, REGULAR<->FREE 전환)
  static Future<void> updateActivity(
    int activityId, {
    bool? isCancelled,
    String? activityType,
  }) async {
    await _dio.patch(
      '/admin/activities/$activityId',
      data: {'isCancelled': ?isCancelled, 'activityType': ?activityType},
    );
  }
}
