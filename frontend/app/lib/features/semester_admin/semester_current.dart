import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../activity_admin/activity_day_model.dart';

/// 학기 하나의 기간 (`GET /semesters/current`의 current, next)
class SemesterRange {
  const SemesterRange({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  static SemesterRange? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final start = parseServerDay(json['startDate'] as String?);
    final end = parseServerDay(json['endDate'] as String?);
    return start == null || end == null
        ? null
        : SemesterRange(start: start, end: end);
  }
}

/// `GET /semesters/current` (로그인한 누구나): 지금이 학기 중인가, 다음 학기는 언제인가.
/// 학기가 하나도 없으면 registered=false, inSemester=true이다 (매일 활동이 올라오는 지금의 동작)
class SemesterCurrent {
  const SemesterCurrent({
    required this.registered,
    required this.inSemester,
    required this.current,
    required this.next,
    required this.today,
  });

  final bool registered;
  final bool inSemester;
  final SemesterRange? current;
  final SemesterRange? next;

  /// 서버의 오늘 (앱 시계를 쓰지 않는다)
  final DateTime today;

  /// 서버 응답 한 개. 모양이 어긋나면 null
  static SemesterCurrent? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final registered = json['registered'];
    final inSemester = json['inSemester'];
    final today = parseServerDay(json['today'] as String?);
    if (registered is! bool || inSemester is! bool || today == null) {
      return null;
    }
    return SemesterCurrent(
      registered: registered,
      inSemester: inSemester,
      current: SemesterRange.tryFromJson(json['current']),
      next: SemesterRange.tryFromJson(json['next']),
      today: today,
    );
  }
}

/// 홈이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class SemesterCurrentRemote {
  const SemesterCurrentRemote();

  Future<SemesterCurrent> fetch();
}

class ApiSemesterCurrentRemote extends SemesterCurrentRemote {
  const ApiSemesterCurrentRemote();

  @override
  Future<SemesterCurrent> fetch() async {
    final response = await ApiClient.instance.get<dynamic>(
      '/semesters/current',
    );
    final data = response.data is Map ? (response.data as Map)['data'] : null;
    final current = SemesterCurrent.tryFromJson(data);
    if (current == null) throw const FormatException('semester current');
    return current;
  }
}

final semesterCurrentRemoteProvider = Provider<SemesterCurrentRemote>(
  (ref) => const ApiSemesterCurrentRemote(),
);

/// 홈의 빈 상태가 보는 학기 정보. **받지 못하거나 모양이 어긋나면 null**이다: 홈은 지금 문구를 그대로 쓴다
/// (학기 API가 홈을 깨뜨리지 않는다)
final semesterCurrentProvider = FutureProvider.autoDispose<SemesterCurrent?>((
  ref,
) async {
  try {
    return await ref.watch(semesterCurrentRemoteProvider).fetch();
  } catch (_) {
    return null;
  }
});
