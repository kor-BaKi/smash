import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/theme/app_theme.dart';
import '../../features/dues_admin/dues_admin_remote.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/availability/availability_remote.dart';
import '../../features/home/page/admin_menu_page.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/page/home_tab_view.dart';
import '../../features/home/page/schedule_tab.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/model/participation_model.dart';
import '../../features/home/provider/calendar_events_provider.dart';
import '../../features/home/provider/participation_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import 'fake_dues_admin.dart';
import 'fake_semester_admin.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'fake_availability.dart';
import 'fake_schedule.dart';
import 'screen_entry.dart';

/// 갤러리에서 처음 선택할 탭 (상태마다 다르게 덮어쓴다)
final _initialTabProvider = Provider<HomeTab>((ref) => HomeTab.home);

/// 일정 탭에서 처음 보일 것 (달력 또는 투표)
final _initialViewProvider = Provider<ScheduleView>(
  (ref) => ScheduleView.calendar,
);

/// 운영 탭에 보일 묶음 (상태마다 다르게 덮어쓴다). 기본은 실제 운영 메뉴와 같은 묶음이다
final _adminSectionsProvider = Provider<List<AdminMenuSection>>(
  (ref) => _stubAdminSections,
);

/// 옛 화면(어두운 화면, 자기 Scaffold와 AppBar)을 흉내 낸 임시 화면.
/// 홈 셸 안에서 옛 화면이 어떻게 보이는지 확인하려는 것이고, 화면이 새 디자인으로 바뀌면(S3b~S8) 필요 없어진다.
class _OldStylePage extends StatelessWidget {
  const _OldStylePage(this.title, {this.withAppBar = true, this.actions});

  final String title;

  /// 옛 투표 화면처럼 자기 앱바(제목, 임원의 + 버튼)를 가진 모양인지. 옛 달력 화면은 앱바가 없고 머리글만 있다
  final bool withAppBar;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: withAppBar ? AppBar(title: Text(title), actions: actions) : null,
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (!withAppBar)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: AppColors.white,
                ),
              ),
            ),
          for (var i = 1; i <= 8; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '$title 옛 화면 카드 $i',
                style: const TextStyle(color: AppColors.white),
              ),
            ),
        ],
      ),
    );
  }
}

/// 내 정보 탭 안쪽 흉내: 눌러서 역할(운영진/부원)을 바꿔 탭이 4개에서 3개로(또는 반대로) 바뀌는 것을 볼 수 있다
class _RoleSwitchPage extends ConsumerWidget {
  const _RoleSwitchPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    final isAdmin = user?.isAdmin ?? false;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            final auth = ref.read(authProvider.notifier) as FakeAuthNotifier;
            auth.setUser(
              isAdmin ? FakeAuthNotifier.fakeUser : FakeAuthNotifier.fakeAdmin,
            );
          },
          child: Text(isAdmin ? '부원으로 바꾸기' : '운영진으로 바꾸기'),
        ),
      ),
    );
  }
}

/// 실제 운영 메뉴와 같은 구역, 같은 항목, 같은 순서이고 누르면 임시 화면이 열린다 (서버 없이 보려는 것)
final List<AdminMenuSection> _stubAdminSections = [
  for (final section in adminMenuSections)
    AdminMenuSection(
      title: section.title,
      items: [
        for (final item in section.items)
          AdminMenuItem(
            icon: item.icon,
            label: item.label,
            description: item.description,
            builder: (_) => _OldStylePage(item.label),
          ),
      ],
    ),
];

Widget _galleryTab(BuildContext context, HomeTab tab, UserInfo user) {
  return switch (tab) {
    HomeTab.home => const HomeTabView(),
    HomeTab.schedule => ScheduleTab(
      initialView: ProviderScope.containerOf(
        context,
      ).read(_initialViewProvider),
    ),
    HomeTab.admin => AdminMenuPage(
      customSections: ProviderScope.containerOf(
        context,
      ).read(_adminSectionsProvider),
    ),
    HomeTab.profile => const SmashLargeTitlePage.collapsing(
      title: '내 정보',
      child: _RoleSwitchPage(),
    ),
  };
}

List<Override> _overrides(
  UserInfo user,
  HomeTab tab, {
  ScheduleView view = ScheduleView.calendar,
  List<AdminMenuSection>? adminSections,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: user)),
  ),
  // 임원의 홈이 다음 회비 기간 카드를 위해 받는 회차: 서버 없이 가짜(회차 없음)로 바꾼다
  duesAdminRemoteProvider.overrideWithValue(
    FakeDuesAdminRemote(rounds: const []),
  ),
  semesterAdminRemoteProvider.overrideWithValue(FakeSemesterAdminRemote()),
  // 조가 없는 부원의 안내 카드가 가능 요일을 받는다: 서버 없이 "안 냄"으로 뜨도록 가짜로 바꾼다
  availabilityRemoteProvider.overrideWithValue(FakeAvailabilityRemote()),
  _initialTabProvider.overrideWithValue(tab),
  _initialViewProvider.overrideWithValue(view),
  if (adminSections != null)
    _adminSectionsProvider.overrideWithValue(adminSections),
  // 홈 탭은 실제 홈 화면이다: 서버 없이 뜨도록 활동, 투표, 호차를 가짜로 바꾼다 (오늘 활동 없음)
  activityProvider.overrideWith((ref) => FakeActivityNotifier()),
  pollProvider.overrideWith((ref) => FakePollNotifier()),
  // 일정 탭의 달력은 실제 화면이다: 서버 없이 뜨도록 참여 기록과 행사를 가짜로 바꾼다 (기록 없음)
  participationProvider.overrideWith(
    (ref) => FakeParticipationNotifier(
      monthBuilder: (_) => const ParticipationMonth(items: [], summary: null),
    ),
  ),
  calendarEventsProvider.overrideWith(
    (ref) => FakeCalendarEventsNotifier(monthBuilder: (_) => const []),
  ),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(),
  ),
];

final homeShellScreenEntry = ScreenEntry(
  name: '홈 셸 (S3a-1b)',
  description:
      '하단 탭(부원은 홈, 일정, 내 정보 / 운영진은 홈, 일정, 운영, 내 정보). 탭마다 큰 제목이 있고 올리면 작은 상단 바가 된다. 홈 탭은 실제 홈 화면(활동 없는 날), 일정 탭은 달력 | 투표 전환이고 일정 탭 안쪽(달력, 투표)도 실제 화면이다 (달력은 기록 없는 달). 내 정보 탭 안쪽만 임시 화면이다',
  path: '/home',
  // 실제 앱처럼 앱 전체 테마는 옛 어두운 테마다
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => HomePage(
        initialTab: ref.watch(_initialTabProvider),
        tabBuilder: _galleryTab,
      ),
    ),
  ),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '부원 홈 탭 (탭 3개, 조 미배정 안내, 활동 없음)',
      overrides: _overrides(FakeAuthNotifier.fakeUser, HomeTab.home),
    ),
    ScreenState(
      '부원 일정 탭: 달력',
      overrides: _overrides(FakeAuthNotifier.fakeUser, HomeTab.schedule),
    ),
    ScreenState(
      '부원 일정 탭: 투표',
      overrides: _overrides(
        FakeAuthNotifier.fakeUser,
        HomeTab.schedule,
        view: ScheduleView.polls,
      ),
    ),
    ScreenState(
      '임원 홈 탭 (탭 4개)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin, HomeTab.home),
    ),
    ScreenState(
      '임원 운영 탭 (13개 항목)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin, HomeTab.admin),
    ),
    ScreenState(
      '내 정보 탭 (옛 설정 화면 흉내)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin, HomeTab.profile),
    ),
    ScreenState(
      '직접 눌러 보기 (내 정보 탭에서 역할 바꾸기)',
      hint:
          '운영 탭을 선택한 채로 내 정보 탭을 눌러 "부원으로 바꾸기"를 누르면 탭이 4개에서 3개로 바뀌고 내 정보 탭이 그대로 선택되어 있는지, 일정 탭에서 달력 | 투표를 눌러 보세요',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin, HomeTab.admin),
    ),
  ],
);

/// 운영 탭 갤러리용 묶음: 이름과 설명만 다르고 누르면 임시 화면이 열린다
AdminMenuSection _section(
  String title,
  List<(IconData, String, String)> items,
) => AdminMenuSection(
  title: title,
  items: [
    for (final (icon, label, description) in items)
      AdminMenuItem(
        icon: icon,
        label: label,
        description: description,
        builder: (_) => _OldStylePage(label),
      ),
  ],
);

/// 운영 탭 (D5): 묶음마다 구역 제목과 타일. 폭과 글자 크기는 갤러리의 조건 바꾸기로 본다
/// (폭 360 이상이고 글자 1.3배 미만이면 2열, 아니면 1열). 대기 건수 배지는 앱이 미리 불러오는 데이터가 없어서 만들지 않았다.
final adminTabScreenEntry = ScreenEntry(
  name: '운영 탭 (D5)',
  description:
      '운영진의 운영 탭. 쓰는 때에 따른 3구역(자주 쓰는 것 / 모집과 가입 / 학기마다 한 번)의 구역 제목과 타일(아이콘, 이름, 한 줄 설명). 2열 격자에서 남는 타일은 가로 타일이고, 글자가 크거나 폭이 좁으면 1열이다. 눌러서 옛 화면(임시 화면)이 열린다',
  path: '/home',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => HomePage(
        initialTab: ref.watch(_initialTabProvider),
        tabBuilder: _galleryTab,
      ),
    ),
  ),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '기본 (구역 3개, 항목 13개)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin, HomeTab.admin),
    ),
    ScreenState(
      '묶음마다 타일 1, 2, 3, 4개 (남는 타일은 가로 타일)',
      overrides: _overrides(
        FakeAuthNotifier.fakeAdmin,
        HomeTab.admin,
        adminSections: [
          _section('타일 1개', [
            (Icons.event_note_outlined, '하나뿐인 기능', '혼자 한 줄을 써요'),
          ]),
          _section('타일 2개', [
            (Icons.fact_check_outlined, '첫째 기능', '왼쪽에 놓여요'),
            (Icons.groups_outlined, '둘째 기능', '오른쪽에 놓여요'),
          ]),
          _section('타일 3개', [
            (Icons.assignment_outlined, '첫째 기능', '왼쪽 위에 놓여요'),
            (Icons.key_outlined, '둘째 기능', '오른쪽 위에 놓여요'),
            (Icons.wallet_outlined, '셋째 기능', '아래 한 줄을 다 써요'),
          ]),
          _section('타일 4개', [
            (Icons.date_range_outlined, '첫째 기능', '왼쪽 위'),
            (Icons.sports_tennis_outlined, '둘째 기능', '오른쪽 위'),
            (Icons.manage_accounts_outlined, '셋째 기능', '왼쪽 아래'),
            (Icons.edit_note_outlined, '넷째 기능', '오른쪽 아래'),
          ]),
        ],
      ),
    ),
    ScreenState(
      '묶음 하나에 타일 5개 (마지막 줄이 홀수)',
      overrides: _overrides(
        FakeAuthNotifier.fakeAdmin,
        HomeTab.admin,
        adminSections: [
          _section('타일 5개', [
            (Icons.event_note_outlined, '첫째 기능', '둘씩 놓여요'),
            (Icons.fact_check_outlined, '둘째 기능', '둘씩 놓여요'),
            (Icons.manage_accounts_outlined, '셋째 기능', '둘씩 놓여요'),
            (Icons.groups_outlined, '넷째 기능', '둘씩 놓여요'),
            (Icons.wallet_outlined, '다섯째 기능', '마지막은 한 줄을 써요'),
          ]),
        ],
      ),
    ),
    ScreenState(
      '긴 이름과 긴 설명 (큰 글자에서 줄바꿈)',
      overrides: _overrides(
        FakeAuthNotifier.fakeAdmin,
        HomeTab.admin,
        adminSections: [
          _section('이름이 아주 긴 기능이 있는 묶음의 이름도 길어요', [
            (
              Icons.event_note_outlined,
              '날짜별 활동과 사진을 한꺼번에 관리하는 기능',
              '날짜를 골라 활동을 바꾸고 사진을 올리고 지울 수 있어요',
            ),
            (
              Icons.fact_check_outlined,
              '아주아주긴이름의기능입니다',
              '띄어쓰기없이아주길게이어지는설명도줄바꿈돼요',
            ),
            (Icons.wallet_outlined, '짧은 기능', '짧아요'),
          ]),
        ],
      ),
    ),
  ],
);
