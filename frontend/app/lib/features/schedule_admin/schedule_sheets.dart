import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import 'schedule_messages.dart';

/// 끄는 변경이 있을 때 저장 전에 받는 확인 시트: 끄는 칸 목록과 영향을 알리고, 확인하면 시트 안에서 저장한다.
///
/// [onConfirm]은 저장을 하고 실패 문구를 돌려준다 (성공이면 null). 실패하면 시트가 열린 채로
/// 시트 안에 문구를 보이고 다시 시도할 수 있다 (시트 위 토스트는 부르는 쪽이 띄운다).
/// 저장 중에는 닫을 수 없다. 저장이 성공해 닫히면 true, 돌아가기와 닫기는 false를 돌려준다
Future<bool> showScheduleOffSheet(
  BuildContext context, {
  required List<String> labels,
  required Future<String?> Function() onConfirm,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: ScheduleMessages.offTitle(labels.length),
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _OffSheet(labels: labels, onConfirm: onConfirm),
  );
  return result ?? false;
}

class _OffSheet extends StatefulWidget {
  const _OffSheet({required this.labels, required this.onConfirm});

  final List<String> labels;
  final Future<String?> Function() onConfirm;

  @override
  State<_OffSheet> createState() => _OffSheetState();
}

class _OffSheetState extends State<_OffSheet> {
  bool _saving = false;
  String? _error;

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onConfirm();
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => false,
      busy: _saving,
      busyMessage: ScheduleMessages.saving,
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
            Semantics(
              container: true,
              child: Wrap(
                spacing: SmashSpacing.sm,
                runSpacing: SmashSpacing.sm,
                children: [
                  for (final label in widget.labels)
                    SmashBadge(
                      label: label,
                      tone: SmashBadgeTone.warning,
                      showIcon: false,
                    ),
                ],
              ),
            ),
            const SizedBox(height: SmashSpacing.md),
            for (final line in ScheduleMessages.offEffects)
              Padding(
                padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.event_busy_outlined,
                        size: 20,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.sm),
                    Expanded(child: SmashLabel(line, style: SmashText.body)),
                  ],
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: SmashSpacing.xs),
              SmashInlineNotice(message: _error!, tone: SmashNoticeTone.danger),
            ],
            const SizedBox(height: SmashSpacing.md),
            SmashButton(
              label: ScheduleMessages.offConfirm,
              variant: SmashButtonVariant.danger,
              isLoading: _saving,
              onPressed: _saving ? null : _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: ScheduleMessages.offCancel,
              variant: SmashButtonVariant.secondary,
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
