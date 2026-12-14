import '../../features/home/provider/participation_sheet_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 참여 현황. 서버를 건드리지 않는다. 받기는 호출만 기록하고 상태를 바꾸지 않는다.
class FakeParticipationSheetNotifier extends ParticipationSheetNotifier {
  FakeParticipationSheetNotifier(
    super.key, {
    ParticipationSheetState initial = const ParticipationSheetState(),
  }) {
    state = initial;
  }

  final List<bool> loadCalls = [];
  int retryNoResponseCalls = 0;

  /// 화면 밖에서 서버 값이 바뀐 것처럼 상태를 바꾼다
  void setState(ParticipationSheetState next) => state = next;

  @override
  Future<void> load({bool silent = false}) async {
    loadCalls.add(silent);
  }

  @override
  Future<void> retryNoResponse() async {
    retryNoResponseCalls++;
  }
}
