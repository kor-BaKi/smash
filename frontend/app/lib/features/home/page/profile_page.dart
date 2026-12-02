import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import 'legacy_tab_frame.dart';
import 'setting_page.dart';

/// "내 정보" 탭의 내용 (임시).
///
/// 내 정보를 새로 만드는 S6 전까지는 옛 설정 화면(알림 설정, 비밀번호 변경, 로그아웃, 탈퇴)을 그대로 보여 준다.
/// 탭의 첫 화면이라 뒤로 가기 화살표가 없고, 큰 제목 "내 정보"가 위에 있다 (옛 화면 안의 같은 제목은 숨긴다).
/// 옛 화면의 목록에는 제목을 넣을 수 없어서 제목은 위에서 접힌다. S6에서 이 파일을 새 화면으로 바꾼다
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) => const SmashLargeTitlePage.collapsing(
    title: '내 정보',
    child: LegacyTabFrame(child: SettingPage(showTitle: false)),
  );
}
