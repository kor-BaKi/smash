import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 푸시 알림이 들어오는 곳. 앱은 이 인터페이스로만 알림을 받아서, 테스트와 갤러리는 푸시 SDK 없이 가짜로 바꿔 끼운다.
///
/// 알림의 data는 `RemoteMessage.data`(문자열 값)이다. 제목과 본문은 쓰지 않는다 (이동 정보만 필요하다).
abstract class PushSource {
  /// 앱이 꺼져 있다가 알림을 눌러서 **시작**됐다면 그 알림의 data (한 번만 있다). 아니면 null
  Future<Map<String, Object?>?> initialMessage();

  /// 앱이 백그라운드에 있다가 알림을 눌러서 **돌아왔을 때**의 알림 data
  Stream<Map<String, Object?>> get opened;

  /// 앱을 **보고 있는 중에** 도착한 알림 data
  Stream<Map<String, Object?>> get foreground;
}

/// 실제 푸시 SDK(Firebase)로 받는다. 초기화되지 않았거나 SDK를 쓸 수 없으면(테스트 등) 아무것도 오지 않는 것으로 본다
class FirebasePushSource implements PushSource {
  @override
  Future<Map<String, Object?>?> initialMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      return message?.data;
    } catch (_) {
      return null;
    }
  }

  Stream<Map<String, Object?>> _safe(Stream<RemoteMessage> Function() make) {
    try {
      return make()
          .map<Map<String, Object?>>((message) => message.data)
          .handleError((Object _) {});
    } catch (_) {
      return const Stream.empty();
    }
  }

  @override
  Stream<Map<String, Object?>> get opened =>
      _safe(() => FirebaseMessaging.onMessageOpenedApp);

  @override
  Stream<Map<String, Object?>> get foreground =>
      _safe(() => FirebaseMessaging.onMessage);
}

final pushSourceProvider = Provider<PushSource>((ref) => FirebasePushSource());
