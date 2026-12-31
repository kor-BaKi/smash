import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/tokens.dart';
import '../../../core/error/error_messages.dart';
import '../model/participation_sheet_model.dart';
import '../provider/auth_provider.dart';
import '../provider/participation_sheet_provider.dart';

/// 시트의 목록을 거르는 방법. 아무것도 고르지 않으면(null) 참여와 불참이 한 목록에 같이 보인다
enum SheetFilter { participating, absent, noResponse }

/// 갤러리와 테스트가 시트의 한 장면을 바로 보이려고 미리 넣는 값 (앱에서는 쓰지 않는다)
class ParticipationSheetPreset {
  const ParticipationSheetPreset({this.filter});

  /// 처음에 눌러 둘 칸
  final SheetFilter? filter;
}

/// 홈 활동 카드의 "참여 현황 보기"가 여는 바텀시트.
///
/// - 제목 줄: 왼쪽에 "참여 현황", 오른쪽에 활동 이름(날짜와 조, 서버 값)과 닫기
/// - 요약 칸: 가로로 놓인 사각형 칸 [참여] [불참] (임원은 [미응답]도). 바깥 틀 없이 칸마다 테두리가 있고 칸 폭은 같다.
///   위쪽에 아이콘과 이름, 아래쪽에 큰 숫자이다. 참여 숫자는 참여, 이월, 타조참, 자유참석의 이름 수를 더한 값이다 (서버 summary가 아니라 보이는 목록 길이)
/// - 칸을 누르면 그 종류만 걸러 보이고, 다시 누르면 전체로 돌아온다. 눌린 칸은 굵은 테두리와 꽉 찬 아이콘으로 알아보고 스크린리더가 "선택됨"을 읽는다
/// - 목록은 묶음 제목이 붙은 묶음 순서이다: 함께 이동, 혼자 이동, 이동 방법 미선택, 불참(맨 밑). 묶음 안은 이름 가나다 순이고
///   사람이 없는 묶음은 제목도 없다. 줄마다 응답 종류(참여, 이월, 타조참, 자유참석, 불참)가 아이콘과 글자로 붙는다
/// - 불참한 부원의 이름도 부원과 임원 모두에게 보인다 (`GET /activities/{id}`가 모두에게 주는 범위이다)
/// - 미응답 이름은 임원에게만 보이고 전체 목록에 섞이지 않는다 (조 전체 부원에서 응답한 사람을 빼는 앱 계산). 계산에 쓰는 정보를 못 받으면 그 목록만 안내와 다시 시도로 바뀐다
/// - 임원에게는 맨 아래에 호차 배정 단추가 있다. 누르면 시트가 닫히고 true를 돌려준다 (부르는 쪽이 호차 배정 화면을 연다)
///
/// [title]은 "12월 10일 목 1-3시"처럼 활동 이름이다. [groupId]는 활동의 조이다.
///
/// [recordOnly]가 true이면 응답 기록만 보이는 시트이다 (날짜별 활동 관리에서 여는 시트): 칸은 참여와 불참 둘뿐이고(미응답 없음),
/// 조 부원 목록과 호차를 부르지 않으며, 호차 배정 단추가 없다. 보이는 것과 부르는 것은 부원이 여는 시트와 같다
/// (임원 부가 기능은 [isAdmin]이 켠다). 기본값 false라서 홈에서 여는 시트는 그대로이다
Future<bool> showParticipationSheet(
  BuildContext context, {
  required int activityId,
  required int groupId,
  required String title,
  required bool isAdmin,
  bool recordOnly = false,
  ParticipationSheetPreset? preset,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    // 제목 줄(제목, 날짜, 닫기)은 본문에서 직접 그린다
    showCloseButton: false,
    // 닫기 단추와 스크롤 영역이 시트 끝까지 닿도록 좌우 여백도 본문이 준다
    fullBleed: true,
    builder: (_) => ParticipationSheetBody(
      keyOf: (
        activityId: activityId,
        groupId: groupId,
        isAdmin: isAdmin && !recordOnly,
      ),
      activityTitle: title,
      preset: preset,
      recordOnly: recordOnly,
    ),
  );
  return result ?? false;
}

/// 날짜별 활동 관리의 "참여 현황": 활동 하나의 응답 기록만 보인다 (`GET /activities/{id}` 한 번).
/// 조는 쓰지 않는다 (미응답 계산을 하지 않는다)
Future<void> showActivityRecordSheet(
  BuildContext context, {
  required int activityId,
  required String title,
  ParticipationSheetPreset? preset,
}) async {
  await showParticipationSheet(
    context,
    activityId: activityId,
    groupId: 0,
    title: title,
    isAdmin: true,
    recordOnly: true,
    preset: preset,
  );
}

class ParticipationSheetBody extends ConsumerStatefulWidget {
  const ParticipationSheetBody({
    super.key,
    required this.keyOf,
    required this.activityTitle,
    this.preset,
    this.recordOnly = false,
  });

  final ParticipationSheetKey keyOf;
  final String activityTitle;

  /// 날짜별 활동 관리에서 연 시트이면 true (찾을 수 없을 때 안내 문구만 다르다)
  final bool recordOnly;
  final ParticipationSheetPreset? preset;

  @override
  ConsumerState<ParticipationSheetBody> createState() =>
      _ParticipationSheetBodyState();
}

class _ParticipationSheetBodyState
    extends ConsumerState<ParticipationSheetBody> {
  /// 눌러 둔 칸 (없으면 null: 참여와 불참이 한 목록에 보인다)
  late SheetFilter? _filter = widget.preset?.filter;
  bool _requested = false;

  ParticipationSheetNotifier get _notifier =>
      ref.read(participationSheetProvider(widget.keyOf).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _requested = true);
      _notifier.load();
    });
  }

  /// 칸을 누르면 그 종류만 걸러 보이고, 이미 누른 칸을 다시 누르면 전체로 돌아온다
  void _toggle(SheetFilter filter) =>
      setState(() => _filter = _filter == filter ? null : filter);

  /// 부원에게는 미응답 칸이 없으니, 미응답 걸러 보기는 임원에게만 적용한다
  SheetFilter? get _effectiveFilter =>
      _filter == SheetFilter.noResponse && !widget.keyOf.isAdmin
      ? null
      : _filter;

  Widget _message({
    required IconData icon,
    required String title,
    String? message,
    String? actionLabel,
    VoidCallback? onAction,
  }) => SmashStateMessage(
    icon: icon,
    title: title,
    message: message,
    actionLabel: actionLabel,
    onAction: onAction,
    liveRegion: true,
  );

  Widget _skeleton() => Semantics(
    container: true,
    label: '참여 현황을 불러오고 있어요',
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.sm),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.sm),
            SmashSkeleton(height: 56),
          ],
        ),
      ),
    ),
  );

  /// 요약 칸: 사각형 칸이 가로로 놓이고 칸 폭이 같다 (칸 사이 8, 바깥 틀 없음). 칸 높이는 가장 높은 칸에 맞춘다
  Widget _cells(ParticipationSheetState state) {
    final filter = _effectiveFilter;
    final noResponse = state.noResponse;
    final stacked = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.3;
    final cells = <Widget>[
      _SummaryCell(
        key: const ValueKey('cell-participating'),
        icon: Icons.groups_outlined,
        selectedIcon: Icons.groups,
        label: '참여',
        count: '${state.participating.length}',
        spokenCount: '${state.participating.length}명',
        selected: filter == SheetFilter.participating,
        emphasized: true,
        stacked: stacked,
        onPressed: () => _toggle(SheetFilter.participating),
      ),
      _SummaryCell(
        key: const ValueKey('cell-absent'),
        icon: Icons.person_off_outlined,
        selectedIcon: Icons.person_off,
        label: '불참',
        count: '${state.absent.length}',
        spokenCount: '${state.absent.length}명',
        selected: filter == SheetFilter.absent,
        stacked: stacked,
        onPressed: () => _toggle(SheetFilter.absent),
      ),
      if (widget.keyOf.isAdmin)
        _SummaryCell(
          key: const ValueKey('cell-noResponse'),
          icon: Icons.hourglass_empty,
          selectedIcon: Icons.hourglass_bottom,
          label: '미응답',
          // 인원을 모르면(계산 중이거나 실패) 숫자 자리에 "-"를 보인다
          count: noResponse == null ? '-' : '${noResponse.length}',
          spokenCount: noResponse == null ? '아직 몰라요' : '${noResponse.length}명',
          selected: filter == SheetFilter.noResponse,
          stacked: stacked,
          onPressed: () => _toggle(SheetFilter.noResponse),
        ),
    ];
    // 글자가 크면(1.3배 이상) 칸 폭이 좁아 이름이 글자마다 줄바꿈되므로 칸을 세로로 쌓는다 (칸 높이는 커지고 이름과 숫자가 한 줄이다)
    final large = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.3;
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(height: SmashSpacing.sm),
            cells[i],
          ],
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(width: SmashSpacing.sm),
            Expanded(child: cells[i]),
          ],
        ],
      ),
    );
  }

  /// 묶음 하나: 아이콘이 붙은 작은 제목(스크린리더는 제목으로 읽는다)과 흰 바탕의 둥근 사각형 목록 카드
  Widget _section(SectionRows section, int? myId) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Padding(
            padding: const EdgeInsets.only(
              top: SmashSpacing.md,
              bottom: SmashSpacing.xs,
            ),
            child: Row(
              children: [
                Icon(
                  sectionIcon(section.section),
                  size: 16,
                  color: SmashColors.textSecondary,
                ),
                const SizedBox(width: SmashSpacing.xs),
                Expanded(
                  child: SmashLabel(
                    section.heading,
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SmashPanel(
          // 이름이 제목과 같은 선에서 시작한다 (면이 시트와 같은 흰색이라 좌우 여백이 따로 보이지 않는다)
          padding: const EdgeInsets.symmetric(vertical: SmashSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < section.rows.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 0.5,
                    color: SmashColors.line,
                  ),
                _PersonRow(
                  row: section.rows[i],
                  isMe: myId != null && section.rows[i].person.userId == myId,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _list(ParticipationSheetState state, int? myId) {
    final filter = _effectiveFilter;

    // 미응답: 계산에 쓰는 조원을 못 받았거나 받는 중이면 이 목록만 따로 안내한다
    if (filter == SheetFilter.noResponse) {
      switch (state.membersStatus) {
        case SheetSideStatus.failed:
          return SmashInlineNotice(
            tone: SmashNoticeTone.warning,
            title: '미응답 부원을 불러오지 못했어요',
            message: '다른 응답은 그대로 볼 수 있어요.',
            actionLabel: '다시 시도',
            onAction: _notifier.retryNoResponse,
          );
        case SheetSideStatus.idle:
        case SheetSideStatus.loading:
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: SmashSpacing.md),
            child: SmashSkeletonPulse(child: SmashSkeleton(height: 56)),
          );
        case SheetSideStatus.ready:
          break;
      }
      final rows = state.noResponseRowsOrNull ?? const <ResponseRow>[];
      if (rows.isEmpty) {
        return SmashPanel(
          child: _message(icon: Icons.check_circle_outline, title: '모두 응답했어요'),
        );
      }
      return _section(SectionRows(SheetSection.noResponse, rows), myId);
    }

    final detail = state.detail;
    final sections = <SectionRows>[
      if (detail != null && filter != SheetFilter.absent)
        ...participatingSections(detail),
      if (detail != null && filter != SheetFilter.participating)
        ?absentSection(detail),
    ];

    if (sections.isEmpty) {
      final total = state.participating.length + state.absent.length;
      final title = total == 0
          ? '아직 응답한 사람이 없어요'
          : (filter == SheetFilter.absent ? '불참한 사람이 없어요' : '참여한 사람이 없어요');
      return SmashPanel(
        child: _message(icon: Icons.hourglass_empty, title: title),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final section in sections) _section(section, myId)],
    );
  }

  String _transportLabel(ParticipationSheetState state) {
    if (state.transportStatus != SheetSideStatus.ready ||
        state.hasTransport == null) {
      return '호차 배정';
    }
    return state.hasTransport! ? '호차 배정 보기·수정' : '호차 배정하기';
  }

  /// 제목 줄: 왼쪽에 "참여 현황", 오른쪽에 활동 이름(작은 글씨)과 닫기. 글자가 크면 활동 이름이 아래로 내려간다
  Widget _titleRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.md,
        SmashSpacing.xs,
        SmashSpacing.xs,
        SmashSpacing.xs,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: SmashSpacing.minTouchTarget,
        ),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: SmashSpacing.sm,
                runSpacing: 2,
                children: [
                  Semantics(
                    header: true,
                    child: SmashLabel('참여 현황', style: SmashText.heading),
                  ),
                  SmashLabel(
                    widget.activityTitle,
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            SmashIconButton(
              icon: Icons.close,
              semanticLabel: '닫기',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(participationSheetProvider(widget.keyOf));
    final myId = ref.watch(authProvider.select((s) => s.user?.id));
    final isAdmin = widget.keyOf.isAdmin;

    final Widget content;
    if (!_requested || state.phase == SheetPhase.loading) {
      content = _skeleton();
    } else if (state.phase == SheetPhase.failed) {
      content = SmashPanel(
        child: _message(
          icon: Icons.error_outline,
          title: '참여 현황을 불러오지 못했어요',
          message: ErrorMessages.of(state.loadError),
          actionLabel: '다시 시도',
          onAction: _notifier.load,
        ),
      );
    } else if (state.phase == SheetPhase.gone) {
      content = SmashPanel(
        child: _message(
          icon: Icons.event_busy_outlined,
          title: '활동을 찾을 수 없어요',
          message: widget.recordOnly
              ? '활동이 바뀌었거나 없어졌을 수 있어요. 목록에서 다시 확인해 주세요.'
              : '활동이 바뀌었거나 없어졌을 수 있어요. 홈에서 다시 확인해 주세요.',
        ),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_cells(state), _list(state, myId)],
      );
    }

    final showTransportButton = isAdmin && state.phase == SheetPhase.ready;

    // 시트 틀은 자식을 스크롤 안에 넣어서 높이가 정해지지 않는다. 제목 줄과 호차 배정 단추는 고정하고 목록만 스크롤되게 높이를 직접 정한다
    // (틀의 최대 높이 90%에서 손잡이 자리를 뺀 만큼)
    final maxBodyHeight = (MediaQuery.sizeOf(context).height * 0.9 - 60).clamp(
      240.0,
      2000.0,
    );
    return Semantics(
      namesRoute: true,
      scopesRoute: true,
      explicitChildNodes: true,
      label: '참여 현황',
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxBodyHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _titleRow(),
            Flexible(
              child: RefreshIndicator(
                onRefresh: () => _notifier.load(silent: true),
                child: ListView(
                  shrinkWrap: true,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    SmashSpacing.md,
                    SmashSpacing.xs,
                    SmashSpacing.md,
                    SmashSpacing.md,
                  ),
                  children: [content],
                ),
              ),
            ),
            if (showTransportButton)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  SmashSpacing.xs,
                  SmashSpacing.md,
                  SmashSpacing.lg,
                ),
                child: SmashButton(
                  label: _transportLabel(state),
                  icon: Icons.local_taxi_outlined,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 요약 칸 하나: 흰 바탕에 얇은 테두리(tint)의 작은 둥근 사각형. 위쪽에 아이콘과 이름, 아래쪽에 큰 숫자 ("명"은 붙이지 않는다).
/// 눌린 칸은 굵은 주색 테두리, 연한 주색 바탕, 꽉 찬 아이콘으로 알아보고(색만으로 구분하지 않는다) 스크린리더는 "참여 9명, 선택됨"으로 읽는다.
/// 칸 전체가 눌리는 자리이고 높이는 44 이상이다
class _SummaryCell extends StatelessWidget {
  const _SummaryCell({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.count,
    required this.spokenCount,
    required this.selected,
    required this.onPressed,
    this.emphasized = false,
    this.stacked = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String count;
  final String spokenCount;
  final bool selected;
  final VoidCallback onPressed;

  /// 참여 칸의 숫자는 주색 deep으로 보인다
  final bool emphasized;

  /// 글자가 커서 칸을 세로로 쌓을 때: 이름은 왼쪽, 숫자는 오른쪽에 한 줄로 놓는다
  final bool stacked;

  /// 칸 모서리 반지름 (알약이 아닌 작은 둥근 사각형)
  static const double radius = 6;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    final labelRow = Row(
      children: [
        Icon(
          selected ? selectedIcon : icon,
          size: 16,
          color: selected ? SmashColors.brandDeep : SmashColors.textSecondary,
        ),
        const SizedBox(width: SmashSpacing.xs),
        Flexible(
          child: SmashLabel(
            label,
            style: SmashText.caption.copyWith(
              color: selected
                  ? SmashColors.brandDeep
                  : SmashColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final number = SmashLabel(
      count,
      style: SmashText.tabular(
        SmashText.display.copyWith(
          fontSize: 24,
          height: 32 / 24,
          fontWeight: FontWeight.w700,
          color: emphasized ? SmashColors.brandDeep : SmashColors.text,
        ),
      ),
    );
    return SmashPressable(
      onPressed: onPressed,
      semanticLabel: '$label $spokenCount${selected ? ', 선택됨' : ''}',
      borderRadius: shape,
      minSize: const Size(SmashSpacing.minTouchTarget, 44),
      builder: (context, states) => DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? SmashColors.brandTintSoft
              : (states.contains(WidgetState.pressed)
                    ? SmashColors.surfacePressed
                    : SmashColors.surface),
          borderRadius: shape,
          border: Border.all(
            color: selected ? SmashColors.brand : SmashColors.brandTint,
            width: selected ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SmashSpacing.sm,
            vertical: SmashSpacing.sm,
          ),
          child: stacked
              ? Row(
                  children: [
                    Expanded(child: labelRow),
                    const SizedBox(width: SmashSpacing.sm),
                    number,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [labelRow, const SizedBox(height: 2), number],
                ),
        ),
      ),
    );
  }
}

/// 응답 종류 표시의 아이콘과 글자 (색만으로 구분하지 않는다)
IconData kindIcon(ResponseKind kind) => switch (kind) {
  ResponseKind.regular => Icons.check,
  ResponseKind.carryover => Icons.update,
  ResponseKind.otherGroup => Icons.swap_horiz,
  ResponseKind.freeAttend => Icons.sports_tennis_outlined,
  ResponseKind.absent => Icons.remove_circle_outline,
  ResponseKind.noResponse => Icons.hourglass_empty,
};

/// 묶음 제목 앞의 아이콘
IconData sectionIcon(SheetSection section) => switch (section) {
  SheetSection.together => Icons.groups_outlined,
  SheetSection.alone => Icons.directions_walk,
  SheetSection.undecided => Icons.help_outline,
  SheetSection.absent => Icons.remove_circle_outline,
  SheetSection.noResponse => Icons.hourglass_empty,
};

/// 한 줄: 왼쪽에 이름(내 이름이면 "나"), 오른쪽에 응답 종류 표시(아이콘과 글자). 이동 방법은 묶음 제목이 알려 주므로 줄마다 따로 보이지 않는다.
/// 불참한 사람의 이름은 글자색이 약하다
class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.row, required this.isMe});

  final ResponseRow row;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final person = row.person;
    final weak = row.kind == ResponseKind.absent;
    return Semantics(
      container: true,
      label: [person.shownName, if (isMe) '나', row.kind.label].join(', '),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: SmashLabel(
                          person.shownName,
                          style: SmashText.bodyStrong.copyWith(
                            color: weak
                                ? SmashColors.textSecondary
                                : SmashColors.text,
                          ),
                        ),
                      ),
                      if (isMe) ...[
                        const SizedBox(width: SmashSpacing.xs),
                        const SmashBadge(
                          label: '나',
                          tone: SmashBadgeTone.info,
                          showIcon: false,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                _KindTag(kind: row.kind),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 응답 종류 표시: 아이콘과 글자가 함께 있는 작은 사각 알약. 참여 쪽(참여, 이월, 타조참, 자유참석)은 연한 주색 면, 불참과 미응답은 중립 회색 면이다.
/// 종류는 색이 아니라 글자와 아이콘으로 알아본다 (투표 청록과 성공 초록은 쓰지 않는다)
class _KindTag extends StatelessWidget {
  const _KindTag({required this.kind});

  final ResponseKind kind;

  @override
  Widget build(BuildContext context) {
    final participating = kind.isParticipating;
    final foreground = participating
        ? SmashColors.brandDeep
        : SmashColors.textSecondary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: participating ? SmashColors.brandTint : SmashColors.fillDisabled,
        borderRadius: SmashRadius.circular(SmashRadius.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(kindIcon(kind), size: 14, color: foreground),
            const SizedBox(width: SmashSpacing.xs),
            Flexible(
              child: SmashLabel(
                kind.label,
                style: SmashText.caption.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
