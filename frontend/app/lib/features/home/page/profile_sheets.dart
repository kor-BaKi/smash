import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../auth/auth_messages.dart';
import '../../auth/password_change.dart';
import '../../auth/password_rule.dart';
import '../../auth/withdraw_result.dart';

/// 비밀번호 변경 입력 (현재, 새, 새 확인)
class ChangePasswordInput {
  const ChangePasswordInput({
    required this.current,
    required this.next,
    this.confirm,
  });
  final String current;
  final String next;

  /// 새 비밀번호 확인 (시트를 미리 채울 때만 쓴다)
  final String? confirm;
}

typedef ChangePasswordSubmit =
    Future<PasswordChangeResult> Function(ChangePasswordInput input);

/// 비밀번호 변경 시트 (아래에서 올라온다).
///
/// 입력이 있는 화면이라 대화상자가 아니라 시트다: 키보드가 올라오면 시트가 키보드 위로 올라가고, 내용과 버튼이
/// 함께 시트 안에서 스크롤되어 작은 화면(폭 320, 글자 2.0배)에서도 가려지거나 넘치지 않는다.
/// 입력 중에 실수로 닫혀 내용이 사라지지 않도록 바깥을 누르거나 끌어서는 닫히지 않고 "취소"로만 닫는다.
///
/// - 입력 규칙(S6b): 새 비밀번호가 서버 규칙(8자 이상, 영문과 숫자 포함, 특수문자는 선택, [PasswordRule])을 지키는지, 확인과 같은지를
///   서버에 보내기 전에 본다. 어기면 새 비밀번호 입력창 아래에 어떤 규칙인지 알리고 닫히지 않는다. 현재 비밀번호는 검사하지 않는다
///   (예전 규칙으로 만든 비밀번호일 수 있다)
/// - "변경"을 누르면 시트가 열린 채 [onSubmit]으로 서버에 요청한다. 처리하는 동안은 다시 누르거나 닫을 수 없고,
///   바뀌었을 때만 닫히며 true를 돌려준다. 실패하면 입력을 그대로 두고 이유를 보인다 (틀린 현재 비밀번호는 그 입력창 아래에)
///
/// [prefill]과 [submitOnOpen]은 갤러리와 테스트가 입력된 모습(오류 문구 등)을 서버 없이 보려는 것이다.
Future<bool> showChangePasswordSheet(
  BuildContext context, {
  required ChangePasswordSubmit onSubmit,
  ChangePasswordInput? prefill,
  bool submitOnOpen = false,
}) async {
  final changed = await showSmashSheet<bool>(
    context: context,
    title: '비밀번호 변경',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _ChangePasswordSheet(
      onSubmit: onSubmit,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
    ),
  );
  return changed ?? false;
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet({
    required this.onSubmit,
    this.prefill,
    this.submitOnOpen = false,
  });

  final ChangePasswordSubmit onSubmit;
  final ChangePasswordInput? prefill;
  final bool submitOnOpen;

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  late final _current = TextEditingController(text: widget.prefill?.current);
  late final _next = TextEditingController(text: widget.prefill?.next);
  late final _confirm = TextEditingController(text: widget.prefill?.confirm);
  String? _mismatch;
  String? _ruleError;
  bool _submitting = false;
  PasswordChangeResult? _failure;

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
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final ruleError = PasswordRule.errorOf(_next.text);
    if (ruleError != null) {
      setState(() {
        _ruleError = ruleError;
        _mismatch = null;
        _failure = null;
      });
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() {
        _mismatch = '새 비밀번호가 일치하지 않아요.';
        _failure = null;
      });
      return;
    }
    setState(() {
      _submitting = true;
      _failure = null;
    });
    final result = await widget.onSubmit(
      ChangePasswordInput(current: _current.text, next: _next.text),
    );
    if (!mounted) return;
    if (result != PasswordChangeResult.done) {
      setState(() {
        _submitting = false;
        _failure = result;
      });
      return;
    }
    TextInput.finishAutofillContext(); // 바뀐 비밀번호만 저장할지 묻는다
    Navigator.of(context).pop(true);
  }

  void _clearErrors() {
    if (_mismatch != null || _ruleError != null || _failure != null) {
      setState(() {
        _mismatch = null;
        _ruleError = null;
        _failure = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wrongPassword = _failure == PasswordChangeResult.wrongPassword;
    return SmashLeaveGuard(
      isDirty: () => false, // 처리하는 동안만 막는다
      busy: _submitting,
      busyMessage: '비밀번호를 변경하는 중이에요. 잠시만 기다려 주세요.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          top: SmashSpacing.sm,
          bottom: SmashSpacing.lg,
        ),
        child: AutofillGroup(
          // 바꾸지 않고 닫으면 기기가 새 비밀번호를 저장하지 않게 한다
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmashPasswordField(
                label: '현재 비밀번호',
                controller: _current,
                errorText: wrongPassword ? _failure!.message : null,
                enabled: !_submitting,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearErrors(),
              ),
              const SizedBox(height: 12),
              SmashPasswordField(
                label: '새 비밀번호',
                helper: AuthMessages.passwordRuleHelp,
                errorText: _ruleError,
                controller: _next,
                enabled: !_submitting,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearErrors(),
              ),
              const SizedBox(height: 12),
              SmashPasswordField(
                label: '새 비밀번호 확인',
                controller: _confirm,
                errorText: _mismatch,
                enabled: !_submitting,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                onChanged: (_) => _clearErrors(),
                onSubmitted: (_) => _submit(),
              ),
              if (_failure != null && !wrongPassword)
                Padding(
                  padding: const EdgeInsets.only(top: SmashSpacing.sm),
                  child: SmashInlineNotice(
                    message: _failure!.message!,
                    tone: SmashNoticeTone.danger,
                  ),
                ),
              const SizedBox(height: SmashSpacing.lg),
              SmashButton(
                label: '변경',
                isLoading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
              const SizedBox(height: SmashSpacing.sm),
              SmashButton(
                label: '취소',
                variant: SmashButtonVariant.secondary,
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 탈퇴 시트: 안내와 비밀번호 확인.
/// - "탈퇴"를 누르면 시트가 열린 채 [onSubmit]으로 서버에 요청한다. 처리하는 동안은 닫을 수 없고, 탈퇴했을 때만 닫히며 true를 돌려준다
/// - 실패하면 입력을 그대로 두고 이유를 보인다 (틀린 비밀번호는 입력창 아래에)
/// - 이 기기의 로그인 정보를 정리하는 일(`clearSessionAfterWithdrawal`)은 화면이 시트가 닫힌 뒤에 한다
///
/// [initialFailure]는 갤러리와 테스트가 오류가 보이는 모습을 서버 없이 보려는 것이다.
Future<bool> showWithdrawSheet(
  BuildContext context, {
  required Future<WithdrawResult> Function(String password) onSubmit,
  WithdrawResult? initialFailure,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '탈퇴',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) =>
        _WithdrawSheet(onSubmit: onSubmit, initialFailure: initialFailure),
  );
  return result == true;
}

class _WithdrawSheet extends StatefulWidget {
  const _WithdrawSheet({required this.onSubmit, this.initialFailure});
  final Future<WithdrawResult> Function(String password) onSubmit;
  final WithdrawResult? initialFailure;

  @override
  State<_WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends State<_WithdrawSheet> {
  final _password = TextEditingController();
  bool _submitting = false;
  bool _empty = false;
  late WithdrawResult? _failure = widget.initialFailure;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_password.text.isEmpty) {
      setState(() {
        _empty = true;
        _failure = null;
      });
      return;
    }
    setState(() {
      _submitting = true;
      _empty = false;
      _failure = null;
    });
    final result = await widget.onSubmit(_password.text);
    if (!mounted) return;
    if (result == WithdrawResult.done) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _failure = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wrongPassword = _failure == WithdrawResult.wrongPassword;
    return SmashLeaveGuard(
      isDirty: () => false, // 처리하는 동안만 막는다
      busy: _submitting,
      busyMessage: '탈퇴하는 중이에요. 잠시만 기다려 주세요.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(
          top: SmashSpacing.sm,
          bottom: SmashSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SmashLabel(
              '탈퇴하면 계정 정보와 알림 설정이 삭제되고 되돌릴 수 없어요.\n'
              '활동과 정산 기록은 이름 없이 남아요.\n\n'
              '계속하려면 비밀번호를 입력해 주세요.',
              style: SmashText.body,
            ),
            const SizedBox(height: SmashSpacing.md),
            SmashPasswordField(
              label: '비밀번호',
              controller: _password,
              errorText: _empty
                  ? '비밀번호를 입력해 주세요.'
                  : wrongPassword
                  ? _failure!.message
                  : null,
              enabled: !_submitting,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_empty || _failure != null) {
                  setState(() {
                    _empty = false;
                    _failure = null;
                  });
                }
              },
              onSubmitted: (_) => _submit(),
            ),
            if (_failure != null && !wrongPassword)
              Padding(
                padding: const EdgeInsets.only(top: SmashSpacing.sm),
                child: SmashInlineNotice(
                  message: _failure!.message!,
                  tone: SmashNoticeTone.danger,
                ),
              ),
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(
              label: '탈퇴',
              variant: SmashButtonVariant.danger,
              isLoading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '취소',
              variant: SmashButtonVariant.secondary,
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
