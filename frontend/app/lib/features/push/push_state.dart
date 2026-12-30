import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'push_target.dart';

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

/// 화면 위에 보이는 알림 하나: 앱을 보는 중에 온 알림(Android. iPhone은 시스템이 직접 보여 준다)이나,
/// 시스템 알림을 눌렀을 때 이동할지 묻는 글(둘 다)
class PushBanner {
  const PushBanner({
    required this.title,
    required this.body,
    required this.target,
    required this.seq,
    this.asking = false,
  });

  final String title;
  final String body;

  /// 누르면 갈 곳. 모르는 종류의 알림이면 null
  final PushTarget? target;

  /// 알림마다 다른 번호 (내용이 같아도 새 알림으로 알아본다)
  final int seq;

  /// 하던 일이 사라질 수 있어서 이동할지 묻는 중
  final bool asking;

  PushBanner ask() => PushBanner(
    title: title,
    body: body,
    target: target,
    seq: seq,
    asking: true,
  );
}

/// 지금 화면 위에 보이는 알림. 한 번에 하나만 있다
final pushBannerProvider = StateProvider<PushBanner?>((ref) => null);

/// 안내 문구
abstract final class PushMessages {
  static const pollNotFound = '찾을 수 없는 투표예요. 삭제되었을 수 있어요.';
  static const activityGone = '지금 보이는 활동이 아니에요. 이미 지났거나 취소되었을 수 있어요.';

  // 앱을 보는 중에 온 알림
  static const bannerSpoken = '새 알림';
  static const bannerClose = '알림 닫기';
  static const askTitle = '이동할까요?';
  static const askMessage = '열려 있는 화면이 닫히고, 작성 중인 내용은 사라져요.';
  static const askGo = '이동하기';
  static const askStay = '그대로 있기';
}
