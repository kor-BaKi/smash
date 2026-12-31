import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import '../members/member_models.dart';
import 'group_messages.dart';
import 'group_models.dart';
import 'groups_provider.dart';

typedef GroupCreateSubmit =
    Future<GroupActionResult> Function(List<GroupSlot> slots);

/// 조 만들기 시트: 요일(월~금) × 시간대(1-3시, 3-5시) 열 가지 중에서 고른다.
/// 이미 만든 조합은 "만들어짐"으로 보이고 고를 수 없다. 모두 만들어져 있으면 단추가 꺼진다.
/// 서버에 조를 지우거나 고치는 기능이 없어서 한 번 만든 조는 지울 수 없다. 성공하면 true를 돌려준다
Future<bool> showGroupCreateSheet(
  BuildContext context, {
  required List<GroupSlot> existing,
  required GroupCreateSubmit onSubmit,
  List<GroupSlot> preselected = const [],
  bool submitOnOpen = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '조 만들기',
    builder: (_) => _CreateSheet(
      existing: existing.toSet(),
      onSubmit: onSubmit,
      preselected: preselected,
      submitOnOpen: submitOnOpen,
    ),
  );
  return result ?? false;
}

class _CreateSheet extends StatefulWidget {
  const _CreateSheet({
    required this.existing,
    required this.onSubmit,
    required this.preselected,
    required this.submitOnOpen,
  });

  final Set<GroupSlot> existing;
  final GroupCreateSubmit onSubmit;
  final List<GroupSlot> preselected;
  final bool submitOnOpen;

  @override
  State<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends State<_CreateSheet> {
  late final Set<GroupSlot> _selected = {...widget.preselected};
  bool _submitting = false;
  String? _error;

  bool get _allExist => GroupChoices.all.every(widget.existing.contains);

  @override
  void initState() {
    super.initState();
    if (widget.submitOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting || _selected.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final result = await widget.onSubmit(_selected.toList());
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final message = GroupMessages.forWrite(result.error!);
    showSmashSnackBar(context, message, tone: SmashSnackTone.error);
    setState(() {
      _submitting = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(
        top: SmashSpacing.sm,
        bottom: SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashLabel(
            '만들 조를 골라 주세요. 한 번 만든 조는 지울 수 없어요.',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.md),
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.sm,
            children: [
              for (final slot in GroupChoices.all)
                if (widget.existing.contains(slot))
                  SmashChip(
                    label: '${GroupChoices.labelOf(slot)} 만들어짐',
                    icon: Icons.check,
                    onPressed: null,
                  )
                else
                  SmashChip(
                    label: GroupChoices.labelOf(slot),
                    selected: _selected.contains(slot),
                    onPressed: _submitting
                        ? null
                        : () => setState(() {
                            if (!_selected.remove(slot)) _selected.add(slot);
                          }),
                  ),
            ],
          ),
          if (_allExist)
            const Padding(
              padding: EdgeInsets.only(top: SmashSpacing.md),
              child: SmashInlineNotice(message: '모든 조가 이미 만들어져 있어요.'),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: SmashSpacing.md),
              child: SmashInlineNotice(
                message: _error!,
                tone: SmashNoticeTone.danger,
              ),
            ),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: _selected.isEmpty ? '만들기' : '만들기 (${_selected.length}개)',
            isLoading: _submitting,
            onPressed: _allExist || _selected.isEmpty || _submitting
                ? null
                : _submit,
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '취소',
            variant: SmashButtonVariant.secondary,
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

typedef GroupLeaderSubmit =
    Future<GroupActionResult> Function(int userId, {required bool move});

/// 조장 또는 부조장 고르기 시트: 활동 중인 임원 목록에서 한 명을 고르고 "지정하기"를 눌러야 저장된다.
/// 조장 시트에서는 그 조의 부조장을, 부조장 시트에서는 그 조의 조장을 목록에서 뺀다 ([excludeId]).
/// 현재 맡은 사람은 "맡고 있어요"로 보인다. 임원이 없으면 안내만 있다. 성공하면 true를 돌려준다.
///
/// 고른 사람이 이 조([groupId]) 소속이 아니면 바로 저장하지 않고, 지금 소속을 보이며 "이 조로 옮기고 지정"과 "지정만 하기" 중에서
/// 고르게 한다. 소속은 [groupIdOf]가 주는 지금 값으로 본다. 저장하는 동안 시트가 닫혔으면 결과를 [onLateResult]로 알린다
Future<bool> showGroupLeaderSheet(
  BuildContext context, {
  required String title,
  required List<MemberSummary> admins,
  required int? currentId,
  required int? excludeId,
  required GroupLeaderSubmit onSubmit,
  required String role,
  required int groupId,
  required int? Function(int userId) groupIdOf,
  required String Function(int? groupId) groupLabelOf,
  required void Function(GroupActionResult result, {required bool move})
  onLateResult,
  int? preselectedId,
  bool submitOnOpen = false,
  bool? moveOnOpen,
}) async {
  final candidates = [
    for (final a in admins)
      if (a.id != excludeId) a,
  ];
  final result = await showSmashSheet<bool>(
    context: context,
    title: title,
    fullBleed: true,
    builder: (_) => _LeaderSheet(
      candidates: candidates,
      currentId: currentId,
      onSubmit: onSubmit,
      role: role,
      groupId: groupId,
      groupIdOf: groupIdOf,
      groupLabelOf: groupLabelOf,
      onLateResult: onLateResult,
      preselectedId: preselectedId,
      submitOnOpen: submitOnOpen,
      moveOnOpen: moveOnOpen,
    ),
  );
  return result ?? false;
}

class _LeaderSheet extends StatefulWidget {
  const _LeaderSheet({
    required this.candidates,
    required this.currentId,
    required this.onSubmit,
    required this.role,
    required this.groupId,
    required this.groupIdOf,
    required this.groupLabelOf,
    required this.onLateResult,
    required this.preselectedId,
    required this.submitOnOpen,
    required this.moveOnOpen,
  });

  final List<MemberSummary> candidates;
  final int? currentId;
  final GroupLeaderSubmit onSubmit;

  /// '조장' 또는 '부조장'
  final String role;
  final int groupId;
  final int? Function(int userId) groupIdOf;
  final String Function(int? groupId) groupLabelOf;
  final void Function(GroupActionResult result, {required bool move})
  onLateResult;
  final int? preselectedId;
  final bool submitOnOpen;

  /// 갤러리: 옮길지 고르는 단계까지 지나 바로 저장한다 (true이면 옮기고 지정, false이면 지정만)
  final bool? moveOnOpen;

  @override
  State<_LeaderSheet> createState() => _LeaderSheetState();
}

class _LeaderSheetState extends State<_LeaderSheet> {
  late int? _picked = widget.preselectedId;

  /// 이 조 소속이 아닌 사람을 골라서 옮길지 묻고 있다
  bool _asking = false;

  /// 저장 중인 것: 옮기고 지정이면 true, 지정만이면 false, 없으면 null
  bool? _saving;
  bool get _submitting => _saving != null;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.submitOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _submit();
        final move = widget.moveOnOpen;
        if (_asking && move != null) _save(move: move);
      });
    }
  }

  bool _isInGroup(int userId) => widget.groupIdOf(userId) == widget.groupId;

  /// "지정하기": 이 조 소속이면 바로 저장하고, 아니면 옮길지 먼저 묻는다
  void _submit() {
    final id = _picked;
    if (_submitting || id == null) return;
    if (_isInGroup(id)) {
      _save(move: false);
    } else {
      setState(() {
        _asking = true;
        _error = null;
      });
    }
  }

  Future<void> _save({required bool move}) async {
    final id = _picked;
    if (_submitting || id == null) return;
    setState(() {
      _saving = move;
      _error = null;
    });
    final result = await widget.onSubmit(id, move: move);
    if (!mounted) {
      widget.onLateResult(result, move: move);
      return;
    }
    if (result.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final message = leaderResultMessage(result, role: widget.role, move: move);
    showSmashSnackBar(context, message, tone: SmashSnackTone.error);
    setState(() {
      _saving = null;
      _error = message;
      // 옮기기만 됐으면 이제 이 조 소속이다: 목록으로 돌아가 지정만 다시 하면 된다
      if (_isInGroup(id)) _asking = false;
    });
  }

  /// 이 조 소속이 아닌 사람을 골랐을 때: 지금 소속을 보이고 옮길지 고르게 한다
  Widget _moveStep(MemberSummary person) {
    final from = widget.groupLabelOf(widget.groupIdOf(person.id));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.md,
        SmashSpacing.sm,
        SmashSpacing.md,
        SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashLabel(
            '${person.shownName}님은 이 조 소속이 아니에요.',
            style: SmashText.bodyStrong,
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            '지금 소속: $from',
            style: SmashText.body.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.md),
          const SmashInlineNotice(message: GroupMessages.moveEffect),
          if (_error != null) ...[
            const SizedBox(height: SmashSpacing.md),
            SmashInlineNotice(message: _error!, tone: SmashNoticeTone.danger),
          ],
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '이 조로 옮기고 지정',
            isLoading: _saving == true,
            onPressed: _submitting ? null : () => _save(move: true),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '지정만 하기',
            variant: SmashButtonVariant.secondary,
            isLoading: _saving == false,
            onPressed: _submitting ? null : () => _save(move: false),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '다른 임원 고르기',
            variant: SmashButtonVariant.text,
            onPressed: _submitting
                ? null
                : () => setState(() {
                    _asking = false;
                    _error = null;
                  }),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.candidates.where((a) => a.id == _picked).firstOrNull;
    if (_asking && person != null) return _moveStep(person);
    if (widget.candidates.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: SmashSpacing.md,
          vertical: SmashSpacing.lg,
        ),
        child: SmashStateMessage(
          icon: Icons.admin_panel_settings_outlined,
          title: '고를 수 있는 임원이 없어요',
          message: '활동 중인 임원만 조장과 부조장이 될 수 있어요. 부원 관리에서 임원을 먼저 지정해 주세요.',
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: SmashSpacing.lg),
      child: Column(
        children: [
          for (final a in widget.candidates)
            SmashListRow(
              title: a.shownName,
              fullTitle: true,
              subtitle: a.id == widget.currentId ? '맡고 있어요' : a.studentNo,
              selected: _picked == a.id,
              trailing: _picked == a.id
                  ? const Icon(Icons.check, color: SmashColors.brand)
                  : null,
              onTap: _submitting ? null : () => setState(() => _picked = a.id),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SmashSpacing.md,
                SmashSpacing.md,
                SmashSpacing.md,
                0,
              ),
              child: SmashInlineNotice(
                message: _error!,
                tone: SmashNoticeTone.danger,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SmashSpacing.md,
              SmashSpacing.md,
              SmashSpacing.md,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SmashButton(
                  label: '지정하기',
                  isLoading: _submitting,
                  onPressed:
                      _picked == null ||
                          _picked == widget.currentId ||
                          _submitting
                      ? null
                      : _submit,
                ),
                const SizedBox(height: SmashSpacing.sm),
                SmashButton(
                  label: '취소',
                  variant: SmashButtonVariant.secondary,
                  onPressed: _submitting
                      ? null
                      : () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 확인 시트 문구

/// 조장(부조장) 지정이 다 되지 않았을 때의 문구
String leaderResultMessage(
  GroupActionResult result, {
  required String role,
  required bool move,
}) => move
    ? GroupMessages.forLeaderMove(
        result.error!,
        role: role,
        assigned: result.partly == LeaderMoveDone.assigned,
        moved: result.partly == LeaderMoveDone.moved,
      )
    : GroupMessages.forWrite(result.error!);

/// 조장 또는 부조장 해제 확인. 서버: 자리만 비운다 (그 사람은 부원 그대로이고 조도 그대로)
ActivityConfirmData clearLeaderConfirm({
  required String groupLabel,
  required String name,
  required bool vice,
}) => ActivityConfirmData(
  title: '$groupLabel ${vice ? '부조장' : '조장'} 자리를 비울까요?',
  effects: [
    (
      Icons.person_off_outlined,
      '$name님이 ${vice ? '부조장' : '조장'}에서 빠져요. 부원이나 조원으로는 그대로예요.',
    ),
    (Icons.undo, '언제든 다시 지정할 수 있어요.'),
  ],
  confirmLabel: '${vice ? '부조장' : '조장'} 자리 비우기',
  destructive: true,
);

/// 조에서 빼기 확인. 서버(`DELETE /admin/members/{id}/group`): 조를 비우고, 그 조의 조장/부조장이면 그 자리도 비운다
ActivityConfirmData releaseMemberConfirm({
  required String name,
  required String groupLabel,
  required bool wasLeader,
  required bool wasViceLeader,
}) => ActivityConfirmData(
  title: '$name님을 $groupLabel에서 뺄까요?',
  effects: [
    (
      Icons.person_remove_outlined,
      '이 조에서 빠지고 조가 없는 상태가 돼요. 가능 요일을 다시 내면 자동 배정 대상이 돼요.',
    ),
    if (wasLeader)
      (Icons.badge_outlined, '조장 자리도 함께 비워져요.')
    else if (wasViceLeader)
      (Icons.badge_outlined, '부조장 자리도 함께 비워져요.'),
    (Icons.undo, '조 바꾸기로 다시 넣을 수 있어요.'),
  ],
  confirmLabel: '조에서 빼기',
  destructive: true,
);
