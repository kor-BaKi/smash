import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import 'poll_create_page.dart';
import 'poll_detail_page.dart';
import 'poll_widgets.dart';

/// 투표 목록 화면. 홈 머리말의 투표 아이콘, 홈의 "더 보기", 운영 탭의 "투표 관리"가 연다. 내용은 [PollListView]이다.
class PollListPage extends StatelessWidget {
  const PollListPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '투표',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: const PollListView(),
      ),
    );
  }
}

/// 홈에서 투표 목록을 열고, 돌아오면 홈의 "진행 중인 투표"를 서버 값으로 조용히 맞춘다
/// (목록이나 상세에 있는 동안 마감됐거나 새로 열린 투표가 있을 수 있다)
Future<void> openPollListFromHome(BuildContext context, WidgetRef ref) async {
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PollListPage()));
  if (!context.mounted) return;
  ref.read(pollProvider.notifier).loadOpenPolls(silent: true);
}

/// 투표 목록의 내용: 진행 중인 투표와 마감된 투표를 구역으로 나눠 카드로 보인다.
///
/// - **진행 중인 투표**: 아직 투표하지 않은 것이 위에(눈에 띄는 표시와 함께), 투표한 것이 그 아래에 온다 (각각 최신순).
///   **마감된 투표**: 마감 시각이 지난 것과 임원이 종료한 것이 같이 있고 배지로 구분한다. 비어 있는 구역의 제목은 없다
/// - 마감 여부는 서버가 응답 시점에 계산한 값(`isExpired`, `isClosed`)만 따른다 (앱 시계로 판단하지 않는다)
/// - 불러오는 중은 자리 표시, 실패는 안내와 "다시 시도", 투표가 하나도 없으면 빈 상태 안내다.
///   당겨서 새로고침으로 다시 받는다 (이미 보이는 목록은 새로고침이 실패해도 그대로다)
/// - 임원에게만 맨 위에 "투표 만들기"가 있다
/// - 카드를 누르면 투표 상세로 가고, 돌아오면 목록을 다시 받는다 (투표한 내용이 바로 맞는다)
class PollListView extends ConsumerStatefulWidget {
  const PollListView({super.key});

  @override
  ConsumerState<PollListView> createState() => _PollListViewState();
}

class _PollListViewState extends ConsumerState<PollListView> {
  /// 불러오기를 시작했는가 (처음 그려질 때 빈 상태가 잠깐 보이지 않게)
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      setState(() => _requested = true);
      ref.read(pollProvider.notifier).loadPolls();
    });
  }

  Future<void> _reload() => ref.read(pollProvider.notifier).loadPolls();

  Future<void> _openDetail(PollInfo poll) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PollDetailPage(pollId: poll.id)),
    );
    if (mounted) _reload();
  }

  Future<void> _openCreate() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PollCreatePage()));
    if (mounted) _reload();
  }

  /// 진행 중: 투표하지 않은 것 먼저, 그 안에서 최신순
  static List<PollInfo> _openSorted(List<PollInfo> polls) {
    final open = [
      for (final p in polls)
        if (!p.isExpired) p,
    ];
    open.sort((a, b) {
      final aVoted = a.myVotedOptionId != null ? 1 : 0;
      final bVoted = b.myVotedOptionId != null ? 1 : 0;
      if (aVoted != bVoted) return aVoted - bVoted;
      final byCreated = b.createdAt.compareTo(a.createdAt);
      return byCreated != 0 ? byCreated : b.id.compareTo(a.id);
    });
    return open;
  }

  static List<PollInfo> _pastSorted(List<PollInfo> polls) {
    final past = [
      for (final p in polls)
        if (p.isExpired) p,
    ];
    past.sort((a, b) {
      final byCreated = b.createdAt.compareTo(a.createdAt);
      return byCreated != 0 ? byCreated : b.id.compareTo(a.id);
    });
    return past;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pollProvider);
    final isAdmin =
        ref.watch(authProvider.select((s) => s.user?.isAdmin)) ?? false;
    final barInset = MediaQuery.paddingOf(context).bottom;
    const side = EdgeInsets.fromLTRB(
      SmashSpacing.md,
      0,
      SmashSpacing.md,
      SmashSpacing.md,
    );

    final loadingFirst =
        !_requested || (state.isLoading && state.polls.isEmpty);
    final failedFirst =
        !loadingFirst && state.polls.isEmpty && state.errorMessage != null;

    final open = _openSorted(state.polls);
    final past = _pastSorted(state.polls);

    final children = <Widget>[
      if (isAdmin)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.md,
          ),
          child: SmashButton(
            label: '투표 만들기',
            icon: Icons.add,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: _openCreate,
          ),
        )
      else
        const SizedBox(height: SmashSpacing.sm),
      if (loadingFirst)
        const Padding(padding: side, child: _ListSkeleton())
      else if (failedFirst)
        Padding(
          padding: side,
          child: SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: '투표를 불러오지 못했어요',
              message: '잠시 후 다시 시도해 주세요.',
              actionLabel: '다시 시도',
              onAction: _reload,
              liveRegion: true,
            ),
          ),
        )
      else if (open.isEmpty && past.isEmpty)
        Padding(
          padding: side,
          child: SmashPanel(
            variant: SmashPanelVariant.tinted,
            child: SmashStateMessage(
              icon: Icons.how_to_vote_outlined,
              title: '아직 투표가 없어요',
              message: isAdmin
                  ? '"투표 만들기"로 첫 투표를 열어 보세요.'
                  : '새 투표가 열리면 여기에서 볼 수 있어요.',
            ),
          ),
        )
      else ...[
        if (open.isNotEmpty) ...[
          const SmashSectionHeader(title: '진행 중인 투표'),
          for (final poll in open)
            Padding(
              padding: side,
              child: PollListCard(
                key: ValueKey(poll.id),
                poll: poll,
                onTap: () => _openDetail(poll),
              ),
            ),
        ],
        if (past.isNotEmpty) ...[
          const SmashSectionHeader(title: '마감된 투표'),
          for (final poll in past)
            Padding(
              padding: side,
              child: PollListCard(
                key: ValueKey(poll.id),
                poll: poll,
                onTap: () => _openDetail(poll),
              ),
            ),
        ],
      ],
    ];

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: SmashSpacing.lg + barInset),
        children: children,
      ),
    );
  }
}

/// 투표 목록의 카드 한 장. 투표하지 않은 진행 중인 투표는 "투표해 주세요" 표시가 붙어서 눈에 띈다.
/// 카드 전체가 하나의 버튼이고 스크린리더는 제목, 상태, 기명 여부, 마감, 참여 수, 내 투표 여부를 한 번에 읽는다
class PollListCard extends StatelessWidget {
  const PollListCard({super.key, required this.poll, required this.onTap});

  final PollInfo poll;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phase = pollPhaseOf(poll);
    final voted = poll.myVotedOptionId != null;

    return Semantics(
      button: true,
      label: pollSummaryRead(poll),
      excludeSemantics: true,
      onTap: onTap,
      child: SmashPanel(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PollBadges(poll: poll),
            const SizedBox(height: SmashSpacing.sm),
            SmashLabel(
              poll.title,
              style: SmashText.heading,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if (poll.description != null && poll.description!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.xs),
                child: SmashLabel(
                  poll.description!,
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: SmashSpacing.sm),
            SmashLabel(pollDeadlineText(poll), style: SmashText.caption),
            const SizedBox(height: SmashSpacing.sm),
            Wrap(
              spacing: SmashSpacing.md,
              runSpacing: SmashSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const ExcludeSemantics(
                      child: Icon(
                        Icons.people_outline,
                        size: 16,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.xs),
                    Flexible(
                      child: SmashLabel(
                        '${poll.totalVotes}명 참여',
                        style: SmashText.caption,
                      ),
                    ),
                  ],
                ),
                if (voted)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ExcludeSemantics(
                        child: Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: SmashColors.poll,
                        ),
                      ),
                      const SizedBox(width: SmashSpacing.xs),
                      Flexible(
                        child: SmashLabel(
                          '투표했어요',
                          style: SmashText.caption.copyWith(
                            color: SmashColors.poll,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  )
                else if (phase == PollPhase.open)
                  const SmashBadge(label: '투표해 주세요', tone: SmashBadgeTone.info),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 투표 목록을 불러오는 동안의 자리 표시 (카드 모양 둘)
class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '투표를 불러오고 있어요',
      child: ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: Column(
            children: [
              for (var i = 0; i < 2; i++) ...[
                if (i > 0) const SizedBox(height: SmashSpacing.md),
                const SizedBox(
                  width: double.infinity,
                  child: SmashPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SmashSkeleton(width: 120, height: 24),
                        ),
                        SizedBox(height: SmashSpacing.sm),
                        SmashSkeleton(height: 24),
                        SizedBox(height: SmashSpacing.sm),
                        SmashSkeleton(height: 16),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
