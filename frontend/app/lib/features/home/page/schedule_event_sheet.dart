import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/error/error_messages.dart';
import '../schedule_calendar_text.dart';

/// 갤러리와 테스트가 행사 추가 시트의 입력과 확인창을 서버 없이 보려고 미리 넣는 값 (달력 화면이 열자마자 시트를 연다)
class ScheduleEventSheetPreset {
  const ScheduleEventSheetPreset({
    this.title = '',
    this.memo = '',
    this.askLeaveOnOpen = false,
  });

  final String title;
  final String memo;
  final bool askLeaveOnOpen;
}

/// 행사 추가 시트 (임원). 제목은 꼭 있어야 하고 메모는 선택이다.
///
/// 입력이 있는 화면이라 시트이고, 바깥을 누르거나 끌어서는 닫히지 않고 "취소"와 안드로이드 뒤로 가기로만 닫는다.
/// **제목이나 메모를 한 글자라도 썼으면 닫기 전에 "나갈까요?" 확인이 뜬다** ([SmashLeaveGuard]). 비어 있으면 바로 닫힌다.
/// [onSubmit]이 true를 돌려주면 확인 없이 닫히고, false이면 시트가 남고 안에서 실패를 알린다 (등록 중에는 닫을 수 없다).
///
/// [initialTitle], [initialMemo], [askLeaveOnOpen]은 갤러리와 테스트가 쓴 모습과 확인창을 서버 없이 보려는 것이다.
Future<void> showAddEventSheet(
  BuildContext context, {
  required DateTime day,
  required Future<bool> Function(String title, String? memo) onSubmit,
  Object? Function()? lastError,
  String initialTitle = '',
  String initialMemo = '',
  bool askLeaveOnOpen = false,
}) {
  return showSmashSheet<void>(
    context: context,
    title: '${ScheduleCalendarText.dayTitle(day)} 행사 추가',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _AddEventSheet(
      onSubmit: onSubmit,
      lastError: lastError,
      initialTitle: initialTitle,
      initialMemo: initialMemo,
      askLeaveOnOpen: askLeaveOnOpen,
    ),
  );
}

class _AddEventSheet extends StatefulWidget {
  const _AddEventSheet({
    required this.onSubmit,
    this.lastError,
    this.initialTitle = '',
    this.initialMemo = '',
    this.askLeaveOnOpen = false,
  });

  final Future<bool> Function(String title, String? memo) onSubmit;

  /// [onSubmit]이 실패한 이유
  final Object? Function()? lastError;
  final String initialTitle;
  final String initialMemo;
  final bool askLeaveOnOpen;

  @override
  State<_AddEventSheet> createState() => _AddEventSheetState();
}

class _AddEventSheetState extends State<_AddEventSheet> {
  late final _title = TextEditingController(text: widget.initialTitle);
  late final _memo = TextEditingController(text: widget.initialMemo);
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.askLeaveOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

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
        _error = ErrorMessages.concurrentOr(
          widget.lastError?.call(),
          '행사를 추가하지 못했어요. 잠시 후 다시 시도해 주세요.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => _title.text.isNotEmpty || _memo.text.isNotEmpty,
      changes: Listenable.merge([_title, _memo]),
      busy: _submitting,
      busyMessage: '행사를 추가하는 중이에요. 잠시만 기다려 주세요.',
      child: _form(),
    );
  }

  Widget _form() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(
        top: SmashSpacing.sm,
        bottom: SmashSpacing.lg,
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
            // 입력이 있으면 확인을 거친다 (maybePop). 등록에 성공하면 pop()으로 확인 없이 닫는다
            onPressed: _submitting
                ? null
                : () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}
