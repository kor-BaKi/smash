import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import 'invite_code_messages.dart';
import 'invite_code_models.dart';
import 'invite_code_provider.dart';
import 'invite_code_sheets.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class InviteCodePreset {
  const InviteCodePreset({
    this.openReissue = false,
    this.sheetError,
    this.snack,
  });

  /// 화면이 열리면 "코드 다시 만들기" 확인 시트를 연다
  final bool openReissue;

  /// 확인 시트에 처음부터 보이는 오류 문구
  final String? sheetError;

  /// 화면이 열리면 띄우는 오류 토스트
  final String? snack;
}

/// 가입코드 관리: 모든 가입자가 가입할 때 입력하는 공용 코드 하나를 보고, 복사하고, 켜고 끄고, 다시 만든다.
///
/// - 코드는 항상 보인다. 읽기 쉽게 4글자씩 끊어 보이고, "복사"로는 끊김 없는 원래 코드가 복사된다 (꺼져 있어도 복사는 된다)
/// - 켜기/끄기는 바로 저장하고, 실패하면 되돌린다. 되돌릴 수 있어서 확인은 없다
/// - 처음 만들 때는 확인 없이 만들고, 다시 만들 때는 확인 시트를 거친다
/// - 실패는 오류 코드별 문구를 토스트와 화면 안(시트에서는 시트 안)에 함께 보인다
class InviteCodeAdminPage extends ConsumerStatefulWidget {
  const InviteCodeAdminPage({super.key, this.preset});

  final InviteCodePreset? preset;

  @override
  ConsumerState<InviteCodeAdminPage> createState() =>
      _InviteCodeAdminPageState();
}

class _InviteCodeAdminPageState extends ConsumerState<InviteCodeAdminPage> {
  InviteCodeNotifier get _n => ref.read(inviteCodeAdminProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load().then((_) {
        if (!mounted) return;
        final preset = widget.preset;
        if (preset?.snack != null) {
          showSmashSnackBar(
            context,
            preset!.snack!,
            tone: SmashSnackTone.error,
          );
        }
        if (preset?.openReissue ?? false) _reissue(fromPreset: true);
      });
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  Future<void> _copy(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      _toast(InviteMessages.copied);
    } catch (_) {
      _toast(InviteMessages.copyFailed, tone: SmashSnackTone.error);
    }
  }

  /// 만들기 한 번: 실패하면 오류 토스트를 띄우고 문구를 돌려준다 (성공이면 토스트를 띄우고 코드를 보이고 null)
  Future<String?> _make() async {
    final result = await _n.create();
    if (!mounted || result.ignored) return null;
    if (result.ok) {
      _toast(InviteMessages.created);
      return null;
    }
    final message = result.error!.message;
    _toast(message, tone: SmashSnackTone.error);
    return message;
  }

  Future<void> _reissue({bool fromPreset = false}) async {
    await showInviteReissueSheet(
      context,
      onConfirm: _make,
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
  }

  Future<void> _toggle(bool want) async {
    final result = await _n.setActive(want);
    if (!mounted || result.ok || result.ignored) return;
    _toast(result.error!.message, tone: SmashSnackTone.error);
  }

  // ------------------------------------------------------------ 화면

  Widget _statusBadge(bool active) => SmashBadge(
    label: active ? InviteMessages.statusOn : InviteMessages.statusOff,
    tone: active ? SmashBadgeTone.info : SmashBadgeTone.neutral,
    showIcon: false,
  );

  Widget _codeText(InviteCode code) {
    return Semantics(
      container: true,
      label: InviteMessages.shownSpoken(inviteCodeSpoken(code.code)),
      child: ExcludeSemantics(
        child: Wrap(
          spacing: SmashSpacing.md,
          children: [
            for (final g in inviteCodeGroups(code.code))
              SmashLabel(g, style: SmashText.tabular(SmashText.display)),
          ],
        ),
      ),
    );
  }

  Widget _codeCard(InviteCodeState state, InviteCode code) {
    final active = state.shownActive;
    final busy = state.busy != InviteBusy.none;
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: SmashSpacing.sm,
            runSpacing: SmashSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SmashLabel(InviteMessages.codeLabel, style: SmashText.caption),
              _statusBadge(active),
            ],
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            active ? InviteMessages.statusOnLine : InviteMessages.statusOffLine,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.md),
          _codeText(code),
          const SizedBox(height: SmashSpacing.md),
          Semantics(
            container: true,
            child: SmashButton(
              label: InviteMessages.copy,
              variant: SmashButtonVariant.secondary,
              icon: Icons.copy_outlined,
              semanticLabel: '가입코드 ${InviteMessages.copy}',
              onPressed: () => _copy(code.code),
            ),
          ),
          const Divider(height: SmashSpacing.lg, color: SmashColors.line),
          SmashSwitchRow(
            label: InviteMessages.switchLabel,
            description: InviteMessages.switchDescription,
            value: active,
            onChanged: busy ? null : _toggle,
          ),
        ],
      ),
    );
  }

  Widget _body(InviteCodeState state) {
    switch (state.phase) {
      case InvitePhase.loading:
        return Semantics(
          container: true,
          label: InviteMessages.loading,
          child: const ExcludeSemantics(
            child: SmashSkeletonPulse(
              child: Column(
                children: [
                  SmashSkeleton(height: 200),
                  SizedBox(height: SmashSpacing.md),
                  SmashSkeleton(height: 56),
                ],
              ),
            ),
          ),
        );
      case InvitePhase.failed:
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: InviteMessages.loadFailedTitle,
            message: InviteMessages.loadFailedMessage,
            actionLabel: InviteMessages.retry,
            onAction: _n.load,
            liveRegion: true,
          ),
        );
      case InvitePhase.ready:
        final code = state.code;
        final creating = state.busy == InviteBusy.creating;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (code == null)
              SmashPanel(
                child: SmashStateMessage(
                  icon: Icons.key_outlined,
                  title: InviteMessages.emptyTitle,
                  message: InviteMessages.emptyMessage,
                  actionLabel: creating ? null : InviteMessages.create,
                  onAction: creating ? null : _make,
                ),
              )
            else ...[
              _codeCard(state, code),
              const SizedBox(height: SmashSpacing.md),
              SmashButton(
                label: InviteMessages.recreate,
                variant: SmashButtonVariant.secondary,
                icon: Icons.refresh,
                isLoading: creating,
                onPressed: state.busy != InviteBusy.none ? null : _reissue,
              ),
            ],
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.md),
                child: SmashInlineNotice(
                  message: state.error!.message,
                  tone: SmashNoticeTone.danger,
                ),
              ),
            const SizedBox(height: SmashSpacing.md),
            const SmashPanel(
              variant: SmashPanelVariant.tinted,
              child: SmashLabel(InviteMessages.guide, style: SmashText.body),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inviteCodeAdminProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: InviteMessages.title,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [_body(state)],
          ),
        ),
      ),
    );
  }
}
