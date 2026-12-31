import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/page/startup_page.dart';
import '../../features/auth/startup_check.dart';
import '../../features/home/provider/auth_provider.dart';
import 'fake_auth.dart';
import 'screen_entry.dart';

List<Override> _at(StartupCheck startup, {bool retrying = false}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(
      initial: AuthState(startup: startup, startupRetrying: retrying),
    ),
  ),
];

final startupScreenEntry = ScreenEntry(
  name: '시작 화면 (S20)',
  description: '앱을 켤 때 로그인을 확인하는 화면. 끝나면 앱의 redirect가 홈이나 로그인 화면으로 보낸다',
  path: '/start',
  builder: (_) => const StartupPage(),
  stubPaths: const ['/login', '/home'],
  states: [
    ScreenState(
      '확인하는 중 (0.5초 뒤 표시, 불러오는 중)',
      overrides: _at(StartupCheck.checking),
    ),
    ScreenState('연결 끊김', overrides: _at(StartupCheck.offline)),
    ScreenState('서버 오류', overrides: _at(StartupCheck.server)),
    ScreenState(
      '다시 시도하는 중 (불러오는 중)',
      overrides: _at(StartupCheck.server, retrying: true),
    ),
  ],
);
