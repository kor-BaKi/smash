import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../activity_admin/activity_day_model.dart';
import '../activity_admin/activity_day_provider.dart' show serverDayFromHeader;
import 'free_period_models.dart';

/// 목록과 서버의 오늘 (응답 머리글의 시각. 앱은 자기 시계를 쓰지 않는다. 읽지 못하면 null)
class FreePeriodList {
  const FreePeriodList({required this.periods, required this.serverToday});

  final List<FreePeriod> periods;
  final DateTime? serverToday;
}

/// 자유활동 기간 화면이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class FreePeriodRemote {
  const FreePeriodRemote();

  /// 목록 (`GET /admin/free-periods`, 시작일 순)
  Future<FreePeriodList> fetch();

  /// 추가 (`POST /admin/free-periods`)
  Future<FreePeriod> create(DateTime start, DateTime end);

  /// 수정 (`PUT /admin/free-periods/{id}`)
  Future<FreePeriod> update(int id, DateTime start, DateTime end);

  /// 삭제 (`DELETE /admin/free-periods/{id}`)
  Future<void> delete(int id);
}

class ApiFreePeriodRemote extends FreePeriodRemote {
  const ApiFreePeriodRemote();

  Map<String, dynamic> _body(DateTime start, DateTime end) => {
    'startDate': serverDateText(start),
    'endDate': serverDateText(end),
  };

  FreePeriod _one(dynamic data) {
    final period = data is Map<String, dynamic>
        ? FreePeriod.tryFromJson((data['data'] as Map).cast<String, dynamic>())
        : null;
    if (period == null) throw const FormatException('free period');
    return period;
  }

  @override
  Future<FreePeriodList> fetch() async {
    final response = await ApiClient.instance.get<dynamic>(
      '/admin/free-periods',
    );
    final data = (response.data as Map)['data'] as List;
    return FreePeriodList(
      periods: [
        for (final j in data)
          if (j is Map<String, dynamic>) ?FreePeriod.tryFromJson(j),
      ],
      serverToday: serverDayFromHeader(response.headers.value('date')),
    );
  }

  @override
  Future<FreePeriod> create(DateTime start, DateTime end) async {
    final response = await ApiClient.instance.post<dynamic>(
      '/admin/free-periods',
      data: _body(start, end),
    );
    return _one(response.data);
  }

  @override
  Future<FreePeriod> update(int id, DateTime start, DateTime end) async {
    final response = await ApiClient.instance.put<dynamic>(
      '/admin/free-periods/$id',
      data: _body(start, end),
    );
    return _one(response.data);
  }

  @override
  Future<void> delete(int id) async {
    await ApiClient.instance.delete<dynamic>('/admin/free-periods/$id');
  }
}

final freePeriodRemoteProvider = Provider<FreePeriodRemote>(
  (ref) => const ApiFreePeriodRemote(),
);
