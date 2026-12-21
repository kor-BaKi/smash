import 'dart:async';

import '../../features/availability/availability_provider.dart';
import '../../features/availability/availability_remote.dart';
import '../../features/members/member_models.dart';

/// 갤러리와 테스트가 쓰는 조 목록: 월~금 × 1-3시/3-5시 열 개. [skip]에 든 조 번호는 만들어지지 않은 것으로 뺀다
List<MemberGroup> availabilityGroups({Set<int> skip = const {}}) {
  const days = [
    ('MON', '월'),
    ('TUE', '화'),
    ('WED', '수'),
    ('THU', '목'),
    ('FRI', '금'),
  ];
  const slots = [('SLOT_13_15', '1-3시'), ('SLOT_15_17', '3-5시')];
  final list = <MemberGroup>[];
  var id = 1;
  for (final d in days) {
    for (final s in slots) {
      if (!skip.contains(id)) {
        list.add(
          MemberGroup(
            id: id,
            label: '${d.$2} ${s.$2}',
            dayOfWeek: d.$1,
            timeSlot: s.$1,
          ),
        );
      }
      id++;
    }
  }
  return list;
}

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - 오류 값이 있으면 그 호출은 그 오류로 실패한다 ([submitErrors]는 앞에서부터 한 번씩 쓴다)
/// - [applySubmitOnError]가 true이면 제출이 실패(예: 연결 끊김)해도 서버에는 저장된 것으로 본다 (결과를 알 수 없는 오류 장면)
/// - [hangGroups], [hangSubmit]이면 그 호출이 끝나지 않는다 (불러오는 중, 처리 중 장면)
class FakeAvailabilityRemote extends AvailabilityRemote {
  FakeAvailabilityRemote({
    List<MemberGroup>? groupsValue,
    this.mineValue = const [],
    this.groupsError,
    this.mineError,
    this.hangGroups = false,
    this.hangMine = false,
    this.hangSubmit = false,
    this.applySubmitOnError = false,
    List<Object> submitErrors = const [],
  }) : groupsValue = groupsValue ?? availabilityGroups(),
       submitErrors = [...submitErrors];

  List<MemberGroup> groupsValue;
  List<int> mineValue;
  Object? groupsError;
  Object? mineError;
  bool hangGroups;
  bool hangMine;
  bool hangSubmit;
  bool applySubmitOnError;
  final List<Object> submitErrors;

  final List<String> calls = [];
  List<int>? lastSubmitted;

  @override
  Future<List<MemberGroup>> groups() async {
    calls.add('groups');
    if (hangGroups) return Completer<List<MemberGroup>>().future;
    if (groupsError != null) throw groupsError!;
    return groupsValue;
  }

  @override
  Future<List<int>> mine() async {
    calls.add('mine');
    if (hangMine) return Completer<List<int>>().future;
    if (mineError != null) throw mineError!;
    return mineValue;
  }

  @override
  Future<List<int>> submit(List<int> groupIds) async {
    calls.add('submit $groupIds');
    lastSubmitted = groupIds;
    if (hangSubmit) return Completer<List<int>>().future;
    if (submitErrors.isNotEmpty) {
      final e = submitErrors.removeAt(0);
      if (applySubmitOnError) mineValue = [...groupIds];
      throw e;
    }
    mineValue = [...groupIds];
    return mineValue;
  }
}

/// 갤러리가 시작 상태를 정해 두려는 가능 요일 화면 (불러오기는 하지 않는다. 제출은 [FakeAvailabilityRemote]를 거친다)
class PresetAvailabilityFormNotifier extends AvailabilityFormNotifier {
  PresetAvailabilityFormNotifier({
    required AvailabilityRemote remote,
    required AvailabilityFormState initial,
  }) : super(remote) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}

/// 갤러리가 시작 상태를 정해 두려는 홈 안내 카드의 값 (불러오기는 하지 않는다)
class PresetAvailabilitySummaryNotifier extends AvailabilitySummaryNotifier {
  PresetAvailabilitySummaryNotifier({
    required AvailabilityRemote remote,
    required AvailabilitySummary initial,
  }) : super(remote) {
    state = initial;
  }

  int loadCalls = 0;

  @override
  Future<void> load({bool silent = false}) async {
    loadCalls++;
  }
}
