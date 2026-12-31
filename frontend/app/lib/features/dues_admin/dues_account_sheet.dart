import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/format/bank_names.dart';
import '../settlement/settlement_math.dart' show accountInputFormatter;
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_widgets.dart';

/// 조 계좌 입력 시트: 은행, 계좌번호, 예금주를 받고 **저장 전에 한 번 더 보인다**.
/// 저장해서 닫히면 true. 실패는 시트 안에 문구로 남는다
Future<bool> showDuesAccountSheet(
  BuildContext context, {
  required DuesGroupAccount account,
  required Future<DuesWriteResult> Function(DuesAccountInput) onSubmit,
  DuesAccountInput? initialReview,
  DuesErrorKind? initialError,
}) async {
  final saved = await showSmashSheet<bool>(
    context: context,
    title: DuesAdminMessages.accountSheetTitle(account.groupLabel),
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _AccountSheet(
      account: account,
      onSubmit: onSubmit,
      initialReview: initialReview,
      initialError: initialError,
    ),
  );
  return saved ?? false;
}

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({
    required this.account,
    required this.onSubmit,
    this.initialReview,
    this.initialError,
  });

  final DuesGroupAccount account;
  final Future<DuesWriteResult> Function(DuesAccountInput) onSubmit;
  final DuesAccountInput? initialReview;
  final DuesErrorKind? initialError;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late final _number = TextEditingController(
    text:
        widget.initialReview?.accountNumber ??
        widget.account.accountNumber ??
        '',
  );
  late final _holder = TextEditingController(
    text:
        widget.initialReview?.accountHolder ??
        widget.account.accountHolder ??
        '',
  );
  late final _changes = Listenable.merge([_number, _holder]);

  /// 목록의 이름과 똑같을 때만 골라져 있다. 다르게 적힌 은행은 다시 고르게 한다
  late final String? _savedBank = _inList(widget.account.bankName);
  late String? _bank = widget.initialReview?.bankName ?? _savedBank;
  late DuesAccountInput? _review = widget.initialReview;
  late DuesErrorKind? _error = widget.initialError;
  bool _showErrors = false;
  bool _busy = false;

  static String? _inList(String? name) =>
      koreanBanks.any((b) => b.name == name) ? name : null;

  @override
  void dispose() {
    _number.dispose();
    _holder.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _bank != _savedBank ||
      _number.text != (widget.account.accountNumber ?? '') ||
      _holder.text.trim() != (widget.account.accountHolder ?? '');

  bool get _numberOk => isDuesAccountNumber(_number.text);
  bool get _holderOk => _holder.text.trim().isNotEmpty;

  void _toReview() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_bank == null || !_numberOk || !_holderOk) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() {
      _error = null;
      _review = DuesAccountInput(
        bankName: _bank!,
        accountNumber: _number.text,
        accountHolder: _holder.text.trim(),
      );
    });
  }

  Future<void> _submit() async {
    final input = _review;
    if (_busy || input == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.onSubmit(input);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = result.error;
    });
  }

  List<Widget> _form() {
    final saved = widget.account.bankName;
    return [
      SmashSelectField<String>(
        label: DuesAdminMessages.bankLabel,
        value: _bank,
        options: [
          for (final b in koreanBanks)
            SmashOption(value: b.name, label: b.name),
        ],
        onChanged: (v) => setState(() => _bank = v),
        helper: saved != null && _bank == null
            ? DuesAdminMessages.bankAgain(saved)
            : null,
        errorText: _showErrors && _bank == null
            ? DuesAdminMessages.bankRequired
            : null,
      ),
      const SizedBox(height: SmashSpacing.md),
      SmashTextField(
        label: DuesAdminMessages.numberLabel,
        controller: _number,
        helper: DuesAdminMessages.numberHelper,
        // 하이픈까지 칠 수 있는 숫자 자판
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        inputFormatters: [accountInputFormatter],
        maxLength: 30,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        errorText: _showErrors && !_numberOk
            ? DuesAdminMessages.numberInvalid
            : null,
      ),
      const SizedBox(height: SmashSpacing.md),
      SmashTextField(
        label: DuesAdminMessages.holderLabel,
        controller: _holder,
        maxLength: 30,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        errorText: _showErrors && !_holderOk
            ? DuesAdminMessages.holderRequired
            : null,
      ),
      const SizedBox(height: SmashSpacing.lg),
      SmashButton(label: DuesAdminMessages.accountReview, onPressed: _toReview),
    ];
  }

  List<Widget> _confirm(DuesAccountInput input) => [
    Semantics(
      header: true,
      child: SmashLabel(
        DuesAdminMessages.accountReviewTitle,
        style: SmashText.bodyStrong,
      ),
    ),
    const SizedBox(height: SmashSpacing.md),
    DuesAccountText(
      bankName: input.bankName,
      accountNumber: input.accountNumber,
      accountHolder: input.accountHolder,
    ),
    const SmashInlineNotice(
      message: DuesAdminMessages.accountReviewNote,
      tone: SmashNoticeTone.warning,
    ),
    if (_error != null) ...[
      const SizedBox(height: SmashSpacing.sm),
      SmashInlineNotice(
        message: DuesAdminMessages.accountError(_error!),
        tone: SmashNoticeTone.danger,
      ),
    ],
    const SizedBox(height: SmashSpacing.md),
    SmashButton(
      label: DuesAdminMessages.accountSubmit,
      isLoading: _busy,
      onPressed: _submit,
    ),
    const SizedBox(height: SmashSpacing.sm),
    SmashButton(
      label: DuesAdminMessages.accountBack,
      variant: SmashButtonVariant.secondary,
      onPressed: _busy ? null : () => setState(() => _review = null),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final review = _review;
    return SmashLeaveGuard(
      isDirty: () => _dirty,
      changes: _changes,
      busy: _busy,
      busyMessage: DuesAdminMessages.saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: review == null ? _form() : _confirm(review),
      ),
    );
  }
}
