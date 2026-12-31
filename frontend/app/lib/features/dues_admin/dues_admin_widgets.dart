import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../free_period_admin/free_period_models.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';

/// 기간 "12월 1일 (화) ~ 12월 31일 (목)". 좁으면 날짜 단위로 줄이 바뀐다
class DuesPeriodText extends StatelessWidget {
  const DuesPeriodText({
    super.key,
    required this.start,
    required this.end,
    required this.today,
    this.style = SmashText.body,
  });

  final DateTime start;
  final DateTime end;
  final DateTime today;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    label: duesSpokenPeriod(start, end, today),
    excludeSemantics: true,
    child: Wrap(
      spacing: SmashSpacing.xs,
      children: [
        SmashLabel(periodDateText(start, today), style: style),
        SmashLabel('~', style: style),
        SmashLabel(periodDateText(end, today), style: style),
      ],
    ),
  );
}

/// 납부 상태 알약 (납부 예정, 걷는 중, 기한 지남)
class DuesPayBadge extends StatelessWidget {
  const DuesPayBadge(this.phase, {super.key});

  final DuesPayPhase phase;

  @override
  Widget build(BuildContext context) => SmashBadge(
    label: DuesAdminMessages.payPhase(phase),
    tone: switch (phase) {
      DuesPayPhase.before => SmashBadgeTone.neutral,
      DuesPayPhase.collecting => SmashBadgeTone.info,
      DuesPayPhase.overdue => SmashBadgeTone.warning,
    },
  );
}

/// 작은 이름표와 그 아래의 값. 스크린리더는 한 번에 읽는다
class DuesFact extends StatelessWidget {
  const DuesFact({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmashLabel(
            label,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          child,
        ],
      ),
    ),
  );
}

/// 회차의 이름, 활동 기간, 납부 기간 (상세와 확인 시트가 함께 쓴다). 상태 알약은 각 기간의 아래에 붙는다
class DuesRoundFacts extends StatelessWidget {
  const DuesRoundFacts({
    super.key,
    required this.name,
    required this.start,
    required this.end,
    required this.due,
    required this.today,
    this.payStart,
    this.stage,
    this.payPhase,
  });

  final String name;
  final DateTime start;
  final DateTime end;
  final DateTime? payStart;
  final DateTime due;
  final DateTime today;
  final DuesRoundStage? stage;
  final DuesPayPhase? payPhase;

  Widget _with(Widget value, Widget? badge) => badge == null
      ? value
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            value,
            const SizedBox(height: SmashSpacing.xs),
            badge,
          ],
        );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SmashLabel(name, style: SmashText.heading),
      const SizedBox(height: SmashSpacing.md),
      DuesFact(
        label: DuesAdminMessages.periodLabel,
        child: _with(
          DuesPeriodText(start: start, end: end, today: today),
          stage == null
              ? null
              : SmashBadge(label: DuesAdminMessages.stage(stage!)),
        ),
      ),
      DuesFact(
        label: payStart == null
            ? DuesAdminMessages.dueLabel
            : DuesAdminMessages.payPeriodLabel,
        child: _with(
          payStart == null
              ? SmashLabel(periodDateText(due, today), style: SmashText.body)
              : DuesPeriodText(start: payStart!, end: due, today: today),
          payPhase == null ? null : DuesPayBadge(payPhase!),
        ),
      ),
    ],
  );
}

/// 요일 하나의 횟수와 금액 한 줄. 좁거나 글자가 크면 금액이 아래 줄로 내려간다
class DuesAmountLine extends StatelessWidget {
  const DuesAmountLine({
    super.key,
    required this.day,
    required this.count,
    required this.amount,
    this.custom = false,
  });

  final DuesDay day;
  final int count;
  final int amount;
  final bool custom;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: SmashSpacing.sm,
      children: [
        Wrap(
          spacing: SmashSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SmashLabel(day.label, style: SmashText.bodyStrong),
            SmashLabel(
              DuesAdminMessages.times(count),
              style: SmashText.tabular(
                SmashText.body.copyWith(color: SmashColors.textSecondary),
              ),
            ),
            if (custom)
              const SmashBadge(
                label: DuesAdminMessages.customBadge,
                tone: SmashBadgeTone.info,
              ),
          ],
        ),
        SmashLabel(
          DuesAdminMessages.won(amount),
          style: SmashText.tabular(SmashText.bodyStrong),
        ),
      ],
    ),
  );
}

/// 계좌의 은행, 계좌번호, 예금주. 번호는 원래 값 그대로 보이고, 하이픈 뒤나 네 자리마다 줄만 바뀔 수 있다
class DuesAccountText extends StatelessWidget {
  const DuesAccountText({
    super.key,
    required this.bankName,
    required this.accountNumber,
    required this.accountHolder,
  });

  final String bankName;
  final String accountNumber;
  final String accountHolder;

  static final _piece = RegExp(r'[0-9]{1,4}-?|-');

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DuesFact(
        label: DuesAdminMessages.bankLabel,
        child: SmashLabel(bankName, style: SmashText.bodyStrong),
      ),
      DuesFact(
        label: DuesAdminMessages.numberLabel,
        child: Semantics(
          label: accountNumber,
          excludeSemantics: true,
          child: Wrap(
            children: [
              for (final m in _piece.allMatches(accountNumber))
                SmashLabel(
                  m[0]!,
                  style: SmashText.tabular(SmashText.bodyStrong),
                ),
            ],
          ),
        ),
      ),
      DuesFact(
        label: DuesAdminMessages.holderLabel,
        child: SmashLabel(accountHolder, style: SmashText.bodyStrong),
      ),
    ],
  );
}

/// 화면 자리를 잡아 두는 뼈대
class DuesSkeleton extends StatelessWidget {
  const DuesSkeleton({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.sm),
            SmashSkeleton(height: 56),
          ],
        ),
      ),
    ),
  );
}

/// 확인 시트: 내용을 다시 보이고, 확인하면 시트 안에서 처리한다.
/// - 성공하면 결과를 돌려주며 닫힌다. [closeOn]의 실패도 시트를 닫고 돌려준다 (화면이 최신 상태를 다시 보여야 하는 경우)
/// - 그 밖의 실패는 시트 안에 문구로 남는다. 결과를 모르면 같은 요청을 다시 보내는 단추를 없앤다
/// - 처리 중에는 닫을 수 없다. 그냥 닫으면 null
Future<DuesWriteResult?> showDuesConfirmSheet(
  BuildContext context, {
  required String title,
  required List<Widget> children,
  required String confirmLabel,
  required String cancelLabel,
  required String busyMessage,
  required Future<DuesWriteResult> Function() onConfirm,
  required String Function(DuesErrorKind) errorText,
  Set<DuesErrorKind> closeOn = const {},
  bool danger = false,
  DuesErrorKind? initialError,
}) => showSmashSheet<DuesWriteResult>(
  context: context,
  title: title,
  isDismissible: false,
  enableDrag: false,
  builder: (_) => _ConfirmBody(
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    busyMessage: busyMessage,
    onConfirm: onConfirm,
    errorText: errorText,
    closeOn: closeOn,
    danger: danger,
    initialError: initialError,
    children: children,
  ),
);

class _ConfirmBody extends StatefulWidget {
  const _ConfirmBody({
    required this.children,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.busyMessage,
    required this.onConfirm,
    required this.errorText,
    required this.closeOn,
    required this.danger,
    required this.initialError,
  });

  final List<Widget> children;
  final String confirmLabel;
  final String cancelLabel;
  final String busyMessage;
  final Future<DuesWriteResult> Function() onConfirm;
  final String Function(DuesErrorKind) errorText;
  final Set<DuesErrorKind> closeOn;
  final bool danger;
  final DuesErrorKind? initialError;

  @override
  State<_ConfirmBody> createState() => _ConfirmBodyState();
}

class _ConfirmBodyState extends State<_ConfirmBody> {
  bool _busy = false;
  late DuesErrorKind? _error = widget.initialError;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.onConfirm();
    if (!mounted) return;
    if (result.ok || widget.closeOn.contains(result.error)) {
      Navigator.of(context).pop(result);
      return;
    }
    setState(() {
      _busy = false;
      _error = result.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return SmashLeaveGuard(
      isDirty: () => false,
      busy: _busy,
      busyMessage: widget.busyMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ...widget.children,
          if (error != null) ...[
            const SizedBox(height: SmashSpacing.sm),
            SmashInlineNotice(
              message: widget.errorText(error),
              tone: SmashNoticeTone.danger,
            ),
          ],
          const SizedBox(height: SmashSpacing.md),
          if (error != DuesErrorKind.unknownOutcome) ...[
            SmashButton(
              label: widget.confirmLabel,
              variant: widget.danger
                  ? SmashButtonVariant.danger
                  : SmashButtonVariant.primary,
              isLoading: _busy,
              onPressed: _confirm,
            ),
            const SizedBox(height: SmashSpacing.sm),
          ],
          SmashButton(
            label: widget.cancelLabel,
            variant: SmashButtonVariant.secondary,
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
