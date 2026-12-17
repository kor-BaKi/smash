import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'member_detail_provider.dart';
import 'member_messages.dart';
import 'member_models.dart';
import 'member_sheets.dart';
import 'member_widgets.dart';
import 'members_provider.dart';

enum MemberDetailExitKind { deleted, gone }

/// 상세를 닫으면서 목록에 알리는 결과 (목록이 안내와 새로고침을 한다)
class MemberDetailExit {
  const MemberDetailExit(this.kind, this.name);

  final MemberDetailExitKind kind;
  final String name;
}

/// 전화 걸기 주소를 연다. 열었으면 true, 열 수 없으면 false
typedef MemberCallLauncher = Future<bool> Function(Uri uri);

Future<bool> _launchWithUrlLauncher(Uri uri) async {
  if (!await canLaunchUrl(uri)) return false;
  return launchUrl(uri);
}

/// 테스트에서는 이것을 바꿔 끼워 실제 전화 앱을 열지 않는다
final memberCallLauncherProvider = Provider<MemberCallLauncher>(
  (ref) => _launchWithUrlLauncher,
);

/// 전화 걸기 주소 (숫자와 앞의 +만 남긴다)
Uri memberCallUri(String phone) =>
    Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), ''));

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class MemberDetailPreset {
  const MemberDetailPreset({
    this.openSheet,
    this.noteText,
    this.snack,
    this.snackError = false,
    this.infoDepartment,
    this.infoPhone,
    this.infoSubmitOnOpen = false,
    this.deleteChecked = false,
  });

  /// 열자마자 시트를 연다: 'info', 'group', 'roleToAdmin', 'roleToMember', 'noteDelete', 'delete'
  final String? openSheet;
  final String? noteText;
  final String? snack;
  final bool snackError;
  final String? infoDepartment;
  final String? infoPhone;
  final bool infoSubmitOnOpen;
  final bool deleteChecked;
}

/// 부원 상세: 기본 정보(복사, 전화 걸기), 정보 수정, 조 바꾸기, 권한 바꾸기, 개인 메모, 부원 삭제.
///
/// - 정보 수정, 조 바꾸기, 권한 바꾸기, 메모 삭제, 부원 삭제는 시트나 확인을 거치고, 끝나면(실패해도) 서버 값을 다시 받아 화면을 맞춘다.
///   조와 권한을 바꾸면 목록도 다시 받는다
/// - 내 계정은 권한을 바꾸거나 삭제할 수 없다 (서버는 허용하지만 앱이 막는다). 그 자리에 이유를 보인다
/// - 부원 삭제는 되돌릴 수 없는 익명화라서 "되돌릴 수 없다는 것을 확인했어요"를 체크해야 삭제 단추가 켜진다.
///   성공 응답을 받아도 다시 받은 목록에 그 사람이 남아 있으면 지워지지 않은 것으로 알린다
/// - 메모는 쓴 임원 본인에게만 보인다. 메모를 쓰는 중에 나가면 확인을 받는다. 저장에 실패해도 쓴 글은 지우지 않는다
class MemberDetailPage extends ConsumerStatefulWidget {
  const MemberDetailPage({super.key, required this.memberId, this.preset});

  final int memberId;
  final MemberDetailPreset? preset;

  @override
  ConsumerState<MemberDetailPage> createState() => _MemberDetailPageState();
}

class _MemberDetailPageState extends ConsumerState<MemberDetailPage>
    with WidgetsBindingObserver {
  late final TextEditingController _note = TextEditingController(
    text: widget.preset?.noteText,
  );
  bool _presetShown = false;

  MemberDetailNotifier get _n =>
      ref.read(memberDetailProvider(widget.memberId).notifier);

  Object? get _lastError =>
      ref.read(memberDetailProvider(widget.memberId)).lastError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
      final p = widget.preset;
      if (p?.snack != null) {
        showSmashSnackBar(
          context,
          p!.snack!,
          tone: p.snackError ? SmashSnackTone.error : SmashSnackTone.info,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _note.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _n.refresh();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  void _error(String text) => _toast(text, tone: SmashSnackTone.error);

  // ------------------------------------------------------------ 동작

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    _toast(MemberMessages.copied);
  }

  Future<void> _call(String phone) async {
    bool ok;
    try {
      ok = await ref.read(memberCallLauncherProvider)(memberCallUri(phone));
    } catch (_) {
      ok = false;
    }
    if (!ok) _error(MemberMessages.callFailed);
  }

  /// 처리 결과를 안내한다. 성공이면 [done]을, 실패면 [failure]와 이유를 보인다
  void _report(MemberActionResult r, String done, String failure) {
    if (!mounted) return;
    switch (r) {
      case MemberActionResult.done:
        _toast(done);
      case MemberActionResult.gone:
        _error(MemberMessages.gone);
      case MemberActionResult.lastAdmin:
        _error(MemberMessages.lastAdminRole);
      case MemberActionResult.self:
        _error(MemberMessages.selfRole);
      case MemberActionResult.failed:
        _error('$failure ${ErrorMessages.of(_lastError)}');
      case MemberActionResult.ignored:
        break;
    }
  }

  Future<void> _editInfo(MemberDetail d) async {
    final result = await showMemberInfoSheet(
      context,
      department: d.departmentOrNull,
      phone: d.phoneOrNull,
      onSubmit: (department, phone) =>
          _n.saveInfo(department: department, phone: phone),
      lastError: () => _lastError,
      prefillDepartment: widget.preset?.infoDepartment,
      prefillPhone: widget.preset?.infoPhone,
      submitOnOpen: widget.preset?.infoSubmitOnOpen ?? false,
    );
    if (!mounted || result == null) return;
    if (result == MemberActionResult.done) {
      _toast('정보를 저장했어요.');
    } else if (result == MemberActionResult.gone) {
      _error(MemberMessages.gone);
    }
  }

  Future<void> _changeGroup(MemberDetail d) async {
    final groups = ref.read(membersProvider).groups;
    final groupId = await showMemberGroupSheet(
      context,
      name: d.name,
      groups: groups,
      currentGroupId: d.groupId,
    );
    if (groupId == null || !mounted) return;
    final label = groups.where((g) => g.id == groupId).firstOrNull?.label;
    _report(
      await _n.changeGroup(groupId),
      '${d.name}님의 조를 ${label ?? '선택한 조'}로 바꿨어요.',
      '조를 바꾸지 못했어요.',
    );
  }

  Future<void> _changeRole(MemberDetail d) async {
    final toAdmin = !d.isAdmin;
    final ok = await showActivityConfirmSheet(
      context,
      roleChangeConfirm(d.name, toAdmin: toAdmin),
    );
    if (!ok || !mounted) return;
    _report(
      await _n.setAdmin(toAdmin),
      toAdmin ? '${d.name}님을 임원으로 지정했어요.' : '${d.name}님을 부원으로 바꿨어요.',
      '권한을 바꾸지 못했어요.',
    );
  }

  Future<void> _addNote() async {
    final result = await _n.addNote(_note.text);
    if (!mounted) return;
    if (result == MemberActionResult.done) {
      _note.clear();
      FocusScope.of(context).unfocus();
      _toast('메모를 추가했어요.');
    } else if (result == MemberActionResult.failed) {
      _error('메모를 저장하지 못했어요. 쓴 글은 그대로 두었어요. ${ErrorMessages.of(_lastError)}');
    } else if (result == MemberActionResult.gone) {
      _error(MemberMessages.gone);
    }
  }

  Future<void> _deleteNote(MemberNote note) async {
    final ok = await showActivityConfirmSheet(context, deleteNoteConfirm());
    if (!ok || !mounted) return;
    _report(await _n.deleteNote(note.id), '메모를 지웠어요.', '메모를 지우지 못했어요.');
  }

  Future<void> _delete(MemberDetail d) async {
    final ok = await showMemberDeleteSheet(
      context,
      name: d.name,
      initialChecked: widget.preset?.deleteChecked ?? false,
    );
    if (!ok || !mounted) return;
    final result = await _n.deleteMember();
    if (!mounted) return;
    switch (result) {
      case MemberDeleteResult.done:
        Navigator.of(
          context,
        ).pop(MemberDetailExit(MemberDetailExitKind.deleted, d.name));
      case MemberDeleteResult.notRemoved:
        _error(MemberMessages.deleteNotRemoved);
      case MemberDeleteResult.lastAdmin:
        _error(MemberMessages.lastAdminDelete);
      case MemberDeleteResult.self:
        _error(MemberMessages.selfDelete);
      case MemberDeleteResult.notFound:
        _error(MemberMessages.deleteNotFound);
      case MemberDeleteResult.failed:
        _error('삭제하지 못했어요. ${ErrorMessages.of(_lastError)}');
      case MemberDeleteResult.ignored:
        break;
    }
  }

  void _presetOnce(MemberDetailState state) {
    final p = widget.preset;
    final d = state.detail;
    if (_presetShown ||
        p?.openSheet == null ||
        state.phase != MemberDetailPhase.ready ||
        d == null) {
      return;
    }
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      switch (p!.openSheet) {
        case 'info':
          await _editInfo(d);
        case 'group':
          await _changeGroup(d);
        case 'roleToAdmin':
        case 'roleToMember':
          await showActivityConfirmSheet(
            context,
            roleChangeConfirm(d.name, toAdmin: p.openSheet == 'roleToAdmin'),
          );
        case 'noteDelete':
          await showActivityConfirmSheet(context, deleteNoteConfirm());
        case 'delete':
          await showMemberDeleteSheet(
            context,
            name: d.name,
            initialChecked: p.deleteChecked,
          );
      }
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _header(MemberDetail d) => SmashPanel(
    child: Row(
      children: [
        SmashAvatar(name: d.name, size: 56),
        const SizedBox(width: SmashSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: SmashSpacing.sm,
                runSpacing: SmashSpacing.xs,
                children: [
                  Semantics(
                    header: true,
                    child: SmashLabel(d.name, style: SmashText.heading),
                  ),
                  if (d.isAdmin) const MemberAdminPill(),
                ],
              ),
              const SizedBox(height: SmashSpacing.xs),
              SmashLabel(
                d.studentNo,
                style: SmashText.tabular(
                  SmashText.body.copyWith(color: SmashColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _infoRow({
    required String label,
    required String? value,
    required String emptyText,
    bool tabular = false,
    String? phoneForCall,
  }) {
    final text = SmashText.body;
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label: '$label, ${value ?? emptyText}',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmashLabel(
                      label,
                      style: SmashText.caption.copyWith(
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    SmashLabel(
                      value ?? emptyText,
                      style: value == null
                          ? text.copyWith(color: SmashColors.textSecondary)
                          : (tabular ? SmashText.tabular(text) : text),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (value != null) ...[
            if (phoneForCall != null)
              SmashIconButton(
                icon: Icons.call_outlined,
                semanticLabel: '$label로 전화 걸기',
                onPressed: () => _call(phoneForCall),
              ),
            SmashIconButton(
              icon: Icons.copy_outlined,
              semanticLabel: '$label 복사',
              onPressed: () => _copy(label, value),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoPanel(MemberDetailState state, MemberDetail d) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('기본 정보', style: SmashText.heading),
        ),
        const SizedBox(height: SmashSpacing.sm),
        _infoRow(label: '이름', value: d.name, emptyText: ''),
        _infoRow(label: '학번', value: d.studentNo, emptyText: '', tabular: true),
        _infoRow(
          label: '학과',
          value: d.departmentOrNull,
          emptyText: MemberMessages.noDepartment,
        ),
        _infoRow(
          label: '전화번호',
          value: d.phoneOrNull,
          emptyText: MemberMessages.noPhone,
          tabular: true,
          phoneForCall: d.phoneOrNull,
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '정보 수정',
          icon: Icons.edit_outlined,
          variant: SmashButtonVariant.secondary,
          size: SmashButtonSize.medium,
          isLoading: state.savingInfo,
          onPressed: state.busy ? null : () => _editInfo(d),
        ),
      ],
    ),
  );

  Widget _groupPanel(MemberDetailState state, MemberDetail d) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('조', style: SmashText.heading),
        ),
        const SizedBox(height: SmashSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: MemberGroupPill(
            label: d.groupId == null ? null : d.groupLabel,
          ),
        ),
        const SizedBox(height: SmashSpacing.sm),
        SmashButton(
          label: '조 바꾸기',
          icon: Icons.swap_horiz,
          variant: SmashButtonVariant.secondary,
          size: SmashButtonSize.medium,
          isLoading: state.changingGroup,
          onPressed: state.busy ? null : () => _changeGroup(d),
        ),
      ],
    ),
  );

  Widget _rolePanel(MemberDetailState state, MemberDetail d, bool self) =>
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: SmashLabel('권한', style: SmashText.heading),
            ),
            const SizedBox(height: SmashSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: d.isAdmin
                  ? const MemberAdminPill()
                  : const MemberPill(icon: Icons.person_outline, label: '부원'),
            ),
            const SizedBox(height: SmashSpacing.sm),
            if (self)
              const SmashInlineNotice(message: MemberMessages.selfRole)
            else
              SmashButton(
                label: d.isAdmin ? '부원으로 바꾸기' : '임원으로 지정',
                icon: d.isAdmin
                    ? Icons.person_outline
                    : Icons.admin_panel_settings_outlined,
                variant: SmashButtonVariant.secondary,
                size: SmashButtonSize.medium,
                isLoading: state.changingRole,
                onPressed: state.busy ? null : () => _changeRole(d),
              ),
          ],
        ),
      );

  Widget _notePanel(MemberDetailState state, MemberDetail d) => SmashPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SmashLabel('개인 메모', style: SmashText.heading),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          MemberMessages.notesPrivate,
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        const SizedBox(height: SmashSpacing.sm),
        if (d.notes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: SmashLabel(
              '아직 메모가 없어요.',
              style: SmashText.body.copyWith(color: SmashColors.textSecondary),
            ),
          ),
        for (final n in d.notes)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    label: '${n.createdLabel}, ${n.content}',
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SmashLabel(
                            n.createdLabel,
                            style: SmashText.tabular(
                              SmashText.caption.copyWith(
                                color: SmashColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          SmashLabel(n.content, style: SmashText.body),
                        ],
                      ),
                    ),
                  ),
                ),
                SmashIconButton(
                  icon: Icons.delete_outline,
                  semanticLabel: '${n.createdLabel} 메모 지우기',
                  onPressed: state.deletingNoteIds.contains(n.id)
                      ? null
                      : () => _deleteNote(n),
                ),
              ],
            ),
          ),
        SmashTextField(
          label: '메모 쓰기',
          hint: '이 부원에 대한 메모를 남겨 주세요',
          controller: _note,
          maxLines: 3,
          minLines: 1,
          enabled: !state.addingNote,
        ),
        const SizedBox(height: SmashSpacing.sm),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _note,
          builder: (context, value, _) => SmashButton(
            label: '메모 추가',
            icon: Icons.add,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            isLoading: state.addingNote,
            onPressed: value.text.trim().isEmpty || state.addingNote
                ? null
                : _addNote,
          ),
        ),
      ],
    ),
  );

  Widget _deletePanel(MemberDetailState state, MemberDetail d, bool self) =>
      SmashPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: SmashLabel('부원 삭제', style: SmashText.heading),
            ),
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(
              '삭제하면 되돌릴 수 없어요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(height: SmashSpacing.sm),
            if (self)
              const SmashInlineNotice(message: MemberMessages.selfDelete)
            else
              SmashButton(
                label: '부원 삭제',
                icon: Icons.delete_outline,
                variant: SmashButtonVariant.danger,
                size: SmashButtonSize.medium,
                isLoading: state.deleting,
                onPressed: state.busy ? null : () => _delete(d),
              ),
          ],
        ),
      );

  Widget _body(MemberDetailState state, bool self) {
    final d = state.detail;
    switch (state.phase) {
      case MemberDetailPhase.loading:
        return ListView(
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: [
            Semantics(
              container: true,
              label: '부원 정보를 불러오고 있어요',
              child: const ExcludeSemantics(
                child: SmashSkeletonPulse(
                  child: Column(
                    children: [
                      SmashSkeleton(height: 88),
                      SizedBox(height: SmashSpacing.md),
                      SmashSkeleton(height: 160),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      case MemberDetailPhase.failed:
        return ListView(
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.error_outline,
                title: '부원 정보를 불러오지 못했어요',
                message: ErrorMessages.of(state.loadError),
                actionLabel: '다시 시도',
                onAction: _n.load,
                liveRegion: true,
              ),
            ),
          ],
        );
      case MemberDetailPhase.gone:
        return ListView(
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.person_off_outlined,
                title: '이미 삭제되었거나 없는 부원이에요',
                message: '목록으로 돌아가서 다시 확인해 주세요.',
                actionLabel: '목록으로',
                onAction: () => Navigator.of(context).pop(
                  MemberDetailExit(MemberDetailExitKind.gone, d?.name ?? ''),
                ),
                liveRegion: true,
              ),
            ),
          ],
        );
      case MemberDetailPhase.ready:
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(SmashSpacing.md),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            _header(d!),
            const SizedBox(height: SmashSpacing.md),
            _infoPanel(state, d),
            const SizedBox(height: SmashSpacing.md),
            _groupPanel(state, d),
            const SizedBox(height: SmashSpacing.md),
            _rolePanel(state, d, self),
            const SizedBox(height: SmashSpacing.md),
            _notePanel(state, d),
            const SizedBox(height: SmashSpacing.lg),
            _deletePanel(state, d, self),
            const SizedBox(height: SmashSpacing.lg),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(memberDetailProvider(widget.memberId));
    final self = _n.isSelf;
    _presetOnce(state);
    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => _note.text.trim().isNotEmpty,
        changes: _note,
        busy: state.addingNote,
        busyMessage: '메모를 저장하는 중이에요. 잠시만 기다려 주세요.',
        message: '쓰던 메모가 사라져요.',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: '부원 정보',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              await _n.refresh();
            },
            child: _body(state, self),
          ),
        ),
      ),
    );
  }
}
