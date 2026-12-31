import 'dart:async';

import '../../features/push/push_source.dart';

/// 갤러리와 테스트가 쓰는 가짜 푸시 알림 통로. 푸시 SDK도, 실제 알림도 쓰지 않는다.
///
/// - [initial]: 앱이 꺼져 있다가 알림을 눌러 시작된 것처럼 처음에 한 번 돌려주는 data
/// - [tapOpened]: 백그라운드에 있던 앱이 알림을 눌러 돌아온 것처럼 data를 보낸다
/// - [deliver]: 앱을 보는 중에 알림이 도착한 것처럼 data와 글을 보낸다
class FakePushSource implements PushSource {
  FakePushSource({this.initial});

  Map<String, Object?>? initial;
  bool _initialTaken = false;

  final _opened = StreamController<Map<String, Object?>>.broadcast();
  final _foreground = StreamController<PushMessage>.broadcast();

  @override
  Future<Map<String, Object?>?> initialMessage() async {
    if (_initialTaken) return null;
    _initialTaken = true;
    return initial;
  }

  @override
  Stream<Map<String, Object?>> get opened => _opened.stream;

  @override
  Stream<PushMessage> get foreground => _foreground.stream;

  void tapOpened(Map<String, Object?> data) => _opened.add(data);

  void deliver(
    Map<String, Object?> data, {
    String title = '',
    String body = '',
  }) => _foreground.add(PushMessage(data, title: title, body: body));

  Future<void> close() async {
    await _opened.close();
    await _foreground.close();
  }

  /// 서버 `PushData`와 같은 모양의 data
  static Map<String, Object?> poll(Object pollId) => {
    'type': 'POLL',
    'pollId': '$pollId',
  };
  static Map<String, Object?> activity(Object activityId) => {
    'type': 'ACTIVITY',
    'activityId': '$activityId',
  };
  static Map<String, Object?> settlement(Object activityId, Object groupId) => {
    'type': 'SETTLEMENT',
    'activityId': '$activityId',
    'transportGroupId': '$groupId',
  };
}
