import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../auth/model/auth_model.dart';
import '../provider/auth_provider.dart';
import 'admin_menu_page.dart';
import 'home_tab_view.dart';
import 'profile_page.dart';
import '../../push/push_state.dart';
import '../widget/home_tab_scope.dart';
import 'schedule_tab.dart';

/// 홈 하단 탭. 부원은 홈, 일정, 내 정보 3개이고 임원은 일정 다음에 "운영" 탭이 하나 더 있다 (4개, 내 정보는 항상 마지막).
/// 투표 목록은 홈 머리말의 투표 아이콘과 운영 탭의 "투표 관리"로 닿는다.
enum HomeTab {
  home('홈', Icons.home_outlined, Icons.home),
  schedule('일정', Icons.calendar_month_outlined, Icons.calendar_month),
  admin('운영', Icons.shield_outlined, Icons.shield),
  profile('내 정보', Icons.person_outline, Icons.person);

  const HomeTab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  SmashNavDestination get destination =>
      SmashNavDestination(label: label, icon: icon, selectedIcon: selectedIcon);
}

/// 역할에 따른 탭 목록: 부원 3개(홈, 일정, 내 정보), 임원 4개(홈, 일정, 운영, 내 정보)
List<HomeTab> homeTabsFor({required bool isAdmin}) => [
  HomeTab.home,
  HomeTab.schedule,
  if (isAdmin) HomeTab.admin,
  HomeTab.profile,
];

/// 탭 하나의 내용을 만든다 (기본은 [buildHomeTab])
typedef HomeTabBuilder =
    Widget Function(BuildContext context, HomeTab tab, UserInfo user);

/// 탭 안쪽 화면. 홈(활동, 투표, 호차), 일정(달력), 운영, 내 정보
Widget buildHomeTab(BuildContext context, HomeTab tab, UserInfo user) {
  return switch (tab) {
    HomeTab.home => const HomeTabView(),
    HomeTab.schedule => const ScheduleTab(),
    HomeTab.admin => const AdminMenuPage(),
    HomeTab.profile => const ProfilePage(),
  };
}

/// 로그인한 뒤의 첫 화면: 하단 탭이 있는 앱 셸.
///
/// - **일정 탭만 상태를 유지한다**: 한 번 열린 뒤에는 다른 탭으로 가도 살려 두어서 보고 있던 달, 고른 날, 스크롤
///   위치가 그대로이다 (보이지 않는 동안은 그리지도 읽히지도 않는다). 다시 보이면 서버 값으로 조용히 맞춘다 ([HomeTabScope]).
///   나머지 탭(홈, 운영, 내 정보)은 지금 탭의 내용만 만들고, 갔다 오면 처음부터 다시 불러온다
/// - 상단 앱바는 없다. 각 탭 화면이 큰 제목을 그리고, 스크롤하면 작은 상단 바로 바뀐다 (홈은 인사말이 큰 제목이다).
///   모두 첫 화면이라 뒤로 가기 화살표가 없다
/// - 선택한 탭은 종류로 기억한다. 역할이 바뀌어 탭 목록에서 사라지면(임원 → 부원) 홈으로 돌아간다
/// - 키보드가 올라오면 탭 막대를 숨긴다
/// - Android 뒤로 가기: 홈이 아닌 탭이면 홈 탭으로 가고, 홈 탭이면 앱을 나간다
class HomePage extends ConsumerStatefulWidget {
  const HomePage({
    super.key,
    this.initialTab = HomeTab.home,
    this.tabBuilder = buildHomeTab,
  });

  /// 처음에 선택된 탭 (갤러리와 테스트에서 정한다)
  final HomeTab initialTab;

  /// 탭 내용 만들기 (테스트와 갤러리에서 가짜 화면으로 바꿔 끼울 때만 넘긴다)
  final HomeTabBuilder tabBuilder;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  late HomeTab _selected = widget.initialTab;

  @override
  void initState() {
    super.initState();
    // 푸시 알림이 시킨 일: 홈 탭을 고르고, 대상을 찾지 못했다는 안내를 보인다.
    // 알림으로 앱이 시작됐을 때는 홈 셸보다 먼저 값이 정해져 있을 수 있어서 처음 값도 읽는다
    // (값을 되돌리는 일은 화면을 그리는 중에 할 수 없어서 그린 다음에 한다)
    ref.listenManual<bool>(pushShowHomeTabProvider, (previous, next) {
      if (!next) return;
      setState(() => _selected = HomeTab.home);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(pushShowHomeTabProvider.notifier).state = false;
      });
    }, fireImmediately: true);
    ref.listenManual<PushNotice?>(pushNoticeProvider, (previous, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(pushNoticeProvider.notifier).state = null;
        if (mounted) showSmashSnackBar(context, next.message);
      });
    }, fireImmediately: true);
  }

  /// 일정 탭이 한 번이라도 열렸는가 (열린 뒤에는 계속 살려 둔다)
  late bool _scheduleOpened = widget.initialTab == HomeTab.schedule;

  /// 일정 탭은 살려 두고 숨기기만 한다. 다른 탭은 지금 탭 하나만 만든다
  Widget _body(BuildContext context, UserInfo user) {
    final scheduleActive = _selected == HomeTab.schedule;
    if (scheduleActive) _scheduleOpened = true;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_scheduleOpened)
          Offstage(
            key: const ValueKey('tab-layer|schedule'),
            offstage: !scheduleActive,
            child: TickerMode(
              enabled: scheduleActive,
              child: HomeTabScope(
                active: scheduleActive,
                child: widget.tabBuilder(context, HomeTab.schedule, user),
              ),
            ),
          ),
        if (!scheduleActive)
          KeyedSubtree(
            key: ValueKey(_selected),
            child: widget.tabBuilder(context, _selected, user),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider.select((state) => state.user));
    if (user == null) {
      return const SmashScaffold(body: Center(child: SmashLabel('로그인이 필요해요')));
    }

    final tabs = homeTabsFor(isAdmin: user.isAdmin);
    // 선택한 탭이 목록에서 사라졌으면(임원 → 부원) 홈으로 돌아간다
    if (!tabs.contains(_selected)) _selected = HomeTab.home;

    // 제목은 각 탭 화면이 큰 제목으로 그린다 ([SmashLargeTitlePage]): 상태 표시줄 영역도 탭이 맡는다
    return PopScope<Object?>(
      // Android 뒤로 가기: 홈이 아닌 탭에서는 홈 탭으로 가고, 홈 탭에서는 앱을 나간다
      // (이 위에 쌓인 화면, 시트, 확인 창은 각자 먼저 닫힌다)
      canPop: _selected == HomeTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selected = HomeTab.home);
      },
      child: SmashTabShell(
        bodyOwnsTopInset: true,
        destinations: [for (final tab in tabs) tab.destination],
        selectedIndex: tabs.indexOf(_selected),
        onSelected: (index) => setState(() => _selected = tabs[index]),
        body: _body(context, user),
      ),
    );
  }
}
