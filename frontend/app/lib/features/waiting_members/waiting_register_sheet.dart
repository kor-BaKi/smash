import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../../core/format/phone_format.dart';
import '../auth/auth_messages.dart';
import 'waiting_member_models.dart';
import 'waiting_members_provider.dart';

typedef WaitingRegisterSubmit =
    Future<WaitingRegisterOutcome> Function(WaitingRegisterInput input);

/// 한 명 직접 등록 시트: 지원서 없이 부원을 들일 때 쓰는 보조 기능이다.
///
/// - 이름과 학번은 꼭 입력하고, 학과와 전화번호는 비워도 된다 (서버가 받는 필드만이다)
/// - 입력이 있는 화면이라 시트이고, 바깥을 누르거나 끌어서는 닫히지 않고 "취소"와 안드로이드 뒤로 가기로만 닫는다.
///   **한 글자라도 썼으면 닫기 전에 "나갈까요?" 확인이 뜬다** ([SmashLeaveGuard]). 등록에 성공하면 확인 없이 닫힌다. 등록하는 중에는 닫을 수 없다
/// - 같은 학번의 계정이 이미 있으면(409) 학번 칸 아래에 알리고 시트는 그대로 둔다. 실패해도 입력은 지우지 않는다
/// - 성공하면 true를 돌려준다
///
/// [prefill]과 [submitOnOpen]은 갤러리와 테스트가 입력된 모습과 오류를 서버 없이 보려는 것이다.
Future<bool> showWaitingRegisterSheet(
  BuildContext context, {
  required WaitingRegisterSubmit onSubmit,
  WaitingRegisterInput? prefill,
  bool submitOnOpen = false,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '한 명 직접 등록',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _RegisterSheet(
      onSubmit: onSubmit,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
    ),
  );
  return result ?? false;
}

class _RegisterSheet extends StatefulWidget {
  const _RegisterSheet({
    required this.onSubmit,
    this.prefill,
    this.submitOnOpen = false,
  });

  final WaitingRegisterSubmit onSubmit;
  final WaitingRegisterInput? prefill;
  final bool submitOnOpen;

  @override
  State<_RegisterSheet> createState() => _RegisterSheetState();
}

class _RegisterSheetState extends State<_RegisterSheet> {
  late final _name = TextEditingController(text: widget.prefill?.name);
  late final _studentNo = TextEditingController(
    text: widget.prefill?.studentNo,
  );
  late final _department = TextEditingController(
    text: widget.prefill?.department,
  );
  late final _phone = TextEditingController(text: widget.prefill?.phone);

  bool _submitting = false;
  String? _nameError;
  String? _studentNoError;
  String? _phoneError;
  String? _formError;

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
    _name.dispose();
    _studentNo.dispose();
    _department.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _name.text.isNotEmpty ||
      _studentNo.text.isNotEmpty ||
      _department.text.isNotEmpty ||
      _phone.text.isNotEmpty;

  void _clearErrors() {
    if (_nameError != null ||
        _studentNoError != null ||
        _phoneError != null ||
        _formError != null) {
      setState(() {
        _nameError = null;
        _studentNoError = null;
        _phoneError = null;
        _formError = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _name.text.trim();
    final studentNo = _studentNo.text.trim();
    final phoneError = WaitingRegisterRules.phoneError(_phone.text);
    if (name.isEmpty || studentNo.isEmpty || phoneError != null) {
      setState(() {
        _nameError = name.isEmpty ? '이름을 입력해 주세요.' : null;
        // 학번은 가입 화면과 같은 확인(비어 있지 않을 것)과 같은 문구를 쓴다
        _studentNoError = studentNo.isEmpty
            ? AuthMessages.studentNoRequired
            : null;
        _phoneError = phoneError;
        _formError = null;
      });
      return;
    }
    setState(() {
      _submitting = true;
      _nameError = null;
      _studentNoError = null;
      _phoneError = null;
      _formError = null;
    });
    final outcome = await widget.onSubmit(
      WaitingRegisterInput(
        name: name,
        studentNo: studentNo,
        department: _department.text.trim(),
        phone: phoneDigits(_phone.text),
      ),
    );
    if (!mounted) return;
    switch (outcome.kind) {
      case WaitingRegisterKind.done:
      case WaitingRegisterKind.doneAfterError:
        Navigator.of(context).pop(true); // 확인 없이 닫는다
        return;
      case WaitingRegisterKind.concurrent:
        setState(() {
          _submitting = false;
          _formError =
              '등록하지 못했어요. ${ErrorMessages.concurrent} 입력한 내용은 그대로 두었어요.';
        });
      case WaitingRegisterKind.alreadyRegistered:
        setState(() {
          _submitting = false;
          _studentNoError = '이미 등록된 학번이에요. 이미 부원이거나 가입 대기 목록에 있어요.';
        });
      case WaitingRegisterKind.invalidInput:
        setState(() {
          _submitting = false;
          _formError = ErrorMessages.of(outcome.error);
        });
      case WaitingRegisterKind.failedRechecked:
        setState(() {
          _submitting = false;
          _formError =
              '등록하지 못했어요. ${ErrorMessages.of(outcome.error)} 서버 목록에도 없어서 등록되지 않았어요. 입력한 내용은 그대로 두었어요.';
        });
      case WaitingRegisterKind.failedUnverified:
        setState(() {
          _submitting = false;
          _formError = '등록됐는지 확인하지 못했어요. 취소하고 목록을 새로고침해서 확인한 뒤에 다시 등록해 주세요.';
        });
      case WaitingRegisterKind.ignored:
        setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      changes: Listenable.merge([_name, _studentNo, _department, _phone]),
      busy: _submitting,
      busyMessage: '등록하는 중이에요. 잠시만 기다려 주세요.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          top: SmashSpacing.sm,
          bottom: SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashLabel(
              '지원서 없이 부원을 들일 때 쓰는 기능이에요. 등록하면 가입 전 계정이 만들어지고, 이 사람이 가입코드와 학번으로 가입하면 부원이 돼요.',
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashTextField(
              label: '이름',
              hint: '홍길동',
              controller: _name,
              errorText: _nameError,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _clearErrors(),
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashTextField(
              label: '학번',
              hint: '2026012345',
              controller: _studentNo,
              errorText: _studentNoError,
              enabled: !_submitting,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _clearErrors(),
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashTextField(
              label: '학과 (비워도 돼요)',
              hint: '디지털보안학과',
              controller: _department,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashTextField(
              label: '전화번호 (비워도 돼요)',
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
              label: '등록',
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
      ),
    );
  }
}
