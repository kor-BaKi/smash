import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../../core/format/phone_format.dart';
import '../waiting_members/waiting_member_models.dart';
import 'member_detail_provider.dart';
import 'member_messages.dart';
import 'member_models.dart';
import 'member_widgets.dart';

/// 정보 수정 저장 요청. 바뀌지 않은 칸은 null이다 (서버는 null이면 그대로 두고 빈 글자면 지운다)
typedef MemberInfoSubmit =
    Future<MemberActionResult> Function(String? department, String? phone);

/// 학과와 전화번호 수정 시트.
///
/// - 입력이 있는 화면이라 시트이고, 바깥을 누르거나 끌어서는 닫히지 않는다. "취소"와 안드로이드 뒤로 가기로만 닫는다.
///   **바꾼 내용이 있으면 닫기 전에 "나갈까요?" 확인이 뜬다** ([SmashLeaveGuard]). 저장에 성공하면 확인 없이 닫힌다
/// - 전화번호는 가입 대기 직접 등록과 같은 규칙으로 확인한다 (`WaitingRegisterRules.phoneError`)
/// - 바꾼 칸만 서버로 보낸다. 전화번호는 숫자만 보내고, 바꿨는지는 숫자만 남긴 값으로 비교한다 (하이픈만 달라지면 보내지 않는다).
///   칸에는 화면에 보이는 모양(하이픈)으로 채운다. 값을 모두 지우면 빈 글자를 보낸다 (서버가 지운다)
/// - 실패해도 입력은 지우지 않고 시트 안에 이유를 보인다
/// - 저장했거나(done) 그 부원이 없어졌으면(gone) 그 결과를, 그냥 닫으면 null을 돌려준다
Future<MemberActionResult?> showMemberInfoSheet(
  BuildContext context, {
  required String? department,
  required String? phone,
  required MemberInfoSubmit onSubmit,
  required Object? Function() lastError,
  String? prefillDepartment,
  String? prefillPhone,
  bool submitOnOpen = false,
}) {
  return showSmashSheet<MemberActionResult>(
    context: context,
    title: '정보 수정',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _InfoSheet(
      department: department,
      phone: phone,
      onSubmit: onSubmit,
      lastError: lastError,
      prefillDepartment: prefillDepartment,
      prefillPhone: prefillPhone,
      submitOnOpen: submitOnOpen,
    ),
  );
}

class _InfoSheet extends StatefulWidget {
  const _InfoSheet({
    required this.department,
    required this.phone,
    required this.onSubmit,
    required this.lastError,
    this.prefillDepartment,
    this.prefillPhone,
    this.submitOnOpen = false,
  });

  final String? department;
  final String? phone;
  final MemberInfoSubmit onSubmit;
  final Object? Function() lastError;
  final String? prefillDepartment;
  final String? prefillPhone;
  final bool submitOnOpen;

  @override
  State<_InfoSheet> createState() => _InfoSheetState();
}

class _InfoSheetState extends State<_InfoSheet> {
  late final _department = TextEditingController(
    text: widget.prefillDepartment ?? widget.department ?? '',
  );
  late final _phone = TextEditingController(
    text: widget.prefillPhone ?? formatPhone(widget.phone),
  );
  bool _submitting = false;
  String? _phoneError;
  String? _formError;

  String get _originalDepartment => (widget.department ?? '').trim();

  bool get _departmentChanged => _department.text.trim() != _originalDepartment;
  bool get _phoneChanged =>
      phoneDigits(_phone.text) != phoneDigits(widget.phone);
  bool get _dirty => _departmentChanged || _phoneChanged;

  @override
  void initState() {
    super.initState();
    if (widget.submitOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  @override
  void dispose() {
    _department.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _clearErrors() {
    if (_phoneError != null || _formError != null) {
      setState(() {
        _phoneError = null;
        _formError = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final phoneError = _phoneChanged
        ? WaitingRegisterRules.phoneError(_phone.text)
        : null;
    if (phoneError != null) {
      setState(() {
        _phoneError = phoneError;
        _formError = null;
      });
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _submitting = true;
      _phoneError = null;
      _formError = null;
    });
    final result = await widget.onSubmit(
      _departmentChanged ? _department.text.trim() : null,
      _phoneChanged ? phoneDigits(_phone.text) : null,
    );
    if (!mounted) return;
    switch (result) {
      case MemberActionResult.done:
      case MemberActionResult.gone:
        Navigator.of(context).pop(result);
      case MemberActionResult.failed:
      case MemberActionResult.lastAdmin:
      case MemberActionResult.self:
        setState(() {
          _submitting = false;
          _formError =
              '저장하지 못했어요. ${ErrorMessages.of(widget.lastError())} 입력한 내용은 그대로 두었어요.';
        });
      case MemberActionResult.ignored:
        setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      changes: Listenable.merge([_department, _phone]),
      busy: _submitting,
      busyMessage: '저장하는 중이에요. 잠시만 기다려 주세요.',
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
            SmashLabel(
              '비워서 저장하면 그 값이 지워져요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashTextField(
              label: '학과',
              hint: '디지털보안학과',
              controller: _department,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _clearErrors(),
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashTextField(
              label: '전화번호',
              hint: '010-1234-5678',
              controller: _phone,
              errorText: _phoneError,
              enabled: !_submitting,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              onChanged: (_) => _clearErrors(),
              onSubmitted: (_) => _submit(),
            ),
            if (_formError != null)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.sm),
                child: SmashInlineNotice(
                  message: _formError!,
                  tone: SmashNoticeTone.danger,
                ),
              ),
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '저장',
              isLoading: _submitting,
              onPressed: _submitting ? null : _submit,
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

/// 구분 이름 규칙 (서버와 같다: 앞뒤 공백을 뺀 1~10자)
class DistinctNameRules {
  const DistinctNameRules._();

  static const maxLength = 10;

  /// 쓸 수 없는 이유 (쓸 수 있으면 null)
  static String? error(String text) {
    final length = text.trim().runes.length;
    if (length == 0) return MemberMessages.distinctNameRequired;
    if (length > maxLength) return MemberMessages.distinctNameTooLong;
    return null;
  }
}

/// 구분 이름을 정하거나 고치거나 지우는 시트.
///
/// - [current]가 있으면 "지우기"도 보인다. [onSubmit]은 값을 저장하고, null이면 지운다
/// - 실패하면 시트를 닫지 않고 이유를 입력창 아래에 보인다 (입력은 그대로 둔다). 같은 이름의 다른 부원이 쓰는 값이면 그렇게 알린다
/// - 저장하거나 지웠으면 done, 부원이 없어졌으면 gone, 그냥 닫으면 null을 돌려준다
Future<MemberActionResult?> showDistinctNameSheet(
  BuildContext context, {
  required String name,
  required String? current,
  required Future<MemberActionResult> Function(String? value) onSubmit,
  required Object? Function() lastError,
  String? prefill,
  bool submitOnOpen = false,
}) {
  return showSmashSheet<MemberActionResult>(
    context: context,
    title: '$name님의 구분 이름',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _DistinctNameSheet(
      current: current,
      onSubmit: onSubmit,
      lastError: lastError,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
    ),
  );
}

class _DistinctNameSheet extends StatefulWidget {
  const _DistinctNameSheet({
    required this.current,
    required this.onSubmit,
    required this.lastError,
    this.prefill,
    this.submitOnOpen = false,
  });

  final String? current;
  final Future<MemberActionResult> Function(String? value) onSubmit;
  final Object? Function() lastError;
  final String? prefill;
  final bool submitOnOpen;

  @override
  State<_DistinctNameSheet> createState() => _DistinctNameSheetState();
}

class _DistinctNameSheetState extends State<_DistinctNameSheet> {
  late final _text = TextEditingController(
    text: widget.prefill ?? widget.current ?? '',
  );

  /// 처리 중인 것: 저장이면 true, 지우기이면 false, 없으면 null
  bool? _working;
  String? _error;

  bool get _dirty => _text.text.trim() != (widget.current ?? '');

  @override
  void initState() {
    super.initState();
    if (widget.submitOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _save();
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_working != null) return;
    final error = DistinctNameRules.error(_text.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    await _submit(_text.text.trim());
  }

  Future<void> _submit(String? value) async {
    if (_working != null) return;
    setState(() {
      _working = value != null;
      _error = null;
    });
    final result = await widget.onSubmit(value);
    if (!mounted) return;
    if (result == MemberActionResult.done ||
        result == MemberActionResult.gone) {
      Navigator.of(context).pop(result);
      return;
    }
    setState(() {
      _working = null;
      _error = result == MemberActionResult.ignored
          ? null
          : MemberMessages.distinctNameError(widget.lastError());
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = _working != null;
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      changes: _text,
      busy: busy,
      busyMessage: '저장하는 중이에요. 잠시만 기다려 주세요.',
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
            const SmashInlineNotice(message: MemberMessages.distinctNameNotice),
            const SizedBox(height: SmashSpacing.md),
            SmashTextField(
              label: '구분 이름',
              hint: '예: 26학번',
              helper: '이름 뒤 괄호 안에 보여요. 10자까지 쓸 수 있어요.',
              controller: _text,
              errorText: _error,
              enabled: !busy,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '저장',
              isLoading: _working == true,
              onPressed: busy ? null : _save,
            ),
            if (widget.current != null) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashButton(
                label: '구분 이름 지우기',
                variant: SmashButtonVariant.danger,
                isLoading: _working == false,
                onPressed: busy ? null : () => _submit(null),
              ),
            ],
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '취소',
              variant: SmashButtonVariant.secondary,
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 조 고르기 시트. 고른 조의 번호를 돌려준다 (현재 조를 고르면 바꿀 것이 없으니 null).
/// 조를 비워 미배정으로 되돌리는 기능은 서버에 없어서 선택지로 만들지 않는다
Future<int?> showMemberGroupSheet(
  BuildContext context, {
  required String name,
  required List<MemberGroup> groups,
  required int? currentGroupId,
}) {
  return showSmashSheet<int>(
    context: context,
    title: '$name님의 조 바꾸기',
    builder: (sheetContext) {
      if (groups.isEmpty) {
        return const Padding(
          padding: EdgeInsets.all(SmashSpacing.lg),
          child: SmashStateMessage(
            icon: Icons.groups_outlined,
            title: '고를 수 있는 조가 없어요',
            message: '조 관리에서 조를 먼저 만들어 주세요.',
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: SmashSpacing.lg),
        child: Column(
          children: [
            for (final g in groups)
              SmashListRow(
                title: g.label,
                subtitle: g.id == currentGroupId ? '이 조예요' : null,
                trailing: g.id == currentGroupId
                    ? const Icon(Icons.check, color: SmashColors.brand)
                    : null,
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(g.id == currentGroupId ? null : g.id),
              ),
          ],
        ),
      );
    },
  );
}

/// 부원 삭제 확인 시트: 영향을 알리고, "되돌릴 수 없다는 것을 확인했어요"를 체크해야 삭제 단추가 켜진다.
/// 확인하면 true, 돌아가기와 닫기는 false. 시트는 서버 호출을 하지 않는다 (확인한 뒤에 부르는 쪽이 호출한다)
Future<bool> showMemberDeleteSheet(
  BuildContext context, {
  required String name,
  bool initialChecked = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '$name님을 삭제할까요?',
    builder: (sheetContext) =>
        _DeleteSheet(initialChecked: initialChecked, name: name),
  );
  return result ?? false;
}

class _DeleteSheet extends StatefulWidget {
  const _DeleteSheet({required this.initialChecked, required this.name});

  final bool initialChecked;
  final String name;

  @override
  State<_DeleteSheet> createState() => _DeleteSheetState();
}

class _DeleteSheetState extends State<_DeleteSheet> {
  late bool _ack = widget.initialChecked;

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
          for (final (icon, text) in deleteMemberEffects)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      icon,
                      size: 20,
                      color: SmashColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: SmashSpacing.sm),
                  Expanded(child: SmashLabel(text, style: SmashText.body)),
                ],
              ),
            ),
          const SizedBox(height: SmashSpacing.xs),
          SmashPanel(
            padding: EdgeInsets.zero,
            child: SmashCheckboxRow(
              label: deleteMemberAckLabel,
              value: _ack,
              onChanged: (v) => setState(() => _ack = v),
            ),
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: '부원 삭제하기',
            variant: SmashButtonVariant.danger,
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
