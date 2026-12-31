import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/provider/auth_provider.dart';
import '../auth/startup_check.dart';

/// 앱을 켤 때의 로그인 확인이 끝나고 홈이나 로그인 화면이 보인 뒤에 [ask](알림 권한 묻기)를 한 번 부른다.
/// 화면이 뜨기 전이나 연결을 기다리는 화면에서는 묻지 않는다
void askPushPermissionWhenReady(
  ProviderContainer container,
  Future<void> Function() ask,
) {
  late final ProviderSubscription<bool> sub;
  sub = container.listen(
    authProvider.select((s) => s.startup == StartupCheck.done),
    (_, ready) async {
      if (!ready) return;
      final binding = WidgetsBinding.instance;
      // 라우터가 화면을 바꾸는 프레임과 그 화면이 그려진 프레임
      await binding.endOfFrame;
      binding.scheduleFrame();
      await binding.endOfFrame;
      sub.close();
      try {
        await ask();
      } catch (_) {
        // 묻지 못해도 앱은 그대로 쓴다
      }
    },
    fireImmediately: true,
  );
}
