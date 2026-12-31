import '../../features/activity_admin/activity_day_provider.dart';
import '../../features/activity_admin/activity_photos_provider.dart';
import '../../features/activity_admin/attendance_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 날짜별 활동 관리. 서버를 건드리지 않는다.
/// 불러오기는 호출만 기록하고 상태를 바꾸지 않는다. 취소와 전환은 [onChange]가 있으면 그 결과를, 없으면 성공하고 상태가 바뀐다
class FakeActivityDayNotifier extends ActivityDayNotifier {
  FakeActivityDayNotifier({
    ActivityDayState initial = const ActivityDayState(),
    this.onChange,
  }) {
    state = initial;
  }

  Future<DayActionResult> Function(String kind, int id)? onChange;
  final List<String> calls = [];

  @override
  Future<void> load({DateTime? date, bool silent = false}) async {
    calls.add(
      'load ${date == null ? 'today' : '${date.month}/${date.day}'}${silent ? ' silent' : ''}',
    );
  }

  @override
  Future<DayActionResult> setCancelled(int activityId, bool cancelled) async {
    calls.add('cancel $activityId $cancelled');
    if (onChange != null) return onChange!('cancel', activityId);
    return DayActionResult.done;
  }

  @override
  Future<DayActionResult> setType(int activityId, String type) async {
    calls.add('type $activityId $type');
    if (onChange != null) return onChange!('type', activityId);
    return DayActionResult.done;
  }
}

class FakeActivityPhotosNotifier extends ActivityPhotosNotifier {
  FakeActivityPhotosNotifier(
    super.activityId, {
    ActivityPhotosState initial = const ActivityPhotosState(),
  }) {
    state = initial;
  }

  final List<String> calls = [];

  @override
  Future<void> load({bool silent = false}) async {
    calls.add('load${silent ? ' silent' : ''}');
  }

  @override
  Future<UploadResult> upload(List<String> paths) async {
    calls.add('upload ${paths.length}');
    return UploadResult.done;
  }

  @override
  Future<DeleteResult> delete(int photoId) async {
    calls.add('delete $photoId');
    return DeleteResult.done;
  }
}

class FakeAttendanceNotifier extends AttendanceNotifier {
  FakeAttendanceNotifier(AttendanceViewState initial) {
    state = initial;
  }

  @override
  Future<void> start() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<void> move(int step) async {}

  @override
  Future<void> selectGroup(int groupId) async {
    state = state.copyWith(selectedGroupId: groupId);
  }
}
