import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 보장 기간이나 보장 횟수가 바뀌었을 수 있다는 신호. 회비 회차, 자유활동 기간, 학기를 저장한 쪽이 [bump]를 부르고,
/// 횟수를 보여 주는 화면(일정 탭의 달력, 임원 출석 현황)이 듣고 서버 값으로 다시 받는다
class GuaranteeRevision extends StateNotifier<int> {
  GuaranteeRevision() : super(0);

  void bump() {
    if (mounted) state++;
  }
}

final guaranteeRevisionProvider = StateNotifierProvider<GuaranteeRevision, int>(
  (ref) => GuaranteeRevision(),
);
