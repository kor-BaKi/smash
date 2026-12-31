import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// 이 기기의 알림 토큰을 서버에 등록한다. 등록되지 않으면 이 기기에 알림이 오지 않으므로, 실패하면 조용히 다시 시도한다.
///
/// - 간격을 늘리며([retryDelays]) 다시 시도하고, 그래도 안 되면 멈췄다가 앱이 화면으로 돌아오거나([retry])
///   끊겼던 연결이 돌아오면([connectionChanged]) 처음부터 다시 한다. 등록되면 멈춘다
/// - 로그인할 때마다 [start], 로그인이 풀리면 [stop]을 부른다. [stop]은 기다리던 재시도와 보내던 요청을 함께 취소해서
///   앞 계정으로 등록되는 일이 없게 한다
/// - 토큰 변경은 등록이 실패해도 듣는다. 새 토큰이 오면 하던 일을 버리고 새 토큰을 등록한다
/// - Google Play 서비스가 없는 기기는 토큰을 받을 수 없어서 앱을 다시 켤 때까지 시도하지 않는다
///
/// 토큰은 메모리에만 두고 로그나 저장소에 남기지 않는다.
class PushRegistrar {
  PushRegistrar({
    required this._token,
    required this._tokenChanges,
    required this._save,
    required this._uptime,
  });

  final Future<String?> Function() _token;
  final Stream<String> Function() _tokenChanges;
  final Future<void> Function(String token, CancelToken cancel) _save;
  final Duration Function() _uptime;

  static const retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 45),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  /// 앱을 자주 오가거나 연결이 자주 끊겨도 마지막 시도에서 이만큼은 지난 뒤에 처음부터 다시 한다
  static const minRetryInterval = Duration(seconds: 30);

  /// 토큰 요청이 끝나지 않는 기기가 있어서 이만큼 기다리고 실패로 본다
  static const tokenTimeout = Duration(seconds: 30);

  /// 마지막으로 서버에 보낸 토큰. 응답을 받지 못했어도 서버에는 저장됐을 수 있어서 보내기 전에 기억한다 (로그아웃할 때 이것을 지운다)
  String? get sentToken => _sentToken;
  String? _sentToken;

  bool _started = false;
  bool _registered = false;
  bool _noPlayServices = false;
  bool _disconnected = false;

  /// 하고 있는 시도의 번호. 멈추거나 새로 시작하면 바뀌어서, 늦게 끝난 앞의 시도는 아무것도 하지 않는다
  int _run = 0;
  bool _running = false;
  int _failures = 0;
  Duration? _lastAttempt;
  Timer? _timer;
  Duration _nextAttempt = Duration.zero;
  CancelToken? _request;
  StreamSubscription<String>? _changes;

  /// 로그인했다. 첫 시도가 끝나면 완료된다 (성공하지 않아도 오류를 던지지 않는다)
  Future<void> start() {
    stop();
    _sentToken = null;
    _started = true;
    _listen();
    return _attempt();
  }

  /// 로그인이 풀렸다. [sentToken]은 로그아웃이 쓸 수 있게 [forget]할 때까지 둔다
  void stop() {
    _abandon();
    _started = false;
    _registered = false;
    _disconnected = false;
    _failures = 0;
    _lastAttempt = null;
    unawaited(_changes?.cancel());
    _changes = null;
  }

  void forget() => _sentToken = null;

  /// 아직 등록하지 못했으면 처음부터 다시 시도한다 (앱이 화면으로 돌아왔을 때)
  void retry() {
    if (!_started || _registered || _noPlayServices || _running) return;
    final now = _uptime();
    final last = _lastAttempt;
    final at = last == null ? now : last + minRetryInterval;
    _failures = 0;
    if (at <= now) {
      unawaited(_attempt());
    } else if (_timer == null || _nextAttempt > at) {
      _schedule(at - now);
    }
  }

  /// 서버와의 연결 상태. 끊겼다가 돌아온 순간에만 다시 시도한다
  void connectionChanged(bool connected) {
    if (!connected) {
      _disconnected = true;
    } else if (_disconnected) {
      _disconnected = false;
      retry();
    }
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _nextAttempt = _uptime() + delay;
    _timer = Timer(delay, _attempt);
  }

  void _abandon() {
    _run++;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _request?.cancel();
    _request = null;
  }

  void _listen() {
    try {
      _changes = _tokenChanges().listen((token) {
        // 처음 토큰을 받을 때도 변경으로 알려 온다: 이미 보냈거나 보내는 중이면 또 보내지 않는다
        if (token == _sentToken && (_registered || _running)) return;
        _noPlayServices = false;
        _failures = 0;
        unawaited(_attempt(token));
      }, onError: (Object _) {});
    } catch (_) {
      // 알림 서비스를 쓸 수 없다
    }
  }

  Future<void> _attempt([String? changed]) async {
    _abandon();
    final run = _run;
    _running = true;
    _registered = false;
    try {
      final token = changed ?? await _token().timeout(tokenTimeout);
      if (run != _run) return;
      if (token == null || token.isEmpty) throw StateError('no push token');
      _sentToken = token;
      final request = _request = CancelToken();
      await _save(token, request);
      if (run != _run) return;
      _registered = true;
    } catch (e) {
      if (run != _run) return;
      if (isPlayServicesMissing(e)) {
        _noPlayServices = true;
      } else if (_failures < retryDelays.length) {
        _schedule(retryDelays[_failures++]);
      }
    }
    _running = false;
    _request = null;
    _lastAttempt = _uptime();
  }

  /// Google Play 서비스가 없다는 오류인가. 잠깐의 실패(`SERVICE_NOT_AVAILABLE`)와 달리 다시 해도 낫지 않는다
  @visibleForTesting
  static bool isPlayServicesMissing(Object error) =>
      error is FirebaseException &&
      (error.message ?? '').contains('MISSING_INSTANCEID_SERVICE');
}
