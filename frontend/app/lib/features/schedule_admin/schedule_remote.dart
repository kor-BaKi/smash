import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'schedule_models.dart';

/// 정규활동 요일 화면이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class ScheduleRemote {
  const ScheduleRemote();

  /// 일정 칸 목록 (`GET /admin/activity-schedules`)
  Future<List<ScheduleSlot>> fetch();

  /// 저장 (`PUT /admin/activity-schedules`). 칸마다 갱신하는 요청이고 전체 교체가 아니다
  Future<void> save(List<ScheduleSave> items);
}

/// 저장할 한 칸
class ScheduleSave {
  const ScheduleSave(this.dayOfWeek, this.timeSlot, this.isActive);

  final String dayOfWeek;
  final String timeSlot;
  final bool isActive;

  Map<String, dynamic> toJson() => {
    'dayOfWeek': dayOfWeek,
    'timeSlot': timeSlot,
    'isActive': isActive,
  };

  String get key => scheduleKey(dayOfWeek, timeSlot);
}

class ApiScheduleRemote extends ScheduleRemote {
  const ApiScheduleRemote();

  @override
  Future<List<ScheduleSlot>> fetch() async {
    final response = await ApiClient.instance.get<dynamic>(
      '/admin/activity-schedules',
    );
    final data = (response.data as Map)['data'] as List;
    return [
      for (final j in data)
        if (j is Map<String, dynamic>) ?ScheduleSlot.tryFromJson(j),
    ];
  }

  @override
  Future<void> save(List<ScheduleSave> items) async {
    await ApiClient.instance.put<dynamic>(
      '/admin/activity-schedules',
      data: {
        'schedules': [for (final i in items) i.toJson()],
      },
    );
  }
}

final scheduleRemoteProvider = Provider<ScheduleRemote>(
  (ref) => const ApiScheduleRemote(),
);
