// 로그인한 유저 정보 상태
import 'dart:async';
import 'dart:io';

import 'package:app/core/api/api_client.dart';
import 'package:app/core/api/auth_api.dart';
import 'package:app/core/error/error_messages.dart';
import 'package:app/core/storage/token_storage.dart';
import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/auth/password_change.dart';
import 'package:app/features/auth/startup_check.dart';
import 'package:app/features/auth/withdraw_result.dart';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/fcm_api.dart';
import '../../push/push_registrar.dart';

class AuthState {
  // 앱의 로그인 상태를 표현하는 데이터 클래스 (지금 누가 로그인했는지)
  // user = null, isLoading = false  → 비로그인 상태
  // user = null, isLoading = true   → 로그인 요청 중
  // user = UserInfo, isLoading = false → 로그인 완료
  // user = null, errorMessage = "실패" → 로그인 실패
  final UserInfo? user;
  final bool isLoading;
  final String? errorMessage;

  /// 로그아웃하는 중 (끝나면 로그인 정보가 사라진다)
  final bool loggingOut;

  /// 앱을 켤 때의 로그인 확인. 끝나기 전에는 시작 화면에 머문다
  final StartupCheck startup;

  /// 확인에 실패한 뒤 다시 확인하는 중
  final bool startupRetrying;

  const AuthState({
    this.user,
    this.isLoading = false,
    this.errorMessage,
    this.loggingOut = false,
    this.startup = StartupCheck.done,
    this.startupRetrying = false,
  });

  bool get isLoggedIn => user != null;

  AuthState copyWith({
    UserInfo? user,
    bool? isLoading,
    String? errorMessage,
    bool? loggingOut,
    bool? startupRetrying,
  }) {
    return AuthState(
      // ?? :  null 이면 오른쪽 값 사용
      user: user ?? this.user,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage ?? this.errorMessage,
      loggingOut: loggingOut ?? this.loggingOut,
      startup: startup,
      startupRetrying: startupRetrying ?? this.startupRetrying,
    );
  }
}

/// 앱으로 돌아올 때 내 정보를 다시 받는 최소 간격 (그 안에 또 돌아오면 다시 받지 않는다)
const Duration userRefreshMinInterval = Duration(seconds: 30);

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier({
    AuthState initial = const AuthState(),
    Duration Function()? uptime,
    Future<String?> Function()? pushToken,
    Future<void> Function()? deletePushToken,
    Stream<String> Function()? pushTokenChanges,
  }) : _uptime = uptime ?? _stopwatchUptime(),
       _pushToken = pushToken ?? _firebaseToken,
       _deletePushToken = deletePushToken ?? _deleteFirebaseToken,
       _pushTokenChanges =
           pushTokenChanges ??
           (() => FirebaseMessaging.instance.onTokenRefresh),
       super(initial) {
    // 토큰 갱신을 서버가 거부하면 ApiClient가 알려 준다 (ApiClient가 이 파일을 알지 않도록 여기서 연결한다)
    ApiClient.onSessionExpired = expireSession;
    ApiClient.onConnection = _push.connectionChanged;
  }

  /// 앱이 켜진 뒤 흐른 시간. 벽시계가 아니라 단조 시계(Stopwatch)라서 시각이 바뀌어도 간격이 틀어지지 않는다 (테스트가 바꿔 끼운다)
  final Duration Function() _uptime;
  Duration? _lastUserRefresh;

  /// 로그아웃할 때 이 기기의 알림 토큰을 얻는 함수와, 탈퇴한 뒤 지우는 함수 (테스트가 바꿔 끼운다)
  final Future<String?> Function() _pushToken;
  final Future<void> Function() _deletePushToken;

  final Stream<String> Function() _pushTokenChanges;

  /// 이 기기의 알림 토큰 등록과 재시도. 로그인, 가입, 자동 로그인에서 시작하고 로그인이 풀리면 멈춘다
  late final _push = PushRegistrar(
    token: _pushTokenForRegister,
    tokenChanges: _pushTokenChanges,
    save: (token, cancel) => FcmApi.saveToken(
      token,
      Platform.isIOS ? 'IOS' : 'ANDROID',
      cancelToken: cancel,
    ),
    uptime: _uptime,
  );

  /// 알림 토큰을 아직 등록하지 못했으면 다시 시도한다 (앱이 화면으로 돌아왔을 때)
  void retryPushRegistration() => _push.retry();

  static Future<String?> _firebaseToken() =>
      FirebaseMessaging.instance.getToken();
  static Future<void> _deleteFirebaseToken() =>
      FirebaseMessaging.instance.deleteToken();

  static Duration Function() _stopwatchUptime() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// 내 정보(조 번호 등)를 조용히 다시 받는다 (`GET /me`).
  /// 로그인 여부, 로딩, 오류 문구는 건드리지 않고 사용자 정보만 바꾼다. 바뀐 것이 없으면 아무것도 하지 않는다.
  /// 실패하면 조용히 무시하고 보이던 정보를 그대로 둔다 (네트워크 오류로 로그아웃되지 않는다. 401은 ApiClient의 토큰 갱신이 맡는다)
  Future<void> refreshUser() async {
    final before = state.user;
    if (before == null) return;
    _lastUserRefresh = _uptime();
    try {
      final response = await AuthApi.getMe();
      final fresh = UserInfo.fromJson(response['data']);
      if (!mounted) return;
      final current = state.user;
      // 그 사이 로그아웃했거나 다른 계정이 되었으면 받은 값을 쓰지 않는다
      if (current == null || current.id != fresh.id) return;
      if (current == fresh) return;
      state = state.copyWith(user: fresh);
    } catch (_) {}
  }

  /// 앱으로 돌아왔을 때의 다시 받기: 마지막으로 받은 지 [minInterval]이 지나지 않았으면 받지 않는다.
  /// 받았으면 true
  Future<bool> refreshUserIfStale({
    Duration minInterval = userRefreshMinInterval,
  }) async {
    final last = _lastUserRefresh;
    if (last != null && _uptime() - last < minInterval) return false;
    await refreshUser();
    return true;
  }

  static const sessionExpiredMessage = AuthMessages.sessionExpired;

  /// 서버가 토큰 갱신을 거부해서 세션이 끝났다. 로그인 상태를 풀면 라우터가 로그인 화면으로 보낸다.
  /// (저장된 토큰은 ApiClient가 이미 지웠다. 동시에 여러 요청이 실패해도 처음 한 번만 처리한다)
  void expireSession() {
    if (!state.isLoggedIn) return;
    _push
      ..stop()
      ..forget();
    state = const AuthState(errorMessage: sessionExpiredMessage);
  }

  // 비밀번호 변경
  Future<PasswordChangeResult> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await AuthApi.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return PasswordChangeResult.done;
    } catch (e) {
      return passwordChangeFailure(e);
    }
  }

  // 회원 탈퇴 요청. 로컬 세션 정리는 화면이 시트를 닫은 뒤 clearSessionAfterWithdrawal()로 한다.
  Future<WithdrawResult> withdraw(String password) async {
    WithdrawResult result;
    try {
      await AuthApi.withdraw(password: password);
      result = WithdrawResult.done;
    } catch (e) {
      result = withdrawFailure(e);
    }
    // 없어진 계정으로 등록을 다시 시도하지 않는다
    if (result == WithdrawResult.done) _push.stop();
    return result;
  }

  // 탈퇴가 서버에서 끝난 뒤 이 기기의 로그인 정보를 정리한다.
  Future<void> clearSessionAfterWithdrawal() async {
    _push.stop();
    try {
      await _limitOnAndroid(_deletePushToken());
    } catch (_) {}
    _push.forget();
    await TokenStorage.deleteAll();
    state = const AuthState();
  }

  Future<void>? _checking;
  int _checkRun = 0;

  /// 저장된 로그인 정보를 서버에서 확인한다 (앱을 켤 때와 시작 화면의 다시 시도). 확인하는 중에 또 부르면 함께 기다린다.
  /// 로그인 정보가 없거나 서버가 거절하면(401) 로그인 화면으로, 연결이 안 되거나 서버 오류면 지우지 않고 시작 화면에 머문다.
  /// 부르는 즉시 [AuthState.startup]이 바뀌므로 첫 화면을 그리기 전에 부르면 로그인 화면이 잠깐 보이지 않는다
  Future<void> checkToken() {
    if (state.isLoggedIn) return Future.value();
    return _checking ??= _checkToken(
      ++_checkRun,
    ).whenComplete(() => _checking = null);
  }

  Future<void> _checkToken(int run) async {
    state = state.startup.failed
        ? state.copyWith(startupRetrying: true)
        : const AuthState(startup: StartupCheck.checking);
    // 확인하는 사이에 로그아웃했으면 늦게 온 답은 버린다
    bool stale() => !mounted || run != _checkRun;

    try {
      if (await TokenStorage.getAccessToken() == null) {
        if (!stale()) state = const AuthState();
        return;
      }
    } catch (_) {
      // 기기의 보관함을 읽지 못하면 저장된 로그인을 쓸 수 없다
      if (!stale()) state = const AuthState();
      return;
    }
    try {
      final response = await AuthApi.getMe();
      final user = UserInfo.fromJson(response['data']);
      if (stale()) return;
      state = AuthState(user: user);
      _lastUserRefresh = _uptime();
      unawaited(_push.start());
    } catch (e) {
      if (stale()) return;
      final failure = StartupCheck.ofFailure(e);
      if (failure == StartupCheck.done) {
        await TokenStorage.deleteAll();
        if (stale()) return;
        state = const AuthState(errorMessage: sessionExpiredMessage);
      } else {
        state = AuthState(startup: failure);
      }
    }
  }

  /// 시작 화면에서의 로그아웃. 서버에 닿지 않아도 되도록 **이 기기의 로그인 정보부터 지우고** 로그인 화면으로 보낸다.
  /// 서버의 로그인과 알림 토큰은 할 수 있으면 지운다
  Future<void> logoutFromStartup() async {
    _checkRun++;
    _checking = null;
    String? accessToken;
    try {
      accessToken = await TokenStorage.getAccessToken();
    } catch (_) {}
    await TokenStorage.deleteAll();
    if (!mounted) return;
    state = const AuthState();
    if (accessToken != null) unawaited(_forgetOnServer(accessToken));
  }

  Future<void> _forgetOnServer(String accessToken) async {
    final options = ApiClient.withToken(accessToken);
    try {
      final token = await _pushToken().timeout(pushTokenTimeout);
      if (token != null && token.isNotEmpty) {
        await FcmApi.deleteToken(token, options: options);
      }
    } catch (_) {}
    try {
      await AuthApi.logout(options: options);
    } catch (_) {}
  }

  // 회원가입
  Future<void> signup(String code, String studentNo, String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await AuthApi.signup(
        code: code,
        studentNo: studentNo,
        password: password,
      );

      final auth = AuthResponse.fromJson(response);

      await TokenStorage.saveAccessToken(auth.accessToken);
      await TokenStorage.saveRefreshToken(auth.refreshToken);

      state = state.copyWith(user: auth.user, isLoading: false);
      await _push.start();
    } on DioException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _signupErrorMessage(e),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: AuthMessages.signupRejected,
      );
    }
  }

  // 가입 실패 문구. 서버가 준 문구는 쓰지 않고 연결 상태와 상태 코드만 본다
  static String _signupErrorMessage(DioException e) {
    final response = e.response;
    if (response == null) {
      return switch (ErrorMessages.of(e)) {
        ErrorMessages.offline => AuthMessages.signupOffline,
        ErrorMessages.timeout => AuthMessages.signupTimeout,
        _ => AuthMessages.signupRejected,
      };
    }
    if (ErrorMessages.isConcurrent(e)) return ErrorMessages.concurrent;
    final status = response.statusCode ?? 0;
    if (status == 429) return AuthMessages.signupTooMany;
    if (status >= 500) return AuthMessages.signupServer;
    return AuthMessages.signupRejected;
  }

  // 로그인
  Future<void> login(String studentNo, String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await AuthApi.login(
        studentNo: studentNo,
        password: password,
      );

      final auth = AuthResponse.fromJson(response);

      await TokenStorage.saveAccessToken(auth.accessToken);
      await TokenStorage.saveRefreshToken(auth.refreshToken);

      state = state.copyWith(user: auth.user, isLoading: false);
      await _push.start(); // 실패해도 내부에서 처리되어 로그인은 유지됨
    } on DioException catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _loginErrorMessage(e),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: AuthMessages.loginUnknown,
      );
    }
  }

  // 로그인 실패 문구. 서버가 준 문구는 쓰지 않고 연결 상태와 상태 코드만 본다.
  // 400, 401, 403 등 서버가 거절한 경우는 모두 같은 문구라서 계정이 있는지, 어떤 상태인지를 드러내지 않는다
  static String _loginErrorMessage(DioException e) {
    final response = e.response;
    if (response == null) {
      return switch (ErrorMessages.of(e)) {
        ErrorMessages.offline => AuthMessages.loginOffline,
        ErrorMessages.timeout => AuthMessages.loginTimeout,
        _ => AuthMessages.loginUnknown,
      };
    }
    if (ErrorMessages.isConcurrent(e)) return ErrorMessages.concurrent;
    final status = response.statusCode ?? 0;
    if (status == 429) return AuthMessages.loginTooMany;
    if (status >= 500) return AuthMessages.loginServer;
    return AuthMessages.loginRejected;
  }

  /// 로그아웃과 탈퇴가 알림 토큰을 기다리는 가장 긴 시간 (Android)
  static const pushTokenTimeout = Duration(seconds: 5);

  /// Android에서는 Google Play 서비스가 없거나 응답하지 않으면 알림 토큰 요청이 끝나지 않을 수 있다.
  /// 그래도 로그아웃과 탈퇴는 끝나야 하므로 기다리는 시간을 제한한다. iPhone은 그대로 기다린다
  Future<T> _limitOnAndroid<T>(Future<T> request) =>
      defaultTargetPlatform == TargetPlatform.android
      ? request.timeout(pushTokenTimeout)
      : request;

  Future<void>? _logout;

  /// 로그아웃. 처리 중에 또 부르면 새로 요청하지 않고 진행 중인 것을 함께 기다린다
  Future<void> logout() =>
      _logout ??= _doLogout().whenComplete(() => _logout = null);

  Future<void> _doLogout() async {
    state = state.copyWith(loggingOut: true);
    _push.stop(); // 로그아웃하는 동안이나 그 뒤에 다시 등록되지 않도록 먼저 멈춘다
    try {
      // FCM 삭제가 실패해도 서버 로그아웃(refresh token 폐기)은 반드시 진행
      try {
        // 등록할 때 쓴 토큰을 알면 그것을 지운다 (알림 서비스가 응답하지 않아도 서버에 토큰이 남지 않는다)
        final token = _push.sentToken ?? await _limitOnAndroid(_pushToken());
        // 토큰을 모르면 보내지 않는다: 토큰 없이 보내면 이 계정의 다른 기기 알림까지 끊긴다
        if (token != null && token.isNotEmpty) await FcmApi.deleteToken(token);
      } catch (_) {}
      await AuthApi.logout();
    } finally {
      _push.forget();
      await TokenStorage.deleteAll();
      state = const AuthState();
    }
  }

  /// 등록할 토큰. iPhone은 애플의 토큰(APNs)이 먼저 와야 해서 잠시 기다린다
  Future<String?> _pushTokenForRegister() async {
    if (Platform.isIOS) {
      final fcm = FirebaseMessaging.instance;
      for (var i = 0; i < 10; i++) {
        if (await fcm.getAPNSToken() != null) break;
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    return _pushToken();
  }

  @override
  void dispose() {
    _push.stop();
    if (ApiClient.onConnection == _push.connectionChanged) {
      ApiClient.onConnection = null;
    }
    if (ApiClient.onSessionExpired == expireSession) {
      ApiClient.onSessionExpired = null;
    }
    super.dispose();
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier();
});
