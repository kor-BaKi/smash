import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../schedule_calendar_text.dart';

/// 행사 추가 시트 (임원). 제목은 꼭 있어야 하고 메모는 선택이다.
///
/// 입력이 있는 화면이라 시트이고, 입력 중에 실수로 닫혀 내용이 사라지지 않도록 바깥을 누르거나 끌어서는 닫히지 않고
/// "취소"로만 닫는다. [onSubmit]이 true를 돌려주면 닫히고, false이면 시트가 남고 안에서 실패를 알린다.
Future<void> showAddEventSheet(
  BuildContext context, {
  required DateTime day,
  required Future<bool> Function(String title, String? memo) onSubmit,
}) {
  return showSmashSheet<void>(
    context: context,
    title: '${ScheduleCalendarText.dayTitle(day)} 행사 추가',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _AddEventSheet(onSubmit: onSubmit),
  );
}

class _AddEventSheet extends StatefulWidget {
  const _AddEventSheet({required this.onSubmit});

  final Future<bool> Function(String title, String? memo) onSubmit;

  @override
  State<_AddEventSheet> createState() => _AddEventSheetState();
}

class _AddEventSheetState extends State<_AddEventSheet> {
  final _title = TextEditingController();
  final _memo = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _title.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '제목을 입력해 주세요.');
      return;
    }
    final memo = _memo.text.trim();
    setState(() {
      _submitting = true;
      _error = null;
    });
    final ok = await widget.onSubmit(title, memo.isEmpty ? null : memo);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _submitting = false;
        _error = '행사를 추가하지 못했어요. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.lg,
        SmashSpacing.sm,
        SmashSpacing.lg,
        SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashTextField(
            label: '제목',
            controller: _title,
            errorText: _error,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 12),
          SmashTextField(
            label: '메모 (선택)',
            controller: _memo,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '추가',
            isLoading: _submitting,
            onPressed: _submitting ? null : _submit,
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
