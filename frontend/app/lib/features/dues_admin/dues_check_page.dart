import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../dues_member/dues_member_models.dart' show MyDuesLevel;
import '../home/provider/auth_provider.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_widgets.dart';
import 'dues_check_provider.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class DuesCheckPreset {
  const DuesCheckPreset({
    this.unconfirmedOnly = false,
    this.tapUserId,
    this.openRemind = false,
    this.remindedGroupId,
  });

  final bool unconfirmedOnly;
  final int? tapUserId;
  final bool openRemind;

  /// 이 조에는 오늘 이미 알림을 보낸 것으로 보인다
  final int? remindedGroupId;
}

/// 납부 확인: 부원마다 송금 여부를 체크하고, 고른 범위의 합계를 계좌와 비교하고, 미납 부원에게 알림을 보낸다.
///
/// - 처음에는 내 조, 그 뒤에는 마지막에 고른 조로 열린다 (조별 현황에서 조를 눌렀으면 그 조)
/// - 미납을 누르면 바로 송금 확인이 된다. 미납으로 되돌리는 것은 부원에게 보이는 일이라 항상 한 번 더 확인한다
/// - 줄은 보이는 만큼만 만든다 (전체 부원을 골라도 가볍다)
class DuesCheckPage extends ConsumerStatefulWidget {
  const DuesCheckPage({
    super.key,
    required this.roundId,
    required this.today,
    this.groupId,
    this.preset,
  });

  final int roundId;

  /// 서버의 오늘 (목록 응답이 오면 그 값으로 바뀐다)
  final DateTime today;

  /// 조별 현황에서 누른 조
  final int? groupId;
  final DuesCheckPreset? preset;

  @override
  ConsumerState<DuesCheckPage> createState() => _DuesCheckPageState();
}

class _DuesCheckPageState extends ConsumerState<DuesCheckPage> {
  DuesCheckNotifier get _notifier =>
      ref.read(duesCheckProvider(widget.roundId).notifier);
  DuesCheckState get _state => ref.read(duesCheckProvider(widget.roundId));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    await _notifier.open(
      groupId: widget.groupId,
      myGroupId: ref.read(authProvider).user?.groupId,
      today: widget.today,
    );
    final p = widget.preset;
    if (p == null || !mounted) return;
    if (p.remindedGroupId != null) {
      _notifier.previewReminded(p.remindedGroupId!);
    }
    if (p.unconfirmedOnly) _notifier.showUnconfirmedOnly(true);
    final member = _state.members
        .where((m) => m.userId == p.tapUserId)
        .firstOrNull;
    if (member != null) unawaited(_tap(member));
    if (p.openRemind) unawaited(_remind());
  }

  Future<void> _refresh() async {
    if (await _notifier.refresh() || !mounted || _state.gone) return;
    showSmashSnackBar(
      context,
      DuesAdminMessages.refreshFailed,
      tone: SmashSnackTone.error,
    );
  }

  // ------------------------------------------------------------ 체크

  Future<void> _tap(DuesMember m) async {
    switch (m.level) {
      case MyDuesLevel.none:
        await _save(m, true);
      case MyDuesLevel.opened:
        final confirm = await showSmashActionSheet<bool>(
          context: context,
          title: m.shownName,
          message: DuesAdminMessages.openedMessage,
          actions: const [
            SmashAction(
              value: true,
              label: DuesAdminMessages.markConfirmed,
              icon: Icons.check,
            ),
            SmashAction(
              value: false,
              label: DuesAdminMessages.revert,
              icon: Icons.undo,
              destructive: true,
            ),
          ],
        );
        if (confirm == null || !mounted) return;
        await (confirm ? _save(m, true) : _revert(m));
      case MyDuesLevel.confirmed:
        await _revert(m);
    }
  }

  Future<void> _revert(DuesMember m) async {
    final sure = await showSmashActionSheet<bool>(
      context: context,
      title: DuesAdminMessages.revertTitle,
      message: DuesAdminMessages.revertMessage(m.shownName),
      cancelLabel: DuesAdminMessages.keep,
      actions: const [
        SmashAction(
          value: true,
          label: DuesAdminMessages.revert,
          icon: Icons.undo,
          destructive: true,
        ),
      ],
    );
    if (sure == true && mounted) await _save(m, false);
  }

  Future<void> _save(DuesMember m, bool paid) async {
    final error = (await _notifier.setPaid(m.userId, paid))?.error;
    if (error == null || !mounted || _state.gone) return;
    showSmashSnackBar(
      context,
      DuesAdminMessages.payError(error, m.shownName),
      tone: SmashSnackTone.error,
    );
  }

  // ------------------------------------------------------------ 독촉

  Future<void> _remind() async {
    final s = _state;
    final result = await showDuesConfirmSheet(
      context,
      title: DuesAdminMessages.remindTitle,
      confirmLabel: DuesAdminMessages.remindConfirm,
      cancelLabel: DuesAdminMessages.remindCancel,
      busyMessage: DuesAdminMessages.reminding,
      closeOn: const {
        DuesErrorKind.alreadySent,
        DuesErrorKind.invalid,
        DuesErrorKind.notFound,
      },
      errorText: DuesAdminMessages.remindError,
      onConfirm: _notifier.remind,
      children: [
        SmashLabel(
          s.group?.label ?? DuesAdminMessages.allGroups,
          style: SmashText.bodyStrong,
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashLabel(
          DuesAdminMessages.remindMessage(s.unpaidCount),
          style: SmashText.body,
        ),
      ],
    );
    if (result == null || !mounted || _state.gone) return;
    showSmashSnackBar(
      context,
      result.ok
          ? DuesAdminMessages.reminded
          : DuesAdminMessages.remindError(result.error!),
      tone: result.ok ? SmashSnackTone.success : SmashSnackTone.error,
    );
  }

  /// 알림을 보낼 수 없는 이유 (보낼 수 있으면 null)
  String? _remindBlocked(DuesCheckState s) {
    if (!s.detail!.round.collectionStarted) {
      return DuesAdminMessages.remindNotStarted;
    }
    if (s.unpaidCount == 0) return DuesAdminMessages.remindNoUnpaid;
    return s.remindedToday ? DuesAdminMessages.remindSentToday : null;
  }

  Widget _remindBar(DuesCheckState s) {
    final blocked = _remindBlocked(s);
    return SmashBottomBar(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (blocked != null) ...[
            SmashLabel(blocked, style: SmashText.caption),
            const SizedBox(height: SmashSpacing.sm),
          ],
          SmashButton(
            label: DuesAdminMessages.remindLabel(s.unpaidCount),
            variant: SmashButtonVariant.secondary,
            onPressed: blocked == null ? _remind : null,
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 화면

  Widget _summary(DuesCheckState s) {
    final group = s.group;
    final count = s.checkedCount;
    return SmashPanel(
      variant: SmashPanelVariant.tinted,
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashLabel(
              DuesAdminMessages.checkedLabel,
              style: SmashText.bodyStrong,
            ),
            SmashLabel(
              group == null
                  ? DuesAdminMessages.allSum(count, s.checkedAmount)
                  : DuesAdminMessages.groupSum(count, group.amount),
              style: SmashText.tabular(SmashText.title),
            ),
            SmashLabel(
              DuesAdminMessages.expectedSum(s.scope.length, s.expected),
              style: SmashText.tabular(SmashText.body),
            ),
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(DuesAdminMessages.compareHint, style: SmashText.caption),
          ],
        ),
      ),
    );
  }

  Widget _header(DuesCheckState s) {
    final round = s.detail!.round;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashLabel(round.name, style: SmashText.heading),
        const SizedBox(height: SmashSpacing.md),
        if (!round.collectionStarted) ...[
          SmashInlineNotice(
            message: DuesAdminMessages.notStartedNotice(
              round.payStart,
              s.today ?? widget.today,
            ),
          ),
          const SizedBox(height: SmashSpacing.md),
        ],
        SmashChipRow<int?>(
          semanticLabel: DuesAdminMessages.groupFilter,
          selected: s.groupId,
          options: [
            const SmashChipOption(
              value: null,
              label: DuesAdminMessages.allGroups,
            ),
            for (final g in s.detail!.groups)
              SmashChipOption(value: g.groupId, label: g.label),
          ],
          onChanged: _notifier.pickGroup,
        ),
        const SizedBox(height: SmashSpacing.md),
        _summary(s),
        const SizedBox(height: SmashSpacing.sm),
        SmashSwitchRow(
          label: DuesAdminMessages.unconfirmedOnly,
          value: s.unconfirmedOnly,
          onChanged: _notifier.showUnconfirmedOnly,
        ),
      ],
    );
  }

  Widget _message(IconData icon, String title, String message) => SmashPanel(
    child: SmashStateMessage(icon: icon, title: title, message: message),
  );

  List<Widget> _slivers(DuesCheckState s) {
    const side = EdgeInsets.symmetric(horizontal: SmashSpacing.md);
    Widget box(Widget child) => SliverPadding(
      padding: const EdgeInsets.all(SmashSpacing.md),
      sliver: SliverToBoxAdapter(child: child),
    );
    switch (s.phase) {
      case DuesPhase.loading:
        return [box(const DuesSkeleton(label: DuesAdminMessages.checkLoading))];
      case DuesPhase.failed:
        return [
          box(
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.error_outline,
                title: s.gone
                    ? DuesAdminMessages.detailGoneTitle
                    : DuesAdminMessages.checkFailedTitle,
                message: s.gone
                    ? DuesAdminMessages.detailGoneMessage
                    : DuesAdminMessages.loadFailedMessage,
                actionLabel: s.gone
                    ? DuesAdminMessages.backLabel
                    : DuesAdminMessages.retry,
                onAction: s.gone
                    ? () => Navigator.of(context).maybePop()
                    : _notifier.retry,
                liveRegion: true,
              ),
            ),
          ),
        ];
      case DuesPhase.ready:
        final rows = s.visible;
        final labels = {for (final g in s.detail!.groups) g.groupId: g.label};
        return [
          box(_header(s)),
          if (rows.isEmpty)
            SliverPadding(
              padding: side,
              sliver: SliverToBoxAdapter(
                child: s.scope.isEmpty
                    ? _message(
                        Icons.group_outlined,
                        DuesAdminMessages.noMembersTitle,
                        DuesAdminMessages.noMembersMessage,
                      )
                    : _message(
                        Icons.check_circle_outline,
                        DuesAdminMessages.allConfirmedTitle,
                        DuesAdminMessages.allConfirmedMessage,
                      ),
              ),
            )
          else
            SliverPadding(
              padding: side.copyWith(bottom: SmashSpacing.md),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => DuesMemberRow(
                  key: ValueKey(rows[i].userId),
                  member: rows[i],
                  groupLabel: s.groupId == null
                      ? labels[rows[i].groupId]
                      : null,
                  saving: s.busy.contains(rows[i].userId),
                  onTap: () => _tap(rows[i]),
                ),
              ),
            ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(duesCheckProvider(widget.roundId));
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => false,
        // 저장이 끝나기 전에 나가면 실패를 알릴 수 없고 조별 현황이 옛 값으로 보인다
        busy: s.busy.isNotEmpty,
        busyMessage: DuesAdminMessages.savingLeave,
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: DuesAdminMessages.checkTitle,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          bottom: s.phase == DuesPhase.ready && s.scope.isNotEmpty
              ? _remindBar(s)
              : null,
          body: RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: _slivers(s),
            ),
          ),
        ),
      ),
    );
  }
}

/// 부원 한 줄. 미납은 빈 체크, 1차는 체크, 2차는 체크와 이름 옆 "송금 확인" 알약이다 (색만으로 구분하지 않는다).
/// 스크린리더는 이름, 학번, 조, 알약, 체크 상태를 한 번에 읽는다
class DuesMemberRow extends StatelessWidget {
  const DuesMemberRow({
    super.key,
    required this.member,
    required this.onTap,
    this.groupLabel,
    this.saving = false,
  });

  final DuesMember member;
  final VoidCallback onTap;

  /// 전체를 볼 때만 어느 조인지 보인다
  final String? groupLabel;

  /// 이 줄을 저장하는 중 (누를 수 없다)
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final details = [
      if (m.studentNo.isNotEmpty) m.studentNo,
      ?groupLabel,
      if (saving) DuesAdminMessages.savingRow,
    ].join(', ');
    return MergeSemantics(
      child: Semantics(
        checked: m.checked,
        child: SmashPressable(
          onPressed: saving ? null : onTap,
          semanticLabel: [
            m.shownName,
            if (m.confirmed) DuesAdminMessages.confirmedPill,
            if (details.isNotEmpty) details,
          ].join(', '),
          minSize: const Size(0, 56),
          builder: (context, states) => Padding(
            padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
            child: Row(
              children: [
                Icon(
                  m.checked ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 28,
                  color: saving
                      ? SmashColors.textDisabled
                      : m.checked
                      ? SmashColors.brand
                      : SmashColors.textSecondary,
                ),
                const SizedBox(width: SmashSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SmashLabel(m.shownName, style: SmashText.bodyStrong),
                          if (m.confirmed)
                            const SmashBadge(
                              label: DuesAdminMessages.confirmedPill,
                              tone: SmashBadgeTone.success,
                              showIcon: false,
                            ),
                        ],
                      ),
                      if (details.isNotEmpty)
                        SmashLabel(details, style: SmashText.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
