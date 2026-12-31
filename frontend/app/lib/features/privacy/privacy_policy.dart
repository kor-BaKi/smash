import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/components/components.dart';

abstract final class PrivacyMessages {
  static const title = '개인정보 처리방침';
  static const openFailed = '개인정보 처리방침을 열지 못했어요. 인터넷 브라우저가 있는지 확인해 주세요.';
}

/// 웹 주소를 바깥 브라우저로 연다. 열었으면 true
typedef PrivacyPolicyLauncher = Future<bool> Function(Uri uri);

/// 테스트에서는 이것을 바꿔 끼워 실제 브라우저를 열지 않는다
final privacyPolicyLauncherProvider = Provider<PrivacyPolicyLauncher>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// 개인정보 처리방침을 바깥 브라우저로 연다. 보던 화면은 그대로 두고, 열지 못하면 알려 준다
Future<void> openPrivacyPolicy(BuildContext context, WidgetRef ref) async {
  bool opened;
  try {
    opened = await ref.read(privacyPolicyLauncherProvider)(
      Uri.parse(AppConstants.privacyPolicyUrl),
    );
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  showSmashSnackBar(
    context,
    PrivacyMessages.openFailed,
    tone: SmashSnackTone.error,
  );
}
