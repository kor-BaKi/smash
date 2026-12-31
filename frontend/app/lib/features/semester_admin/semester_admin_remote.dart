import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../activity_admin/activity_day_model.dart';
import '../activity_admin/activity_day_provider.dart' show serverDayFromHeader;
import 'semester_admin_models.dart';

/// 목록과 서버의 오늘 (응답 머리글의 시각. 앱은 자기 시계를 쓰지 않는다. 읽지 못하면 null)
class SemesterAdminList {
  const SemesterAdminList({required this.semesters, required this.serverToday});

  final List<AdminSemester> semesters;
  final DateTime? serverToday;
}

/// 학기 일정 화면이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class SemesterAdminRemote {
  const SemesterAdminRemote();

  /// 목록 (`GET /admin/semesters`, 시작일 순)
  Future<SemesterAdminList> fetch();

  /// 추가 (`POST /admin/semesters`)
  Future<AdminSemester> create(DateTime start, DateTime end);

  /// 수정 (`PUT /admin/semesters/{id}`)
  Future<AdminSemester> update(int id, DateTime start, DateTime end);

  /// 삭제 (`DELETE /admin/semesters/{id}`)
  Future<void> delete(int id);
}

class ApiSemesterAdminRemote extends SemesterAdminRemote {
  const ApiSemesterAdminRemote();

  Map<String, dynamic> _body(DateTime start, DateTime end) => {
    'startDate': serverDateText(start),
    'endDate': serverDateText(end),
  };

  AdminSemester _one(dynamic data) {
    final json = data is Map && data['data'] is Map
        ? (data['data'] as Map).cast<String, dynamic>()
        : null;
    // 저장 응답에 상태가 없으면 임시로 "예정"으로 읽는다 (서버는 상태를 함께 주고, 화면은 곧바로 목록을 다시 받아 맞춘다)
    final semester = json == null
        ? null
        : AdminSemester.tryFromSaved(json, fallback: SemesterStatus.upcoming);
    if (semester == null) throw const FormatException('semester');
    return semester;
  }

  @override
  Future<SemesterAdminList> fetch() async {
    final response = await ApiClient.instance.get<dynamic>('/admin/semesters');
    final data = (response.data as Map)['data'] as List;
    return SemesterAdminList(
      semesters: [
        for (final j in data)
          if (j is Map<String, dynamic>) ?AdminSemester.tryFromJson(j),
      ],
      serverToday: serverDayFromHeader(response.headers.value('date')),
    );
  }

  @override
  Future<AdminSemester> create(DateTime start, DateTime end) async {
    final response = await ApiClient.instance.post<dynamic>(
      '/admin/semesters',
      data: _body(start, end),
    );
    return _one(response.data);
  }

  @override
  Future<AdminSemester> update(int id, DateTime start, DateTime end) async {
    final response = await ApiClient.instance.put<dynamic>(
      '/admin/semesters/$id',
      data: _body(start, end),
    );
    return _one(response.data);
  }

  @override
  Future<void> delete(int id) async {
    await ApiClient.instance.delete<dynamic>('/admin/semesters/$id');
  }
}

final semesterAdminRemoteProvider = Provider<SemesterAdminRemote>(
  (ref) => const ApiSemesterAdminRemote(),
);
