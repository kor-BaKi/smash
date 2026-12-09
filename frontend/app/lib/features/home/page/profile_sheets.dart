import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../auth/auth_messages.dart';
import '../../auth/password_rule.dart';
import '../provider/auth_provider.dart';

/// 비밀번호 변경 입력 (현재, 새, 새 확인). 확인을 누르면 [ChangePasswordInput]을 돌려주고 닫힌다.
/// 취소하거나 바깥을 눌러 닫으면 null이다 (옛 설정 화면과 같다: 닫힌 뒤에 화면이 서버에 요청한다).
class ChangePasswordInput {
  const ChangePasswordInput({
    required this.current,
    required this.next,
    this.confirm,
  });
  final String current;
  final String next;

  /// 새 비밀번호 확인 (대화상자를 미리 채울 때만 쓴다. 닫힐 때 돌려주는 값에서는 항상 [next]와 같다)
  final String? confirm;
}

/// 비밀번호 변경 시트 (아래에서 올라온다).
///
/// 입력이 있는 화면이라 대화상자가 아니라 시트다: 키보드가 올라오면 시트가 키보드 위로 올라가고, 내용과 버튼이
/// 함께 시트 안에서 스크롤되어 작은 화면(폭 320, 글자 2.0배)에서도 가려지거나 넘치지 않는다.
/// 입력 중에 실수로 닫혀 내용이 사라지지 않도록 바깥을 누르거나 끌어서는 닫히지 않고 "취소"로만 닫는다.
///
/// - 입력 규칙(S6b): 새 비밀번호가 서버 규칙(8자 이상, 영문과 숫자 포함, 특수문자는 선택, [PasswordRule])을 지키는지, 확인과 같은지를
///   서버에 보내기 전에 본다. 어기면 새 비밀번호 입력창 아래에 어떤 규칙인지 알리고 닫히지 않는다. 현재 비밀번호는 검사하지 않는다
///   (예전 규칙으로 만든 비밀번호일 수 있다)
/// - 키보드가 올라오면 대화상자가 키보드 위로 올라가고 내용은 안에서 스크롤된다
///
/// [prefill]과 [submitOnOpen]은 갤러리와 테스트가 입력된 모습(오류 문구 등)을 서버 없이 보려는 것이다.
Future<ChangePasswordInput?> showChangePasswordSheet(
  BuildContext context, {
  ChangePasswordInput? prefill,
  bool submitOnOpen = false,
}) {
  return showSmashSheet<ChangePasswordInput>(
    context: context,
    title: '비밀번호 변경',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) =>
        _ChangePasswordSheet(prefill: prefill, submitOnOpen: submitOnOpen),
  );
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet({this.prefill, this.submitOnOpen = false});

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

  void _submit() {
    final ruleError = PasswordRule.errorOf(_next.text);
    if (ruleError != null) {
      setState(() {
        _ruleError = ruleError;
        _mismatch = null;
      });
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() => _mismatch = '새 비밀번호가 일치하지 않아요.');
      return;
    }
    TextInput.finishAutofillContext();
    Navigator.of(
      context,
    ).pop(ChangePasswordInput(current: _current.text, next: _next.text));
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
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashPasswordField(
              label: '현재 비밀번호',
              controller: _current,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            SmashPasswordField(
              label: '새 비밀번호',
              helper: AuthMessages.passwordRuleHelp,
              errorText: _ruleError,
              controller: _next,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_mismatch != null || _ruleError != null) {
                  setState(() {
                    _mismatch = null;
                    _ruleError = null;
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            SmashPasswordField(
              label: '새 비밀번호 확인',
              controller: _confirm,
              errorText: _mismatch,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_mismatch != null) setState(() => _mismatch = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: SmashSpacing.lg),
            SmashButton(label: '변경', onPressed: _submit),
            const SizedBox(height: SmashSpacing.sm),
            SmashButton(
              label: '취소',
              variant: SmashButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 탈퇴 시트: 비밀번호를 다시 확인한다. 성공하면 true, 취소하면 false를 돌려준다. 입력이 있어서 비밀번호 변경처럼 시트다.
///
/// 옛 설정 화면과 같다: 바깥을 눌러도, 끌어도 닫히지 않고, 비밀번호가 비었으면 앱이 막고("비밀번호를 입력해 주세요."),
/// 요청하는 동안은 버튼이 눌러지지 않고 진행 표시가 보이며, 실패하면 서버(앱)가 돌려준 문구를 입력창 아래에 보인다.
/// 성공했을 때 이 기기의 로그인 정보를 정리하는 일(`clearSessionAfterWithdrawal`)은 화면이 대화상자가 닫힌 뒤에 한다.
///
/// [initialError]는 갤러리와 테스트가 오류 문구가 보이는 모습을 서버 없이 보려는 것이다.
Future<bool> showWithdrawSheet(
  BuildContext context,
  WidgetRef ref, {
  String? initialError,
}) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '탈퇴',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _WithdrawSheet(ref: ref, initialError: initialError),
  );
  return result == true;
}

class _WithdrawSheet extends StatefulWidget {
  const _WithdrawSheet({required this.ref, this.initialError});
  final WidgetRef ref;
  final String? initialError;

  @override
  State<_WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends State<_WithdrawSheet> {
  final _password = TextEditingController();
  bool _submitting = false;
  late String? _error = widget.initialError;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty) {
      setState(() => _error = '비밀번호를 입력해 주세요.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.ref
        .read(authProvider.notifier)
        .withdraw(_password.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = error;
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
            errorText: _error,
            enabled: !_submitting,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '탈퇴',
            variant: SmashButtonVariant.danger,
            isLoading: _submitting,
            onPressed: _submit,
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
    );
  }
}
