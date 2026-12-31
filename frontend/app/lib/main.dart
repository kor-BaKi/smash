import 'dart:async';

import 'package:app/features/home/provider/auth_provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/licenses/font_licenses.dart';
import 'features/push/push_permission.dart';
import 'firebase_options.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses(); // 라이선스 화면에 글꼴 라이선스 등록 (전문은 화면을 열 때 읽음)
  await initializeDateFormatting('ko_KR', null);
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(
    _firebaseMessagingBackgroundHandler,
  );

  // iOS에서 앱이 켜져 있을 때도 배너/소리/뱃지 표시
  unawaited(
    FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        )
        .catchError((Object _) {}),
  );

  // 서버의 답을 기다리지 않고 첫 화면을 보인다. 확인하는 동안은 시작 화면이고, 부르는 즉시 그 상태가 되므로
  // 로그인 화면이 잠깐 보이는 일은 없다
  final container = ProviderContainer();
  unawaited(container.read(authProvider.notifier).checkToken());

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const SmashApp(),
    ),
  );

  // 알림 권한은 첫 화면이 보인 뒤에 묻는다
  askPushPermissionWhenReady(
    container,
    () => FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    ),
  );
}
