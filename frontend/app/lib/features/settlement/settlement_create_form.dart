import 'package:flutter/material.dart';

import '../../core/design/colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/design/typography.dart';
import '../home/model/transport_model.dart';
import 'settlement_math.dart';
import 'settlement_provider.dart';
import 'settlement_widgets.dart';

/// 갤러리와 테스트가 등록 화면의 입력, 확인 시트, 확인창을 서버 없이 보려고 미리 넣는 값
class SettlementPagePreset {
  const SettlementPagePreset({
    this.total = '',
    this.bank = '',
    this.customBank = false,
    this.account = '',
    this.notify = true,
    this.submitOnOpen = false,
    this.openConfirm = false,
    this.askLeaveOnOpen = false,
    this.openDeleteConfirm = false,
    this.snack,
  });

  /// 총액 입력칸의 글자 (예: "12,000")
  final String total;

  /// 고른 은행 (칩) 또는 직접 입력한 은행 이름 ([customBank])
  final String bank;
  final bool customBank;
  final String account;
  final bool notify;

  /// 열자마자 "등록하기"를 눌러 입력 확인을 한다 (서버에는 보내지 않는다)
  final bool submitOnOpen;

  /// 열자마자 등록 확인 시트를 연다
  final bool openConfirm;

  /// 열자마자 뒤로 가기를 눌러 "나갈까요?" 확인을 띄운다
  final bool askLeaveOnOpen;

  /// 결제자 화면에서 열자마자 삭제 확인창을 연다
  final bool openDeleteConfirm;

  /// 열자마자 보이는 안내 (갤러리용)
  final String? snack;
}

/// 정산 등록 화면 (정산이 아직 없을 때): 호차와 탑승자, 안내, 총액, 은행, 계좌번호, 알림, 등록.
///
/// - 입력은 앱이 먼저 검증한다 (서버는 0원과 빈 값을 막지 않는다): 총액 1원 이상 [SettlementMath.maxTotal]원 이하,
///   은행 필수, 계좌번호는 숫자와 하이픈에 숫자 8~20자리
/// - 1인당 금액은 "약 N원"으로 미리 보여 준다. 서버와 같은 계산(총액 ÷ 탑승자 수, 내림)이다
/// - 등록 전에 확인 시트를 거친다. 등록 중에는 입력과 버튼이 잠기고 나갈 수 없다 ([SmashLeaveGuard])
class SettlementCreateForm extends StatefulWidget {
  const SettlementCreateForm({
    super.key,
    required this.group,
    required this.submitting,
    required this.onSubmit,
    this.preset,
  });

  final TransportGroupInfo group;
  final bool submitting;

  /// 확인 시트에서 등록을 누르면 부른다
  final Future<void> Function(SettlementInput input) onSubmit;
  final SettlementPagePreset? preset;

  @override
  State<SettlementCreateForm> createState() => _SettlementCreateFormState();
}

class _SettlementCreateFormState extends State<SettlementCreateForm> {
  late final _total = TextEditingController(text: widget.preset?.total);
  late final _customBank = TextEditingController(
    text: (widget.preset?.customBank ?? false) ? widget.preset?.bank : '',
  );
  late final _account = TextEditingController(text: widget.preset?.account);
  late String? _chipBank = (widget.preset?.customBank ?? false)
      ? null
      : (widget.preset?.bank.isEmpty ?? true)
      ? null
      : widget.preset!.bank;
  late bool _custom = widget.preset?.customBank ?? false;
  late bool _notify = widget.preset?.notify ?? true;

  String? _totalError;
  String? _bankError;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    final preset = widget.preset;
    if (preset?.submitOnOpen ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _validate();
      });
    }
    if (preset?.openConfirm ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
    if (preset?.askLeaveOnOpen ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

  @override
  void dispose() {
    _total.dispose();
    _customBank.dispose();
    _account.dispose();
    super.dispose();
  }

  String get _bank => _custom ? _customBank.text.trim() : (_chipBank ?? '');

  int get _people => widget.group.members.length;

  /// 처음 상태(빈 입력, 알림 켬)와 달라졌는가
  bool get _isDirty =>
      _total.text.isNotEmpty ||
      _account.text.isNotEmpty ||
      _chipBank != null ||
      _custom ||
      _customBank.text.isNotEmpty ||
      !_notify;

  bool _validate() {
    final totalError = SettlementMath.validateTotal(_total.text);
    final bankError = SettlementMath.validateBank(_bank, custom: _custom);
    final accountError = SettlementMath.validateAccount(_account.text);
    setState(() {
      _totalError = totalError;
      _bankError = bankError;
      _accountError = accountError;
    });
    return totalError == null && bankError == null && accountError == null;
  }

  Future<void> _submit() async {
    if (widget.submitting) return;
    if (!_validate()) return;
    final input = SettlementInput(
      totalAmount: SettlementMath.parseAmount(_total.text)!,
      bank: _bank,
      account: _account.text.trim(),
      notify: _notify,
    );
    final confirmed = await showSettlementConfirmSheet(
      context,
      input: input,
      people: _people,
    );
    if (confirmed == true && mounted) await widget.onSubmit(input);
  }

  Widget _estimate() {
    final total = SettlementMath.parseAmount(_total.text);
    final people = _people;
    if (total == null || total < 1) {
      return SmashLabel(
        '총액을 입력하면 1인당 금액을 계산해 보여 드려요.',
        style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
      );
    }
    final per = SettlementMath.perPerson(total, people);
    final leftover = SettlementMath.leftover(total, people);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmashLabel(
          '1인당 약 ${SettlementMath.won(per)}',
          style: tabular(SmashText.heading),
        ),
        const SizedBox(height: 2),
        SmashLabel(
          '총액을 결제자를 포함한 탑승자 $people명으로 나눈 금액이에요.',
          style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
        ),
        if (leftover > 0)
          SmashLabel(
            '나누어떨어지지 않아 내림해요.',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.submitting;
    return SmashLeaveGuard(
      isDirty: () => _isDirty,
      changes: Listenable.merge([_total, _customBank, _account]),
      busy: locked,
      busyMessage: '정산을 등록하는 중이에요. 잠시만 기다려 주세요.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashLabel(
                  '${widget.group.groupNumber}호차 탑승자 $_people명',
                  style: SmashText.heading,
                ),
                const SizedBox(height: SmashSpacing.sm),
                Wrap(
                  spacing: SmashSpacing.xs,
                  runSpacing: SmashSpacing.xs,
                  children: [
                    for (final m in widget.group.members)
                      SmashBadge(
                        label: m.shownName,
                        tone: SmashBadgeTone.neutral,
                        showIcon: false,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: SmashSpacing.md),
          const SmashInlineNotice(
            tone: SmashNoticeTone.info,
            message: '택시비를 낸 사람이 등록해 주세요. 등록한 사람이 결제자가 되어 나머지 탑승자에게 송금을 요청해요.',
          ),
          const SizedBox(height: SmashSpacing.lg),
          SmashTextField(
            label: '택시비 총액',
            hint: '예: 12,000',
            controller: _total,
            enabled: !locked,
            errorText: _totalError,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: const [ThousandsInputFormatter()],
            suffix: const SizedBox(
              width: 48,
              child: Center(child: SmashLabel('원', style: SmashText.body)),
            ),
            onChanged: (_) {
              if (_totalError != null) setState(() => _totalError = null);
              setState(() {});
            },
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashPanel(variant: SmashPanelVariant.tinted, child: _estimate()),
          const SizedBox(height: SmashSpacing.lg),
          const Padding(
            padding: EdgeInsets.only(bottom: SmashSpacing.sm),
            child: SmashLabel('입금 받을 은행', style: SmashText.bodyStrong),
          ),
          Wrap(
            spacing: SmashSpacing.xs,
            runSpacing: SmashSpacing.xs,
            children: [
              for (final bank in SettlementMath.banks)
                SmashChip(
                  label: bank,
                  selected: !_custom && _chipBank == bank,
                  onPressed: locked
                      ? null
                      : () => setState(() {
                          _custom = false;
                          _chipBank = bank;
                          _bankError = null;
                        }),
                ),
              SmashChip(
                label: '직접 입력',
                selected: _custom,
                icon: Icons.edit_outlined,
                onPressed: locked
                    ? null
                    : () => setState(() {
                        _custom = true;
                        _chipBank = null;
                        _bankError = null;
                      }),
              ),
            ],
          ),
          if (_custom) ...[
            const SizedBox(height: SmashSpacing.sm),
            SmashTextField(
              label: '은행 이름',
              controller: _customBank,
              enabled: !locked,
              errorText: _bankError,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_bankError != null) setState(() => _bankError = null);
              },
            ),
          ] else if (_bankError != null) ...[
            const SizedBox(height: SmashSpacing.xs),
            SmashInlineNotice(
              tone: SmashNoticeTone.danger,
              message: _bankError!,
            ),
          ],
          const SizedBox(height: SmashSpacing.md),
          SmashTextField(
            label: '계좌번호',
            hint: '숫자와 하이픈(-)만 쓸 수 있어요',
            controller: _account,
            enabled: !locked,
            errorText: _accountError,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [accountInputFormatter],
            onChanged: (_) {
              if (_accountError != null) setState(() => _accountError = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashPanel(
            padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
            child: SmashSwitchRow(
              label: '탑승자에게 알림 보내기',
              description: '송금을 부탁하는 알림을 보내요. 끄면 알림 없이 정산만 등록돼요.',
              value: _notify,
              onChanged: locked ? null : (v) => setState(() => _notify = v),
            ),
          ),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '등록하기',
            isLoading: locked,
            onPressed: locked ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// 등록 전 확인 시트: 보내는 값을 한눈에 보이고, 등록한 뒤에는 고칠 수 없다고 알린다. 등록을 고르면 true
Future<bool?> showSettlementConfirmSheet(
  BuildContext context, {
  required SettlementInput input,
  required int people,
}) {
  final per = SettlementMath.perPerson(input.totalAmount, people);
  final leftover = SettlementMath.leftover(input.totalAmount, people);
  return showSmashSheet<bool>(
    context: context,
    title: '이대로 등록할까요?',
    builder: (sheetContext) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SmashSpacing.lg,
        SmashSpacing.sm,
        SmashSpacing.lg,
        SmashSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettlementInfoRow(
            label: '택시비 총액',
            value: SettlementMath.won(input.totalAmount),
            strong: true,
          ),
          SettlementInfoRow(label: '탑승자', value: '$people명 (결제자 포함)'),
          SettlementInfoRow(
            label: '1인당 금액',
            value: SettlementMath.won(per),
            strong: true,
          ),
          if (leftover > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: SmashSpacing.xs),
              child: SmashLabel(
                '나누어떨어지지 않아 내림해요.',
                style: SmashText.caption.copyWith(
                  color: SmashColors.textSecondary,
                ),
              ),
            ),
          SettlementInfoRow(
            label: '입금 계좌',
            value: '${input.bank} ${input.account}',
          ),
          SettlementInfoRow(
            label: '알림',
            value: input.notify ? '탑승자에게 보내요' : '보내지 않아요',
          ),
          const SizedBox(height: SmashSpacing.md),
          const SmashInlineNotice(
            tone: SmashNoticeTone.warning,
            message: '등록한 뒤에는 고칠 수 없어요. 잘못 등록했다면 삭제하고 다시 등록해야 해요.',
          ),
          const SizedBox(height: SmashSpacing.lg),
          SmashButton(
            label: '등록하기',
            onPressed: () => Navigator.of(sheetContext).pop(true),
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '돌아가기',
            variant: SmashButtonVariant.secondary,
            onPressed: () => Navigator.of(sheetContext).pop(false),
          ),
        ],
      ),
    ),
  );
}
