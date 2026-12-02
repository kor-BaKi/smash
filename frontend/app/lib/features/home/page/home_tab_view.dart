import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/error/error_messages.dart';
import '../model/activity_model.dart';
import '../provider/activity_provider.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import '../widget/home_activity_card.dart';
import 'activity_detail_dialog.dart';
import 'carryover_dialog.dart';
import 'home_legacy_parts.dart';
import 'home_need_group_notice.dart';

/// 홈 탭 내용 (S3b-1): 머리말, 오늘 활동 카드, 진행 중인 투표.
///
/// - 머리말은 날짜와 인사다 (예전의 이름 첫 글자 상자는 없앴다: 아무 동작이 없었고 내 정보 탭과 겹친다)
/// - 조가 없으면 맨 위에 안내 카드가 붙는다 (활동은 그대로 이어서 보인다)
/// - 내 조 활동이 항상 맨 위이고, 다른 조 활동은 접혀 있다 (내 조 활동이 없으면 펼쳐서 보인다)
/// - **마감은 서버 값(voteClosed)과 VOTE_CLOSED 오류로만 바뀐다**. 앱 시계로 판단하지 않으므로, 앱이 다시 열릴 때(복귀)와
///   당겨서 새로고침할 때 서버 값을 다시 받아 맞춘다
/// - 투표 카드는 아직 옛 디자인이다 (S3b-3에서 교체)
class HomeTabView extends ConsumerStatefulWidget {
  const HomeTabView({super.key, this.clock = DateTime.now});

  /// 머리말의 오늘 날짜 (테스트에서 고정한다. 마감 판단에는 쓰지 않는다)
  final DateTime Function() clock;

  @override
  ConsumerState<HomeTabView> createState() => _HomeTabViewState();
}

class _HomeTabViewState extends ConsumerState<HomeTabView>
    with WidgetsBindingObserver {
  bool _showOthers = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      ref.read(activityProvider.notifier).loadTodayActivities();
      ref.read(pollProvider.notifier).loadPolls();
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
    }
  }

  Future<void> _respond(
    TodayActivity activity,
    SmashParticipationAction action,
  ) async {
    // 이월은 날짜를 고르는 대화상자를 연다 (Future를 기다리지 않는다: 닫힐 때까지 버튼이 잠기지 않게)
    if (action == SmashParticipationAction.carryover) {
      showDialog<void>(
        context: context,
        builder: (_) => CarryoverDialog(
          activityId: activity.activityId,
          onCompleted: () => _askTravel(activity.activityId),
        ),
      );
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
    showLegacyTravelTypeDialog(context, ref, activityId);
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
      onShowParticipants: () => showDialog<void>(
        context: context,
        builder: (_) => ActivityDetailDialog(activityId: activity.activityId),
      ),
      transport: responded
          ? LegacyIsland(
              child: LegacyTransportGroup(activityId: activity.activityId),
            )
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

    final mine = [
      for (final a in state.activities)
        if (a.isMyGroup) a,
    ];
    final others = [
      for (final a in state.activities)
        if (!a.isMyGroup) a,
    ];
    final othersOpen = mine.isEmpty || _showOthers;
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
      padding: SmashLargeTitle.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmashLabel(
            homeDateLabel(widget.clock()),
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.xs),
          Semantics(
            header: true,
            child: SmashLabel(
              '안녕하세요, ${user?.name ?? ''} 님',
              style: SmashText.display,
            ),
          ),
        ],
      ),
    );

    Widget list(Widget header) => RefreshIndicator(
      onRefresh: notifier.loadTodayActivities,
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
            padded(NeedGroupNotice(isAdmin: user.isAdmin)),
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
            padded(
              const SmashPanel(
                variant: SmashPanelVariant.tinted,
                child: SmashStateMessage(
                  icon: Icons.event_available_outlined,
                  title: '오늘은 활동이 없어요',
                  message: '일정 탭에서 다음 활동을 확인해 보세요.',
                ),
              ),
            )
          else ...[
            for (final a in mine)
              padded(_card(a, state.busyActivityIds.contains(a.activityId))),
            if (others.isNotEmpty) ...[
              if (mine.isNotEmpty)
                padded(
                  SmashPanel(
                    padding: EdgeInsets.zero,
                    child: SmashListRow(
                      title: '다른 조 활동 ${others.length}개',
                      subtitle: othersOpen ? '접기' : '펼쳐서 이월이나 타조참으로 응답할 수 있어요',
                      showDivider: false,
                      trailing: Icon(
                        othersOpen ? Icons.expand_less : Icons.expand_more,
                        color: SmashColors.textSecondary,
                      ),
                      onTap: () => setState(() => _showOthers = !_showOthers),
                    ),
                  ),
                ),
              if (othersOpen)
                for (final a in others)
                  padded(
                    _card(a, state.busyActivityIds.contains(a.activityId)),
                  ),
            ],
          ],
          const LegacyPollSection(),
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
