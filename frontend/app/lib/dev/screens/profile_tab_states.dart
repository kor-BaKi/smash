import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/smash_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/auth/password_change.dart';
import '../../features/auth/withdraw_result.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/page/profile_sheets.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/profile_data_source.dart';
import '../../features/home/provider/transport_provider.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'fake_profile.dart';
import 'screen_entry.dart';

/// 화면이 뜨자마자 열 시트 (갤러리 상태가 시트 모습을 보이려는 것이다)
enum _OpenDialog {
  none,
  changePassword,
  changePasswordMismatch,
  changePasswordRule,
  changePasswordWrong,
  changePasswordOffline,
  changePasswordSubmitting,
  licenses,
  withdraw,
  withdrawError,
  withdrawLastAdmin,
}

final _openDialogProvider = Provider<_OpenDialog>((ref) => _OpenDialog.none);

/// 화면이 뜬 뒤 첫 프레임에 상태가 정한 시트를 연다
class _Opener extends ConsumerStatefulWidget {
  const _Opener({required this.child});

  final Widget child;

  @override
  ConsumerState<_Opener> createState() => _OpenerState();
}

class _OpenerState extends ConsumerState<_Opener> {
  static Future<PasswordChangeResult> _done(ChangePasswordInput _) async =>
      PasswordChangeResult.done;

  static Future<WithdrawResult> _withdrawn(String _) async =>
      WithdrawResult.done;

  /// 규칙에 맞게 입력하고 "변경"을 누른 모습. 결과는 [result]가 정한다
  Future<void> _submitted(Future<PasswordChangeResult> Function() result) =>
      showChangePasswordSheet(
        context,
        onSubmit: (_) => result(),
        prefill: const ChangePasswordInput(
          current: 'old-password',
          next: 'new-password1!',
          confirm: 'new-password1!',
        ),
        submitOnOpen: true,
      );

  @override
  void initState() {
    super.initState();
    final which = ref.read(_openDialogProvider);
    if (which == _OpenDialog.none) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      switch (which) {
        case _OpenDialog.changePassword:
          await showChangePasswordSheet(context, onSubmit: _done);
        case _OpenDialog.changePasswordMismatch:
          await showChangePasswordSheet(
            context,
            onSubmit: _done,
            prefill: const ChangePasswordInput(
              current: 'old-password',
              next: 'new-password1!',
              confirm: 'new-password2!',
            ),
            submitOnOpen: true,
          );
        case _OpenDialog.changePasswordRule:
          await showChangePasswordSheet(
            context,
            onSubmit: _done,
            prefill: const ChangePasswordInput(
              current: 'old-password',
              next: 'abcdefg',
              confirm: 'abcdefg',
            ),
            submitOnOpen: true,
          );
        case _OpenDialog.changePasswordWrong:
          await _submitted(() async => PasswordChangeResult.wrongPassword);
        case _OpenDialog.changePasswordOffline:
          await _submitted(() async => PasswordChangeResult.offline);
        case _OpenDialog.changePasswordSubmitting:
          await _submitted(() => Completer<PasswordChangeResult>().future);
        case _OpenDialog.licenses:
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Theme(
                data: SmashTheme.light(),
                child: const LicensePage(applicationName: 'SMASH'),
              ),
            ),
          );
        case _OpenDialog.withdraw:
          await showWithdrawSheet(context, onSubmit: _withdrawn);
        case _OpenDialog.withdrawError:
          await showWithdrawSheet(
            context,
            onSubmit: _withdrawn,
            initialFailure: WithdrawResult.wrongPassword,
          );
        case _OpenDialog.withdrawLastAdmin:
          await showWithdrawSheet(
            context,
            onSubmit: _withdrawn,
            initialFailure: WithdrawResult.lastAdmin,
          );
        case _OpenDialog.none:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

UserInfo _user({
  String name = '테스트',
  String role = 'MEMBER',
  int? groupId = 1,
  String studentNo = '20240001',
}) => UserInfo(
  id: 1,
  name: name,
  role: role,
  studentNo: studentNo,
  groupId: groupId,
);

List<Override> _overrides(
  UserInfo user, {
  FakeProfileDataSource? profile,
  _OpenDialog open = _OpenDialog.none,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: user)),
  ),
  profileDataSourceProvider.overrideWithValue(
    profile ?? FakeProfileDataSource(),
  ),
  _openDialogProvider.overrideWithValue(open),
  activityProvider.overrideWith((ref) => FakeActivityNotifier()),
  pollProvider.overrideWith((ref) => FakePollNotifier()),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(),
  ),
];

/// 내 정보 탭 (S6): 내 요약 카드, 알림 설정, 계정(비밀번호 변경, 로그아웃), 앱 정보(오픈소스 라이선스), 탈퇴, 앱 버전. 서버 없이 가짜 데이터로 뜬다.
/// 시트(비밀번호 변경, 탈퇴)는 상태가 뜨자마자 열어 둔다 (로그아웃 확인은 화면의 줄을 눌러 본다). 글자 크기와 폭, 키보드는 갤러리의 조건 바꾸기로 본다.
final profileTabScreenEntry = ScreenEntry(
  name: '내 정보 탭 (S6)',
  description:
      '내 요약 카드(이름, 학번, 임원 배지, 조 상태), 알림 설정 3개, 계정(비밀번호 변경, 로그아웃), 앱 정보(오픈소스 라이선스), 탈퇴, 앱 버전. 시트는 서버 없이 열어 둔 모습이다',
  path: '/home',
  builder: (_) => _Opener(child: const HomePage(initialTab: HomeTab.profile)),
  stubPaths: const ['/login'],
  states: [
    ScreenState('부원 (내 조 이름이 보임)', overrides: _overrides(_user())),
    ScreenState(
      '부원 (조 이름을 받는 중: 조 배정됨)',
      overrides: _overrides(
        _user(),
        profile: FakeProfileDataSource(groupsNeverLoad: true),
      ),
    ),
    ScreenState(
      '부원 (조 이름을 받지 못함: 조 배정됨)',
      overrides: _overrides(
        _user(),
        profile: FakeProfileDataSource(groupsError: true),
      ),
    ),
    ScreenState('부원 (조 미배정)', overrides: _overrides(_user(groupId: null))),
    ScreenState('임원 (조 있음)', overrides: _overrides(_user(role: 'ADMIN'))),
    ScreenState(
      '긴 이름',
      overrides: _overrides(_user(name: '아주아주긴이름을가진부원입니다정말로길어요')),
    ),
    ScreenState(
      '값이 없는 필드 (학번이 비어 있고 앱 버전을 못 읽음)',
      overrides: _overrides(_user(studentNo: '', groupId: null)),
    ),
    ScreenState(
      '알림 설정을 불러오는 중 (오래 걸림)',
      overrides: _overrides(
        _user(),
        profile: FakeProfileDataSource(neverLoads: true),
      ),
    ),
    ScreenState(
      '알림 설정 불러오기 실패 (안내와 다시 시도)',
      overrides: _overrides(
        _user(),
        profile: FakeProfileDataSource(loadError: true),
      ),
    ),
    ScreenState(
      '알림 설정 일부가 꺼져 있음',
      overrides: _overrides(
        _user(),
        profile: FakeProfileDataSource(
          settings: const NotificationSettings(poll: false, activity: false),
        ),
      ),
    ),
    ScreenState(
      '비밀번호 변경 시트 (입력 전)',
      overrides: _overrides(_user(), open: _OpenDialog.changePassword),
    ),
    ScreenState(
      '비밀번호 변경 시트 (새 비밀번호가 서로 다름: 오류 문구)',
      overrides: _overrides(_user(), open: _OpenDialog.changePasswordMismatch),
    ),
    ScreenState(
      '비밀번호 변경 시트 (새 비밀번호가 규칙에 안 맞음: 규칙 문구)',
      overrides: _overrides(_user(), open: _OpenDialog.changePasswordRule),
    ),
    ScreenState(
      '비밀번호 변경 시트 (현재 비밀번호가 틀림: 입력창 아래 문구)',
      overrides: _overrides(_user(), open: _OpenDialog.changePasswordWrong),
    ),
    ScreenState(
      '비밀번호 변경 시트 (연결 끊김: 이유와 남은 입력)',
      overrides: _overrides(_user(), open: _OpenDialog.changePasswordOffline),
    ),
    ScreenState(
      '비밀번호 변경 시트 (처리하는 중: 닫을 수 없음)',
      overrides: _overrides(
        _user(),
        open: _OpenDialog.changePasswordSubmitting,
      ),
    ),
    ScreenState(
      '오픈소스 라이선스 화면',
      overrides: _overrides(_user(), open: _OpenDialog.licenses),
    ),
    ScreenState(
      '탈퇴 확인 시트 (위험 행동, 비밀번호 입력)',
      overrides: _overrides(_user(), open: _OpenDialog.withdraw),
    ),
    ScreenState(
      '탈퇴 확인 시트 (비밀번호가 틀림: 오류 문구)',
      overrides: _overrides(_user(), open: _OpenDialog.withdrawError),
    ),
    ScreenState(
      '탈퇴 확인 시트 (마지막 임원: 이유)',
      overrides: _overrides(_user(), open: _OpenDialog.withdrawLastAdmin),
    ),
    ScreenState(
      '직접 눌러 보기 (알림 켜고 끄기, 비밀번호 변경, 로그아웃, 탈퇴)',
      hint:
          '스위치를 눌러 보고, 비밀번호 변경에서 새 비밀번호를 서로 다르게 입력해 오류를 보고, 로그아웃과 탈퇴를 눌러 확인 절차를 거쳐 보세요 (로그아웃과 탈퇴는 로그인 화면으로 돌아가요)',
      overrides: _overrides(_user()),
    ),
  ],
);
