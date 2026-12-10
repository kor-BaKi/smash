import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 푸시 알림으로 홈 탭을 보이라는 요청. 홈 셸([HomePage])이 받아서 홈 탭을 고르고 false로 되돌린다.
/// (알림을 눌렀을 때 일정이나 내 정보 탭에 있었어도, 뒤로 가면 홈 탭이 보이게 한다)
final pushShowHomeTabProvider = StateProvider<bool>((ref) => false);

/// 알림으로 이동하려다 대상을 찾지 못했을 때 사용자에게 알릴 안내. 홈 셸이 스낵바로 보이고 비운다
class PushNotice {
  const PushNotice(this.message, this.seq);

  final String message;

  /// 같은 문구가 연달아 와도 새 안내로 알아보게 하는 번호
  final int seq;
}

final pushNoticeProvider = StateProvider<PushNotice?>((ref) => null);

/// 안내 문구
abstract final class PushMessages {
  static const pollNotFound = '찾을 수 없는 투표예요. 삭제되었을 수 있어요.';
  static const activityGone = '지금 보이는 활동이 아니에요. 이미 지났거나 취소되었을 수 있어요.';
  static const settlementNotFound = '정산 정보를 찾을 수 없어요. 호차가 바뀌었거나 없어졌을 수 있어요.';
}
