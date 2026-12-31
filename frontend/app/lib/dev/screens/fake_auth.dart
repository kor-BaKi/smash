import '../../features/auth/model/auth_model.dart';
import '../../features/auth/password_change.dart';
import '../../features/auth/withdraw_result.dart';
import '../../features/home/provider/auth_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 인증 상태. 서버, 토큰 저장소, Firebase를 건드리지 않는다.
///
/// - 시작 상태는 [initial]이다
/// - `login`, `signup`이 불리면 인자를 [loginCalls], [signupCalls]에 쌓고 요청 중 상태로 바꾼 뒤 [onLogin], [onSignup]에 맡긴다.
///   [onLogin]이 없으면 요청 중 상태로 계속 남는다 (제출 중 화면을 보여 줄 때)
class FakeAuthNotifier extends AuthNotifier {
  FakeAuthNotifier({
    AuthState initial = const AuthState(),
    this.onLogin,
    this.onSignup,
  }) {
    state = initial;
  }

  final List<(String studentNo, String password)> loginCalls = [];

  Future<void> Function(
    FakeAuthNotifier self,
    String studentNo,
    String password,
  )?
  onLogin;

  final List<(String code, String studentNo, String password)> signupCalls = [];

  /// `signup`이 불렸을 때 할 일. 없으면 요청 중 상태로 계속 남는다
  Future<void> Function(
    FakeAuthNotifier self,
    String code,
    String studentNo,
    String password,
  )?
  onSignup;

  @override
  Future<void> login(String studentNo, String password) async {
    loginCalls.add((studentNo, password));
    // 실제 AuthNotifier처럼 이전 오류 문구는 그대로 둔다 (copyWith는 null로 지우지 못한다)
    state = state.copyWith(isLoading: true);
    await onLogin?.call(this, studentNo, password);
  }

  @override
  Future<void> signup(String code, String studentNo, String password) async {
    signupCalls.add((code, studentNo, password));
    // 실제 AuthNotifier처럼 이전 오류 문구는 그대로 둔다 (copyWith는 null로 지우지 못한다)
    state = state.copyWith(isLoading: true);
    await onSignup?.call(this, code, studentNo, password);
  }

  /// 비밀번호 변경 호출 기록과, 결과를 정하는 방법 (없으면 성공)
  final List<({String current, String next})> changePasswordCalls = [];
  Future<PasswordChangeResult> Function()? onChangePassword;

  @override
  Future<PasswordChangeResult> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    changePasswordCalls.add((current: currentPassword, next: newPassword));
    return await onChangePassword?.call() ?? PasswordChangeResult.done;
  }

  /// 탈퇴 호출 기록과, 결과(성공 null, 실패는 보여 줄 문구)를 정하는 방법 (없으면 성공)
  final List<String> withdrawCalls = [];
  Future<WithdrawResult> Function(String password)? onWithdraw;

  @override
  Future<WithdrawResult> withdraw(String password) async {
    withdrawCalls.add(password);
    return await onWithdraw?.call(password) ?? WithdrawResult.done;
  }

  /// 탈퇴가 끝난 뒤 기기의 로그인 정보를 정리한 횟수 (실제처럼 로그인 정보가 사라진다)
  int clearSessionCalls = 0;

  @override
  Future<void> clearSessionAfterWithdrawal() async {
    clearSessionCalls++;
    state = const AuthState();
  }

  /// 시작 화면의 다시 확인. [onCheckToken]이 상태를 바꾼다 (진짜처럼 서버를 부르지 않는다)
  void Function()? onCheckToken;
  int checkTokenCalls = 0;

  @override
  Future<void> checkToken() async {
    checkTokenCalls++;
    onCheckToken?.call();
  }

  int logoutFromStartupCalls = 0;

  @override
  Future<void> logoutFromStartup() async {
    logoutFromStartupCalls++;
    state = const AuthState();
  }

  /// 로그아웃하는 중인 상태로 둔다
  void showLoggingOut() => state = state.copyWith(loggingOut: true);

  /// 로그아웃 횟수 (실제처럼 로그인 정보가 사라진다)
  int logoutCalls = 0;

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AuthState();
  }

  /// 내 정보 다시 받기: 호출 횟수와, 서버가 돌려줄 새 사용자 정보 ([nextUser]가 있으면 호출 때 적용한다)
  int refreshUserCalls = 0;
  int refreshIfStaleCalls = 0;
  UserInfo? nextUser;

  /// false이면 앱 복귀 때의 다시 받기가 최소 간격 안이라 건너뛴 것으로 본다
  bool staleRuns = true;

  @override
  Future<void> refreshUser() async {
    refreshUserCalls++;
    final next = nextUser;
    if (next != null && state.user != next) {
      state = state.copyWith(user: next);
    }
  }

  @override
  Future<bool> refreshUserIfStale({
    Duration minInterval = userRefreshMinInterval,
  }) async {
    refreshIfStaleCalls++;
    if (!staleRuns) return false;
    await refreshUser();
    return true;
  }

  /// 로그인한 사용자를 바꾼다 (역할이 바뀌는 경우를 보여 줄 때)
  void setUser(UserInfo user) => state = AuthState(user: user);

  /// 로그인 실패: 요청이 끝나고 [message]가 남는다
  void fail(String message) => state = AuthState(errorMessage: message);

  /// 로그인 성공
  void succeed() => state = AuthState(user: fakeUser);

  /// 임원(ADMIN) 계정
  static final fakeAdmin = UserInfo(
    id: 2,
    name: '임원',
    role: 'ADMIN',
    studentNo: '1',
  );

  static final fakeUser = UserInfo(
    id: 1,
    name: '테스트',
    role: 'MEMBER',
    studentNo: '3',
  );
}
