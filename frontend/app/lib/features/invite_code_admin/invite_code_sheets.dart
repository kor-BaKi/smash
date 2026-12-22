import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'invite_code_messages.dart';

/// 코드를 다시 만들기 전에 받는 확인 시트: 이전 코드가 바로 쓸 수 없게 되는 것을 알리고, 확인하면 시트 안에서 만든다.
///
/// [onConfirm]은 서버에 만들고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로 시트 안에 문구를 보이고
/// 다시 시도할 수 있다 (토스트는 부르는 쪽이 띄운다). 만드는 중에는 닫을 수 없다.
/// 만들어서 닫히면 true, 취소와 닫기는 false를 돌려준다
Future<bool> showInviteReissueSheet(
  BuildContext context, {
  required Future<String?> Function() onConfirm,
  String? initialError,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: InviteMessages.reissueTitle,
    isDismissible: false,
    enableDrag: false,
    builder: (_) =>
        _ReissueSheet(onConfirm: onConfirm, initialError: initialError),
  );
  return result ?? false;
}

class _ReissueSheet extends StatefulWidget {
  const _ReissueSheet({required this.onConfirm, this.initialError});

  final Future<String?> Function() onConfirm;
  final String? initialError;

  @override
  State<_ReissueSheet> createState() => _ReissueSheetState();
}

class _ReissueSheetState extends State<_ReissueSheet> {
  bool _busy = false;
  late String? _error = widget.initialError;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onConfirm();
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => false,
      busy: _busy,
      busyMessage: InviteMessages.busy,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SmashSpacing.lg,
          SmashSpacing.sm,
          SmashSpacing.lg,
          SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashLabel(InviteMessages.reissueBody, style: SmashText.body),
            if (_error != null) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashInlineNotice(message: _error!, tone: SmashNoticeTone.danger),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: InviteMessages.reissueConfirm,
              variant: SmashButtonVariant.danger,
              isLoading: _busy,
              onPressed: _busy ? null : _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: InviteMessages.reissueCancel,
              variant: SmashButtonVariant.secondary,
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
