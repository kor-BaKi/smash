import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import 'member_roster_provider.dart';
import 'roster_page.dart';

/// 내 정보의 "조 편성표": 부원과 임원이 함께 보는 읽기 전용 표.
///
/// - 조마다 조장, 부조장, 조원의 이름만 있다. 이름을 눌러도 아무 일이 없다 (부원 상세는 임원용 표에서만 간다)
/// - 내 조가 처음부터 보이고 "내 조"와 "나"가 글자로 표시된다. 조가 없는 부원은 맨 앞 조부터 본다
/// - 열 때와 당겨서 새로고침할 때 서버 값을 받는다
class MemberRosterPage extends ConsumerStatefulWidget {
  const MemberRosterPage({super.key});

  static const title = '조 편성표';

  @override
  ConsumerState<MemberRosterPage> createState() => _MemberRosterPageState();
}

class _MemberRosterPageState extends ConsumerState<MemberRosterPage> {
  MemberRosterNotifier get _n => ref.read(memberRosterProvider.notifier);

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _n.load();
    });
  }

  Future<void> _refresh() async {
    if (await _n.refresh() || !mounted) return;
    if (ref.read(memberRosterProvider).data == null) return;
    showSmashSnackBar(
      context,
      '새로고침하지 못했어요. 보이는 표는 이전에 받은 값이에요.',
      tone: SmashSnackTone.error,
    );
  }

  Widget _stateBox(Widget child) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(SmashSpacing.md),
    children: [SmashPanel(child: child)],
  );

  Widget _body(MemberRosterState state) {
    final data = state.data;
    if (data == null && state.error != null) {
      return _stateBox(
        SmashStateMessage(
          icon: Icons.error_outline,
          title: '조 편성표를 불러오지 못했어요',
          message: ErrorMessages.of(state.error),
          actionLabel: '다시 시도',
          onAction: _n.load,
          liveRegion: true,
        ),
      );
    }
    if (data == null) {
      return Padding(
        padding: const EdgeInsets.all(SmashSpacing.md),
        child: Semantics(
          container: true,
          label: '조 편성표를 불러오고 있어요',
          child: const ExcludeSemantics(
            child: SmashSkeletonPulse(
              child: Column(
                children: [
                  SmashSkeleton(height: 72),
                  SizedBox(height: SmashSpacing.sm),
                  SmashSkeleton(height: 160),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (data.columns.isEmpty) {
      return _stateBox(
        const SmashStateMessage(
          icon: Icons.groups_outlined,
          title: '아직 만든 조가 없어요',
          message: '조가 정해지면 여기에서 볼 수 있어요.',
          liveRegion: true,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.sm,
          ),
          child: SmashLabel(
            '조에 있는 부원 ${data.totalCount}명',
            style: SmashText.tabular(SmashText.bodyStrong),
          ),
        ),
        Expanded(child: RosterTable(data: data, pullable: true)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(memberRosterProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: MemberRosterPage.title,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          // 표의 세로 목록은 가로 스크롤 안에 있다: 깊이가 아니라 방향으로 고른다
          notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
          child: _body(state),
        ),
      ),
    );
  }
}
