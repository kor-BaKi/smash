import 'package:flutter/material.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/design/typography.dart';
import 'dues_member_messages.dart';
import 'dues_member_models.dart';

/// "송금했어요" 확인 시트. [onConfirm]은 서버에 알리고 실패 문구를 돌려준다 (성공이면 null).
/// 실패하면 시트가 열린 채로 시트 안에 문구를 보이고 다시 누를 수 있다. 처리 중에는 닫히지 않는다.
/// 서버에 알려서 닫히면 true, 아직이에요와 닫기는 false. [initialError]는 갤러리가 한 장면을 바로 보이려는 값이다
Future<bool> showDuesConfirmSheet(
  BuildContext context, {
  required MyDuesRound round,
  required Future<String?> Function() onConfirm,
  String? initialError,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: DuesMemberMessages.confirmTitle,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _ConfirmSheet(
      round: round,
      onConfirm: onConfirm,
      initialError: initialError,
    ),
  );
  return result ?? false;
}

class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({
    required this.round,
    required this.onConfirm,
    this.initialError,
  });

  final MyDuesRound round;
  final Future<String?> Function() onConfirm;
  final String? initialError;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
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
      busyMessage: DuesMemberMessages.confirming,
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
            SmashLabel(widget.round.name, style: SmashText.bodyStrong),
            const SizedBox(height: SmashSpacing.xs),
            SmashLabel(
              DuesMemberMessages.confirmAmount(widget.round.amount),
              style: SmashText.body,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashLabel(
              DuesMemberMessages.confirmMessage,
              style: SmashText.body.copyWith(color: SmashColors.textSecondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashInlineNotice(message: _error!, tone: SmashNoticeTone.danger),
            ],
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: DuesMemberMessages.confirmSubmit,
              isLoading: _busy,
              onPressed: _busy ? null : _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: DuesMemberMessages.confirmCancel,
              variant: SmashButtonVariant.secondary,
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
