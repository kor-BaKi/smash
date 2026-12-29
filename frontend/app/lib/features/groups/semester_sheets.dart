import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'group_messages.dart';
import 'semester_models.dart';
import 'semester_provider.dart';

/// 가능 요일을 내지 않은 부원 목록 시트. 서버가 준 순서(이름 가나다순) 그대로 보이고, 이름을 누르면 그 부원의 번호를 돌려준다
/// (부르는 쪽이 부원 상세로 보낸다). 아래에 미제출 부원이 어떻게 되는지 알린다
Future<int?> showUnsubmittedSheet(
  BuildContext context, {
  required List<NotSubmittedMember> members,
}) {
  return showSmashSheet<int>(
    context: context,
    title: '미제출 부원 ${members.length}명',
    fullBleed: true,
    builder: (sheetContext) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: SmashSpacing.lg),
      child: Column(
        children: [
          for (final m in members)
            SmashListRow(
              title: m.shownName,
              fullTitle: true,
              trailing: const Icon(
                Icons.chevron_right,
                color: SmashColors.textSecondary,
              ),
              onTap: () => Navigator.of(sheetContext).pop(m.userId),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(
              SmashSpacing.md,
              SmashSpacing.md,
              SmashSpacing.md,
              0,
            ),
            child: SmashInlineNotice(message: GroupMessages.unsubmittedNotice),
          ),
        ],
      ),
    ),
  );
}

/// 입력해야 하는 확인 글자 (정확히 이 글자여야 초기화 단추가 켜진다)
const String semesterResetConfirmWord = '초기화';

/// 새 학기 시작하기 시트: 영향 요약(서버 값)을 불러와서 지워지는 것과 남는 것을 보이고,
/// 입력칸에 "초기화"를 정확히 쓰면 실행 단추가 켜진다. 지울 것이 하나도 없으면 실행할 수 없다.
/// 입력이 있는 시트라서 바깥을 눌러도 닫히지 않고, 쓰다가 닫으려 하면 확인을 받는다 ([SmashLeaveGuard]).
/// 실행에 성공하면 true를 돌려준다 (결과 건수는 `semesterProvider`의 `lastReset`에 있다)
Future<bool> showSemesterResetSheet(
  BuildContext context, {
  String initialText = '',
  bool submitOnOpen = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '새 학기 시작하기',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) =>
        _ResetSheet(initialText: initialText, submitOnOpen: submitOnOpen),
  );
  return result ?? false;
}

class _ResetSheet extends ConsumerStatefulWidget {
  const _ResetSheet({required this.initialText, required this.submitOnOpen});

  final String initialText;
  final bool submitOnOpen;

  @override
  ConsumerState<_ResetSheet> createState() => _ResetSheetState();
}

class _ResetSheetState extends ConsumerState<_ResetSheet> {
  late final _input = TextEditingController(text: widget.initialText);
  bool _submitting = false;
  String? _error;

  SemesterNotifier get _n => ref.read(semesterProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _n.loadSummary();
      if (mounted && widget.submitOnOpen) {
        _submit();
      }
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  bool get _confirmed => _input.text.trim() == semesterResetConfirmWord;

  Future<void> _submit() async {
    final summary = ref.read(semesterProvider).summary;
    if (_submitting || !_confirmed || summary == null || summary.isEmpty) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final outcome = await _n.reset();
    if (!mounted) return;
    if (outcome.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final message = GroupMessages.forReset(outcome.error!);
    // 키보드를 내려서 화면 안 문구가 가려지지 않게 한다. 키보드가 올라와 있는 동안에는 토스트가 들어갈 자리가 없어서 띄우지 않는다
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    FocusScope.of(context).unfocus();
    if (!keyboardUp) {
      showSmashSnackBar(context, message, tone: SmashSnackTone.error);
    }
    setState(() {
      _submitting = false;
      _error = message;
    });
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: SmashColors.textSecondary),
        ),
        const SizedBox(width: SmashSpacing.sm),
        Expanded(child: SmashLabel(text, style: SmashText.body)),
      ],
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
    child: Semantics(
      header: true,
      child: SmashLabel(text, style: SmashText.bodyStrong),
    ),
  );

  Widget _summaryBody(ResetSummary s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('지워지는 것'),
        _line(Icons.person_off_outlined, '조가 풀리는 부원 ${s.releasedMemberCount}명'),
        _line(Icons.event_busy_outlined, '부원이 낸 가능 요일 ${s.availabilityCount}건'),
        _line(
          Icons.badge_outlined,
          '조장 ${s.leaderCount}명 · 부조장 ${s.viceLeaderCount}명 자리',
        ),
        const SizedBox(height: SmashSpacing.xs),
        _heading('그대로 남는 것'),
        _line(Icons.groups_outlined, '조(요일과 시간대), 활동과 참석 기록'),
        _line(Icons.payments_outlined, '회비 (회비는 회비 관리에서 따로 초기화해요)'),
        const SizedBox(height: SmashSpacing.xs),
        const SmashInlineNotice(
          message: '되돌릴 수 없어요. 지난 기간 출석 현황의 조별 부원 목록도 비게 돼요.',
          tone: SmashNoticeTone.warning,
        ),
        if (s.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: SmashSpacing.sm),
            child: SmashInlineNotice(message: '초기화할 내용이 없어요.'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(semesterProvider);
    final Widget body;
    switch (state.summaryPhase) {
      case LoadPhase.idle:
      case LoadPhase.loading:
        body = Semantics(
          container: true,
          label: '영향을 불러오고 있어요',
          child: const ExcludeSemantics(
            child: SmashSkeletonPulse(
              child: Column(
                children: [
                  SmashSkeleton(height: 24),
                  SizedBox(height: SmashSpacing.sm),
                  SmashSkeleton(height: 24),
                  SizedBox(height: SmashSpacing.sm),
                  SmashSkeleton(height: 24),
                ],
              ),
            ),
          ),
        );
      case LoadPhase.failed:
        body = SmashStateMessage(
          icon: Icons.error_outline,
          title: GroupMessages.summaryFailed,
          message: '영향을 확인해야 초기화할 수 있어요.',
          actionLabel: '다시 시도',
          onAction: _n.loadSummary,
          liveRegion: true,
        );
      case LoadPhase.ready:
        body = _summaryBody(state.summary!);
    }
    final ready = state.summaryPhase == LoadPhase.ready;
    final canRun =
        ready && !state.summary!.isEmpty && _confirmed && !_submitting;
    return SmashLeaveGuard(
      isDirty: () => _input.text.isNotEmpty,
      changes: _input,
      busy: _submitting,
      busyMessage: '초기화하는 중이에요. 잠시만 기다려 주세요.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          top: SmashSpacing.sm,
          bottom: SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (ready && !state.summary!.isEmpty) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashTextField(
                label: "계속하려면 '$semesterResetConfirmWord'를 입력해 주세요",
                hint: semesterResetConfirmWord,
                controller: _input,
                enabled: !_submitting,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.sm),
                child: SmashInlineNotice(
                  message: _error!,
                  tone: SmashNoticeTone.danger,
                ),
              ),
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '초기화하기',
              variant: SmashButtonVariant.danger,
              isLoading: _submitting,
              onPressed: canRun ? _submit : null,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '취소',
              variant: SmashButtonVariant.secondary,
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 조 고르기 시트의 한 줄 (조 이름, 인원)
class GroupPickOption {
  const GroupPickOption({
    required this.groupId,
    required this.label,
    required this.count,
  });

  final int groupId;
  final String label;
  final int count;
}

/// [showGroupPickSheet]에서 "정한 조 취소"를 눌렀을 때 돌려주는 값 (조 번호는 이 값이 될 수 없다)
const int groupPickCleared = -1;

/// 조를 고르는 시트 (미리보기에서 조 바꾸기, 직접 정하기가 같이 쓴다).
/// [clearLabel]이 있으면 맨 아래에 그 이름의 단추가 있고, 누르면 [groupPickCleared]를 돌려준다 (이미 정한 선택을 지운다).
/// 각 조의 인원이 함께 보이고, 현재 조는 "이 조예요"로 표시한다. 고른 조의 번호를 돌려준다 (현재 조를 고르면 null).
/// 고를 수 있는 조가 하나뿐이면 [onlyOneMessage]를 보인다. [notice]가 있으면 목록 위에 안내로 보인다
Future<int?> showGroupPickSheet(
  BuildContext context, {
  required String title,
  required List<GroupPickOption> options,
  required int? currentGroupId,
  String onlyOneMessage = '고를 수 있는 조가 하나뿐이라 바꿀 수 없어요.',
  String emptyMessage = '고를 수 있는 조가 없어요.',
  String? notice,
  String? clearLabel,
}) {
  return showSmashSheet<int>(
    context: context,
    title: title,
    fullBleed: true,
    builder: (sheetContext) {
      if (options.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SmashSpacing.md,
            vertical: SmashSpacing.lg,
          ),
          child: SmashStateMessage(
            icon: Icons.groups_outlined,
            title: emptyMessage,
          ),
        );
      }
      final only =
          options.length == 1 && options.first.groupId == currentGroupId;
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: SmashSpacing.lg),
        child: Column(
          children: [
            if (notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  SmashSpacing.xs,
                  SmashSpacing.md,
                  SmashSpacing.sm,
                ),
                child: SmashInlineNotice(message: notice),
              ),
            for (final o in options)
              SmashListRow(
                title: o.label,
                subtitle: o.groupId == currentGroupId
                    ? '이 조예요 · ${o.count}명'
                    : '${o.count}명',
                trailing: o.groupId == currentGroupId
                    ? const Icon(Icons.check, color: SmashColors.brand)
                    : null,
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(o.groupId == currentGroupId ? null : o.groupId),
              ),
            if (only && clearLabel == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  SmashSpacing.md,
                  SmashSpacing.md,
                  0,
                ),
                child: SmashInlineNotice(message: onlyOneMessage),
              ),
            if (clearLabel != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  SmashSpacing.md,
                  SmashSpacing.md,
                  0,
                ),
                child: SmashButton(
                  label: clearLabel,
                  variant: SmashButtonVariant.secondary,
                  onPressed: () =>
                      Navigator.of(sheetContext).pop(groupPickCleared),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// 배정 확정 확인 시트: 되돌릴 수 없다는 것을 체크해야 확정 단추가 켜진다
Future<bool> showConfirmAssignmentSheet(
  BuildContext context, {
  required int count,
  bool initialChecked = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '$count명의 조를 확정할까요?',
    builder: (_) => _ConfirmSheet(count: count, initialChecked: initialChecked),
  );
  return result ?? false;
}

class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({required this.count, required this.initialChecked});

  final int count;
  final bool initialChecked;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  late bool _ack = widget.initialChecked;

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
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.save_outlined,
                    size: 20,
                    color: SmashColors.textSecondary,
                  ),
                ),
                const SizedBox(width: SmashSpacing.sm),
                Expanded(
                  child: SmashLabel(
                    '${widget.count}명의 조가 저장돼요. 확정한 뒤에는 한꺼번에 되돌릴 수 없고, 한 명씩 조를 바꾸거나 빼야 해요.',
                    style: SmashText.body,
                  ),
                ),
              ],
            ),
          ),
          SmashPanel(
            padding: EdgeInsets.zero,
            child: SmashCheckboxRow(
              label: '되돌릴 수 없다는 것을 확인했어요',
              value: _ack,
              onChanged: (v) => setState(() => _ack = v),
            ),
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: '${widget.count}명 배정 확정하기',
            onPressed: _ack ? () => Navigator.of(context).pop(true) : null,
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '돌아가기',
            variant: SmashButtonVariant.secondary,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}
