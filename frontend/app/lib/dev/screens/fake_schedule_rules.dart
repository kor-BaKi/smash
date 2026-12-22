import 'dart:async';

import '../../features/schedule_admin/schedule_models.dart';
import '../../features/schedule_admin/schedule_provider.dart';
import '../../features/schedule_admin/schedule_remote.dart';

/// 갤러리와 테스트가 쓰는 정규활동 일정: 월~금 × 1-3시/3-5시 열 칸 (id 1~10).
/// [noGroup]에 든 칸 키(`MON/SLOT_13_15`)는 조가 없고, [off]에 든 칸은 꺼져 있고, [missing]에 든 칸은 서버가 주지 않는다
List<ScheduleSlot> fakeScheduleSlots({
  Set<String> noGroup = const {},
  Set<String> off = const {},
  Set<String> missing = const {},
}) {
  const days = ['MON', 'TUE', 'WED', 'THU', 'FRI'];
  const slots = ['SLOT_13_15', 'SLOT_15_17'];
  final list = <ScheduleSlot>[];
  var id = 1;
  for (final d in days) {
    for (final s in slots) {
      final key = scheduleKey(d, s);
      if (!missing.contains(key)) {
        list.add(
          ScheduleSlot(
            id: id,
            dayOfWeek: d,
            timeSlot: s,
            isActive: !off.contains(key),
            groupExists: !noGroup.contains(key),
          ),
        );
      }
      id++;
    }
  }
  return list;
}

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - [fetchError]가 있으면 목록 받기가 그 오류로 실패한다 ([fetchErrors]는 앞에서부터 한 번씩 쓴다)
/// - [saveErrors]는 앞에서부터 한 번씩 저장을 그 오류로 실패시킨다. [applySaveOnError]이면 실패해도 서버에는 저장된 것으로 본다
/// - [hangFetch], [hangSave]이면 그 호출이 끝나지 않는다 (불러오는 중, 저장 중 장면)
class FakeScheduleRemote extends ScheduleRemote {
  FakeScheduleRemote({
    List<ScheduleSlot>? slots,
    this.fetchError,
    List<Object> fetchErrors = const [],
    List<Object> saveErrors = const [],
    this.applySaveOnError = false,
    this.hangFetch = false,
    this.hangSave = false,
  }) : slots = slots ?? fakeScheduleSlots(),
       saveErrors = [...saveErrors],
       fetchErrors = [...fetchErrors];

  List<ScheduleSlot> slots;
  Object? fetchError;
  final List<Object> fetchErrors;
  final List<Object> saveErrors;
  bool applySaveOnError;
  bool hangFetch;
  bool hangSave;

  final List<String> calls = [];

  /// 마지막 저장 요청의 칸 값 (`MON/SLOT_13_15` → 켜짐)
  Map<String, bool>? lastSaved;
  int saveCount = 0;

  @override
  Future<List<ScheduleSlot>> fetch() async {
    calls.add('fetch');
    if (hangFetch) return Completer<List<ScheduleSlot>>().future;
    if (fetchErrors.isNotEmpty) throw fetchErrors.removeAt(0);
    if (fetchError != null) throw fetchError!;
    return [...slots];
  }

  void _apply(List<ScheduleSave> items) {
    slots = [
      for (final s in slots)
        ScheduleSlot(
          id: s.id,
          dayOfWeek: s.dayOfWeek,
          timeSlot: s.timeSlot,
          isActive:
              items.where((i) => i.key == s.key).firstOrNull?.isActive ??
              s.isActive,
          groupExists: s.groupExists,
        ),
    ];
  }

  @override
  Future<void> save(List<ScheduleSave> items) async {
    calls.add('save');
    saveCount++;
    lastSaved = {for (final i in items) i.key: i.isActive};
    if (hangSave) return Completer<void>().future;
    if (saveErrors.isNotEmpty) {
      final e = saveErrors.removeAt(0);
      if (applySaveOnError) _apply(items);
      throw e;
    }
    _apply(items);
  }
}

/// 갤러리가 시작 상태를 정해 두려는 정규활동 요일 화면 (불러오기는 하지 않는다. 저장은 [FakeScheduleRemote]를 거친다)
class PresetScheduleNotifier extends ScheduleNotifier {
  PresetScheduleNotifier({
    required ScheduleRemote remote,
    required ScheduleState initial,
  }) : super(remote) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}
