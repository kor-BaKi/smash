import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/no_char_break.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/error/error_messages.dart';
import '../model/activity_model.dart';
import '../../availability/availability_provider.dart';
import '../../dues_admin/dues_admin_provider.dart';
import '../../dues_admin/dues_next_round_card.dart';
import '../../dues_member/dues_member_provider.dart';
import '../../dues_member/dues_member_section.dart';
import '../../semester_admin/semester_admin_messages.dart';
import '../../semester_admin/semester_current.dart';
import '../provider/activity_provider.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import '../provider/transport_provider.dart';
import '../activity_order.dart';
import '../widget/home_activity_card.dart';
import '../widget/home_poll_card.dart';
import '../../transport/assign_page.dart';
import 'carryover_sheet.dart';
import 'home_need_group_notice.dart';
import 'home_transport_group.dart';
import 'poll_list_page.dart';
import 'participation_sheet.dart';
import 'travel_sheet.dart';

/// 홈 탭 내용 (D4): 머리말, (조가 없으면) 조 미배정 안내, 오늘 활동 카드들, 진행 중인 투표.
///
/// - 머리말은 날짜와 인사다. 날짜 줄 오른쪽 끝의 투표 아이콘은 투표 목록(진행 중, 마감)을 연다
/// - 조가 없으면 맨 위에 안내 카드가 붙는다 (활동은 그대로 이어서 보인다)
/// - 오늘 활동은 **시간대 순으로 정렬해서 모두 보인다** (`sortTodayActivities`: 서버는 정렬 없이 준다). 접거나 줄이지 않고,
///   내 조 활동을 위로 올리지 않는다. 내 조 활동은 "내 조" 배지로 구분한다
/// - **마감은 서버 값(voteClosed)과 VOTE_CLOSED 오류로만 바뀐다**. 앱 시계로 판단하지 않으므로, 앱이 다시 열릴 때(복귀)와
///   당겨서 새로고침할 때 서버 값을 다시 받아 맞춘다
/// - 투표는 서버가 주는 열린 투표(`GET /polls?status=open`) 중 최신 2개를 카드로 보이고, 더 있으면 "더 보기"가 투표 목록으로 간다.
///   불러오는 중과 실패는 투표 구역 안에서만 보인다 (활동 카드는 영향이 없다)
class HomeTabView extends ConsumerStatefulWidget {
  const HomeTabView({super.key, this.clock = DateTime.now});

  /// 머리말의 오늘 날짜 (테스트에서 고정한다. 마감 판단에는 쓰지 않는다)
  final DateTime Function() clock;

  @override
  ConsumerState<HomeTabView> createState() => _HomeTabViewState();
}

class _HomeTabViewState extends ConsumerState<HomeTabView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      ref.read(activityProvider.notifier).loadTodayActivities();
      ref.read(pollProvider.notifier).loadOpenPolls();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 앱으로 돌아오면 서버 값으로 다시 맞춘다 (마감 시각이 지났을 수 있다). 화면은 그대로 두고 조용히 받는다
    if (state == AppLifecycleState.resumed) {
      ref.read(activityProvider.notifier).loadTodayActivities(silent: true);
      // 투표도 마감 시각이 지났을 수 있다: 열린 투표를 다시 받아 맞춘다 (조용히, 새 주기 호출은 없다)
      ref.read(pollProvider.notifier).loadOpenPolls(silent: true);
      ref.invalidate(semesterCurrentProvider);
      ref.invalidate(duesNextRoundProvider);
      // 토스에서 돌아왔을 때: 회비 카드도 서버 값으로 맞춘다
      ref.read(myDuesProvider.notifier).load(force: true);
      _refreshMeOnResume();
      _refreshTransports(force: false);
    }
  }

  /// 카드가 보여 주고 있는 호차를 조용히 다시 받는다 (보이던 호차는 그대로 두고 맞춘다). [force]가 아니면 방금 받은 것은 건너뛴다.
  /// 아직 보인 적 없는 호차는 카드가 뜰 때 받는다
  Future<void> _refreshTransports({required bool force}) => Future.wait([
    for (final a in ref.read(activityProvider).activities)
      if (a.myParticipation != null &&
          ref.exists(transportByActivityProvider(a.activityId)))
        force
            ? ref
                  .read(transportByActivityProvider(a.activityId).notifier)
                  .loadGroups(a.activityId, silent: true)
            : ref
                  .read(transportByActivityProvider(a.activityId).notifier)
                  .refreshIfStale(a.activityId),
  ]);

  /// 앱으로 돌아오면 내 정보(조 번호)를 조용히 다시 받는다. 마지막으로 받은 지 30초가 지나지 않았으면 받지 않는다.
  /// 받았고 아직 조가 없으면 가능 요일 안내 카드의 값도 다시 받는다
  Future<void> _refreshMeOnResume() async {
    final ran = await ref.read(authProvider.notifier).refreshUserIfStale();
    if (!ran || !mounted) return;
    if (ref.read(authProvider).user?.groupId == null) {
      ref.read(availabilitySummaryProvider.notifier).load(silent: true);
    }
  }

  /// 방학 안내를 서버에서 다시 받게 한다 (빈 상태가 보일 때만 실제로 받는다)
  /// 임원의 다음 회비 기간 카드도 같다 (부원의 홈에는 없으므로 부르지 않는다)
  Future<void> _refreshSemester() async {
    ref.invalidate(semesterCurrentProvider);
    ref.invalidate(duesNextRoundProvider);
  }

  /// 당겨서 새로고침: 내 정보를 다시 받고, 아직 조가 없으면 가능 요일 안내 카드의 값도 다시 받는다
  Future<void> _refreshMe() async {
    await ref.read(authProvider.notifier).refreshUser();
    if (!mounted) return;
    if (ref.read(authProvider).user?.groupId == null) {
      await ref.read(availabilitySummaryProvider.notifier).load(silent: true);
    }
  }

  Future<void> _respond(
    TodayActivity activity,
    SmashParticipationAction action,
  ) async {
    // 이월은 날짜를 고르는 시트를 연다 (Future를 기다리지 않는다: 닫힐 때까지 버튼이 잠기지 않게).
    // 이월을 확정했으면 이어서 이동 방법을 묻는다
    if (action == SmashParticipationAction.carryover) {
      showCarryoverSheet(
        context,
        activityId: activity.activityId,
        activityDate: activity.activityDate,
        groupLabel: activity.groupLabel,
      ).then((confirmed) {
        if (confirmed) _askTravel(activity.activityId);
      });
      return;
    }
    final failure = await ref
        .read(activityProvider.notifier)
        .participate(
          activityId: activity.activityId,
          type: HomeActivityCard.serverTypeFor(activity, action),
        );
    if (failure != null || !mounted) return;
    // 참여와 타조참은 이어서 이동 방법을 묻는다 (자유활동 참여와 불참은 묻지 않는다)
    final asks =
        (action == SmashParticipationAction.attend &&
            activity.activityType != 'FREE') ||
        action == SmashParticipationAction.otherGroup;
    if (asks) _askTravel(activity.activityId);
  }

  void _askTravel(int activityId) {
    if (!mounted) return;
    showTravelTypeSheet(context, activityId: activityId);
  }

  /// "참여 현황 보기": 응답 현황 시트. 임원이 "호차 배정"을 누르면 시트가 닫히고 호차 배정 화면이 열린다
  /// (돌아오면 홈이 그대로 보인다)
  Future<void> _showParticipants(TodayActivity activity) async {
    final title = _activityTitle(activity);
    final openTransport = await showParticipationSheet(
      context,
      activityId: activity.activityId,
      groupId: activity.groupId,
      title: title,
      isAdmin: ref.read(authProvider).user?.isAdmin ?? false,
    );
    if (!openTransport || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransportAssignPage(
          initialActivityId: activity.activityId,
          initialLabel: activity.groupLabel,
        ),
      ),
    );
  }

  /// "12월 10일 목 1-3시" (날짜는 서버가 준 값을 그대로 읽는다)
  String _activityTitle(TodayActivity activity) {
    final m = RegExp(
      r'^\d{4}-(\d{2})-(\d{2})',
    ).firstMatch(activity.activityDate);
    if (m == null) return activity.groupLabel;
    return '${int.parse(m.group(1)!)}월 ${int.parse(m.group(2)!)}일 ${activity.groupLabel}';
  }

  Widget _card(TodayActivity activity, bool busy) {
    final responded = activity.myParticipation != null;
    return HomeActivityCard(
      key: ValueKey(activity.activityId),
      activity: activity,
      busy: busy,
      onAction: (action) => _respond(activity, action),
      onCancel: () => ref
          .read(activityProvider.notifier)
          .cancelParticipation(activity.activityId),
      onChangeTravel: () => _askTravel(activity.activityId),
      onShowParticipants: () => _showParticipants(activity),
      canCarryover: ref.read(authProvider).user?.groupId != null,
      transport: responded
          ? HomeTransportGroup(activityId: activity.activityId)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(activityProvider);
    final user = ref.watch(authProvider.select((s) => s.user));
    final notifier = ref.read(activityProvider.notifier);

    // 응답, 취소, 이동 방법 변경이 실패하면 스낵바로 알린다 (서버와 어긋난 경우는 이미 다시 불러왔다)
    ref.listen<int>(activityProvider.select((s) => s.failureSeq), (_, _) {
      final failure = ref.read(activityProvider).failure;
      if (failure == null || !mounted) return;
      showSmashSnackBar(context, failure.message, tone: SmashSnackTone.error);
    });

    final activities = sortTodayActivities(state.activities);
    final firstLoad = !state.hasLoaded && state.loadError == null;
    final failedFirst = !state.hasLoaded && state.loadError != null;

    const side = EdgeInsets.symmetric(horizontal: SmashSpacing.md);
    Widget padded(Widget child) => Padding(
      padding: side.copyWith(bottom: SmashSpacing.md),
      child: child,
    );

    // 떠 있는 탭 막대의 높이: 마지막 내용이 막대에 가리지 않게 더한다.
    // (Theme 등으로 다시 감싸기 전의 이 화면 context에서 읽는다)
    final barInset = MediaQuery.paddingOf(context).bottom;

    // 홈은 인사말이 큰 제목이다. 스크롤해서 올라가면 위에 작은 "홈" 막대가 나타난다
    final greeting = Padding(
      padding: SmashLargeTitle.padding.copyWith(top: 0, right: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 단추(48)의 아이콘이 다른 내용의 오른쪽 끝(16)에 맞게 단추 자체는 4만 띄운다
          Padding(
            padding: const EdgeInsets.only(right: SmashSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: SmashLabel(
                    homeDateLabel(widget.clock()),
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
                // 날짜와 한 덩어리로 합쳐 읽히지 않고 단추 하나로 읽히게 한다
                Semantics(
                  container: true,
                  child: SmashIconButton(
                    icon: Icons.how_to_vote_outlined,
                    semanticLabel: '투표 전체 보기',
                    onPressed: () => openPollListFromHome(context, ref),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: SmashSpacing.md),
            child: _Greeting(name: user?.name ?? ''),
          ),
        ],
      ),
    );

    Widget list(Widget header) => RefreshIndicator(
      // 당겨서 새로고침: 활동, 열린 투표, 내 정보(조 번호), 보이는 호차를 함께 다시 받는다 (투표는 조용히: 보이던 것을 그대로 두고 맞춘다)
      onRefresh: () => Future.wait([
        notifier.loadTodayActivities(),
        _refreshSemester(),
        ref.read(myDuesProvider.notifier).load(force: true),
        ref.read(pollProvider.notifier).loadOpenPolls(silent: true),
        _refreshMe(),
        _refreshTransports(force: true),
      ]),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: SmashSpacing.lg + barInset),
        children: [
          // 머리말 아래 여백(8)에 더해 다음 내용과 16 떨어진다
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: header,
          ),
          if (user != null && user.groupId == null)
            padded(const NeedGroupNotice()),
          if (state.hasLoaded && state.loadError != null)
            SmashErrorBanner(
              error: state.loadError,
              onRetry: () => notifier.loadTodayActivities(),
            ),
          const SmashSectionHeader(title: '오늘 활동'),
          if (firstLoad)
            padded(const _ActivitySkeleton())
          else if (failedFirst)
            padded(
              SmashPanel(
                child: SmashStateMessage(
                  icon: ErrorMessages.isOffline(state.loadError)
                      ? Icons.wifi_off_outlined
                      : Icons.error_outline,
                  title: ErrorMessages.isOffline(state.loadError)
                      ? '인터넷에 연결되지 않았어요'
                      : '불러오지 못했어요',
                  message: ErrorMessages.of(state.loadError),
                  actionLabel: '다시 시도',
                  onAction: () => notifier.loadTodayActivities(),
                  liveRegion: true,
                ),
              ),
            )
          else if (state.activities.isEmpty)
            padded(const _NoActivityToday())
          else
            for (final a in activities)
              padded(_card(a, state.busyActivityIds.contains(a.activityId))),
          const HomePollSection(),
          // 임원에게만: 다음 회비 기간을 정하지 않았으면 알린다 (받지 못하면 아무것도 그리지 않는다)
          const HomeNextRoundCard(),
          // 회비 카드: 투표 구역 아래 (받은 회차가 없거나 받지 못하면 아무것도 그리지 않는다)
          const HomeDuesSection(),
        ],
      ),
    );

    return SmashLargeTitlePage.scrolling(
      title: '홈',
      header: greeting,
      builder: (context, header) => list(header),
    );
  }
}

/// 인사말. 글자를 키웠을 때 "안녕하세요,"나 이름이 한 줄보다 길어 글자 단위로 끊기면, 가장 긴 낱말이 한 줄에 들어갈 만큼만
/// 확대를 줄인다. 원래 크기(1.0배)보다 작아지지는 않는다 (이름이 아주 길면 줄바꿈으로 끝까지 보인다)
class _Greeting extends StatelessWidget {
  const _Greeting({required this.name});

  final String name;

  static const TextStyle _style = SmashText.display;

  double _fitted(BuildContext context, String text, double maxWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(_style.fontSize!) / _style.fontSize!;
    if (scale <= 1) return scale;
    final painter = TextPainter(
      text: TextSpan(text: noCharBreak(text), style: _style),
      textDirection: Directionality.of(context),
      textScaler: TextScaler.linear(scale),
    )..layout();
    final word = painter.minIntrinsicWidth;
    painter.dispose();
    if (word <= maxWidth) return scale;
    final fitted = scale * maxWidth / word * 0.995;
    return fitted < 1 ? 1 : fitted;
  }

  @override
  Widget build(BuildContext context) {
    final text = '안녕하세요, $name 님';
    return Semantics(
      header: true,
      child: LayoutBuilder(
        builder: (context, constraints) => SmashLabel(
          text,
          style: _style,
          textScaler: TextScaler.linear(
            _fitted(context, text, constraints.maxWidth),
          ),
        ),
      ),
    );
  }
}

/// 오늘 활동이 없을 때의 안내. 학기 정보를 받아서 방학이면(`inSemester`가 false) 방학 문구를 보인다.
/// 받는 중이거나 받지 못하면, 학기 중이면 지금 문구 그대로다 (학기 API가 홈을 깨뜨리지 않는다). 날짜는 서버가 준 값이다 (앱 시계를 쓰지 않는다)
class _NoActivityToday extends ConsumerWidget {
  const _NoActivityToday();

  static const normalMessage = '일정 탭에서 다음 활동을 확인해 보세요.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final semester = ref.watch(semesterCurrentProvider).valueOrNull;
    final String message;
    if (semester != null && !semester.inSemester) {
      final next = semester.next;
      message = next == null
          ? VacationMessages.nextUnknown
          : VacationMessages.nextStarts(next.start);
    } else {
      message = normalMessage;
    }
    return SmashPanel(
      variant: SmashPanelVariant.tinted,
      child: SmashStateMessage(
        icon: Icons.event_available_outlined,
        title: '오늘은 활동이 없어요',
        message: message,
      ),
    );
  }
}

/// 머리말의 날짜: "11월 26일 목요일"
String homeDateLabel(DateTime now) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return '${now.month}월 ${now.day}일 ${weekdays[now.weekday - 1]}요일';
}

/// 첫 불러오기 중 카드 자리 표시
class _ActivitySkeleton extends StatelessWidget {
  const _ActivitySkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '오늘 활동을 불러오고 있어요',
      child: const ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: SmashPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashSkeleton(width: 96, height: 24),
                SizedBox(height: SmashSpacing.sm),
                SmashSkeleton(height: 28),
                SizedBox(height: SmashSpacing.md),
                SmashSkeleton(height: 48),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
