import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../provider/poll_provider.dart';

/// 갤러리와 테스트가 입력된 모습(입력 중, 오류 문구, 선택지 많음)을 서버 없이 보이려고 미리 넣는 값.
/// [submitOnOpen]이면 열자마자 등록을 눌러 본 것처럼 입력 확인을 한다 (서버에는 보내지 않는다: 입력 확인에서 걸리는 값만 쓴다)
class PollCreatePreset {
  const PollCreatePreset({
    this.title = '',
    this.description = '',
    this.options = const ['', ''],
    this.anonymous = false,
    this.hasDeadline = false,
    this.closedAt,
    this.sendNotification = true,
    this.submitOnOpen = false,
    this.closeTimeRejected = false,
    this.askLeaveOnOpen = false,
  });

  final String title;
  final String description;
  final List<String> options;
  final bool anonymous;
  final bool hasDeadline;
  final DateTime? closedAt;
  final bool sendNotification;
  final bool submitOnOpen;

  /// 서버가 마감 시각을 거절한(`INVALID_CLOSE_TIME`) 뒤의 모습을 서버 없이 본다
  final bool closeTimeRejected;

  /// 열자마자 뒤로 가기를 눌러 본 것처럼 "나갈까요?" 확인을 띄운다 (입력이 있는 상태에서)
  final bool askLeaveOnOpen;
}

/// 마감 시각 칸 근처에 보이는 문구
const pollCloseTimeRequired = '마감 시각을 골라 주세요.';
const pollCloseTimeRejected = '마감 시각은 지금보다 늦게 정해 주세요.';

/// 서버가 마감 시각이 지났다고 거절할 때 주는 오류 코드
const pollInvalidCloseTimeCode = 'INVALID_CLOSE_TIME';

/// 투표 만들기 (임원, 쌓이는 화면).
///
/// 입력 규칙은 예전 화면과 같다: 제목은 비면 안 되고, 선택지는 비어 있지 않은 것이 2개 이상이어야 하며(선택지는 2개부터 지울 수 없다),
/// 설명은 선택이다. 마감 시각은 "마감 시간 설정"을 켰을 때 고른 값을 보내고, 끄면 보내지 않는다(임원이 직접 종료).
/// 서버에 보내는 값(제목, 설명, 기명 여부, 마감 시각, 선택지, 알림 여부)도 그대로다.
/// 입력이 잘못되면 예전의 스낵바 대신 해당 입력창 아래에 알린다.
///
/// - **마감 시간 설정을 켰는데 시각이 비어 있으면** 등록하지 않고 마감 시각 칸 아래에 "마감 시각을 골라 주세요."를 알리며
///   그 칸이 보이도록 스크롤한다 (오류 문구는 스크린리더가 바로 읽는다). 스위치를 끄면 오류가 사라지고 마감 없이 등록된다
/// - **서버가 마감 시각을 거절하면**(`INVALID_CLOSE_TIME`) "마감 시각은 지금보다 늦게 정해 주세요."를 마감 시각 칸 아래에 보인다.
///   입력한 값(제목, 선택지, 기명 여부, 마감 시각)은 그대로 남는다. 기기 시계로 지난 시각을 미리 막지 않는다 (기준은 서버이다)
///
/// 키보드가 올라오면 입력창과 버튼이 키보드 위로 스크롤된다.
///
/// **입력 중 보호**: 입력이 빈 처음 상태에서 한 글자라도, 스위치 하나라도 바뀌었으면 뒤로 가기(상단 버튼, 안드로이드 뒤로 가기,
/// iOS 가장자리 밀기)에 "나갈까요? 작성 중인 내용이 사라져요" 확인이 뜬다 ("계속 작성하기"는 그대로, "나가기"는 나간다).
/// 입력이 없으면 바로 나가고, 등록에 성공하면 확인 없이 닫히며, 등록하는 중에는 나갈 수 없다 ([SmashLeaveGuard])
class PollCreatePage extends ConsumerStatefulWidget {
  const PollCreatePage({super.key, this.preset});

  final PollCreatePreset? preset;

  @override
  ConsumerState<PollCreatePage> createState() => _PollCreatePageState();
}

class _PollCreatePageState extends ConsumerState<PollCreatePage> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.preset?.title,
  );
  late final TextEditingController _descController = TextEditingController(
    text: widget.preset?.description,
  );
  late final List<TextEditingController> _optionControllers = [
    for (final text in widget.preset?.options ?? const ['', ''])
      TextEditingController(text: text),
  ];

  late bool _isAnonymous = widget.preset?.anonymous ?? false;
  late bool _hasDeadline = widget.preset?.hasDeadline ?? false;
  late bool _sendNotification = widget.preset?.sendNotification ?? true;
  late DateTime? _closedAt = widget.preset?.closedAt;

  String? _titleError;
  String? _optionsError;
  late String? _closedAtError = (widget.preset?.closeTimeRejected ?? false)
      ? pollCloseTimeRejected
      : null;

  /// 마감 시각 칸 (오류가 생기면 이 칸이 보이도록 스크롤한다)
  final _closedAtKey = GlobalKey();

  /// 서버의 마감 시각 거절을 마감 시각 칸 아래에 알렸는가 (그러면 일반 실패 안내는 보이지 않는다.
  /// 스위치를 꺼서 칸의 오류가 사라져도 지난 실패의 일반 안내가 대신 나타나지 않게 한다)
  late bool _closeRejectedShown = widget.preset?.closeTimeRejected ?? false;

  @override
  void initState() {
    super.initState();
    if (widget.preset?.submitOnOpen ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit(sendToServer: false);
      });
    }
    if (widget.preset?.askLeaveOnOpen ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

  /// 입력이 빈 처음 상태와 달라졌는가 (글자 하나, 선택지 추가, 스위치, 마감 시각 중 무엇이든)
  bool get _isDirty =>
      _titleController.text.isNotEmpty ||
      _descController.text.isNotEmpty ||
      _optionControllers.length != 2 ||
      _optionControllers.any((c) => c.text.isNotEmpty) ||
      _isAnonymous ||
      _hasDeadline ||
      _closedAt != null ||
      !_sendNotification;

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    for (final c in _optionControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _addOption() {
    setState(() => _optionControllers.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_optionControllers.length <= 2) return;
    setState(() {
      _optionControllers[index].dispose();
      _optionControllers.removeAt(index);
      _optionsError = null;
    });
  }

  /// 마감 시각을 고를 수 있는 범위: 오늘부터 2030년까지 (예전 화면과 같다. 오늘 안의 시각은 고를 수 있다)
  SmashDateTimeConstraints _deadlineConstraints() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    return SmashDateTimeConstraints(
      firstDate: today,
      lastDate: DateTime(2030, 12, 31),
      isSelectable: (value) => !value.isBefore(today),
      initialValue: DateTime(
        tomorrow.year,
        tomorrow.month,
        tomorrow.day,
        23,
        59,
      ),
    );
  }

  Future<void> _submit({bool sendToServer = true}) async {
    final title = _titleController.text.trim();
    final options = _optionControllers
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final titleError = title.isEmpty ? '제목을 입력해 주세요.' : null;
    final optionsError = options.length < 2 ? '선택지를 2개 이상 입력해 주세요.' : null;
    final closedAtError = _hasDeadline && _closedAt == null
        ? pollCloseTimeRequired
        : null;
    _closeRejectedShown = false;
    setState(() {
      _titleError = titleError;
      _optionsError = optionsError;
      _closedAtError = closedAtError;
    });
    if (titleError == null && optionsError == null && closedAtError != null) {
      _showClosedAtField();
    }
    if (titleError != null ||
        optionsError != null ||
        closedAtError != null ||
        !sendToServer) {
      return;
    }

    final success = await ref
        .read(pollProvider.notifier)
        .create(
          title: title,
          description: _descController.text.trim().isEmpty
              ? null
              : _descController.text.trim(),
          isAnonymous: _isAnonymous,
          closedAt: _hasDeadline && _closedAt != null
              ? _closedAt!.toIso8601String()
              : null,
          options: options,
          sendNotification: _sendNotification,
        );

    if (!mounted) return;
    if (success) {
      Navigator.of(context).pop();
    } else if (ref.read(pollProvider).createErrorCode ==
            pollInvalidCloseTimeCode &&
        _hasDeadline) {
      // 서버가 마감 시각을 거절했다: 입력은 그대로 두고 마감 시각 칸 아래에 알린다
      setState(() {
        _closedAtError = pollCloseTimeRejected;
        _closeRejectedShown = true;
      });
      _showClosedAtField();
    }
  }

  /// 마감 시각 칸이 화면에 보이게 스크롤한다 (키보드가 올라와 있어도 그 위에 보인다)
  void _showClosedAtField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _closedAtKey.currentContext;
      if (!mounted || context == null) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(pollProvider);
    final submitting = state.isSubmitting;
    final serverError = state.errorMessage;

    return Theme(
      data: SmashTheme.light(),
      child: SmashLeaveGuard(
        isDirty: () => _isDirty,
        changes: Listenable.merge([
          _titleController,
          _descController,
          ..._optionControllers,
        ]),
        busy: submitting,
        busyMessage: '투표를 등록하는 중이에요. 잠시만 기다려 주세요.',
        child: SmashScaffold(
          appBar: SmashAppBar(
            title: '투표 만들기',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          body: ListView(
            padding: const EdgeInsets.all(SmashSpacing.md),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              SmashTextField(
                label: '제목',
                hint: '투표 제목을 입력해 주세요',
                controller: _titleController,
                errorText: _titleError,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
              ),
              const SizedBox(height: SmashSpacing.md),
              SmashTextField(
                label: '설명 (선택)',
                hint: '투표에 대한 설명을 입력해 주세요',
                controller: _descController,
                maxLines: 3,
                minLines: 3,
                keyboardType: TextInputType.multiline,
              ),
              const SizedBox(height: SmashSpacing.lg),
              const Padding(
                padding: EdgeInsets.only(bottom: SmashSpacing.sm),
                child: SmashLabel('선택지', style: SmashText.heading),
              ),
              for (var i = 0; i < _optionControllers.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: SmashTextField(
                          label: '선택지 ${i + 1}',
                          hint: '선택지를 입력해 주세요',
                          controller: _optionControllers[i],
                          textInputAction: TextInputAction.next,
                          onChanged: (_) {
                            if (_optionsError != null) {
                              setState(() => _optionsError = null);
                            }
                          },
                        ),
                      ),
                      if (_optionControllers.length > 2)
                        Padding(
                          padding: const EdgeInsets.only(left: SmashSpacing.xs),
                          child: SmashIconButton(
                            icon: Icons.close,
                            semanticLabel: '선택지 ${i + 1} 지우기',
                            onPressed: () => _removeOption(i),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_optionsError != null) ...[
                SmashInlineNotice(
                  tone: SmashNoticeTone.danger,
                  message: _optionsError!,
                ),
                const SizedBox(height: SmashSpacing.sm),
              ],
              SmashButton(
                label: '선택지 추가',
                icon: Icons.add,
                variant: SmashButtonVariant.secondary,
                size: SmashButtonSize.medium,
                onPressed: _addOption,
              ),
              const SizedBox(height: SmashSpacing.lg),
              SmashPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: SmashSpacing.md,
                ),
                child: Column(
                  children: [
                    SmashSwitchRow(
                      label: '익명 투표',
                      description: '누가 무엇을 골랐는지 숨겨져요.',
                      value: _isAnonymous,
                      onChanged: (v) => setState(() => _isAnonymous = v),
                    ),
                    const Divider(height: 1),
                    SmashSwitchRow(
                      label: '마감 시간 설정',
                      description: '끄면 임원이 직접 종료해요.',
                      value: _hasDeadline,
                      onChanged: (v) => setState(() {
                        _hasDeadline = v;
                        // 끄면 마감 시각 오류는 사라지고 마감 없이 등록된다
                        if (!v) _closedAtError = null;
                      }),
                    ),
                    if (_hasDeadline) ...[
                      Padding(
                        key: _closedAtKey,
                        padding: const EdgeInsets.only(bottom: SmashSpacing.md),
                        child: SmashDateTimeField(
                          label: '마감 시각',
                          value: _closedAt,
                          errorText: _closedAtError,
                          constraints: _deadlineConstraints,
                          pickerTitle: '마감 시각',
                          onChanged: (choice) => setState(() {
                            _closedAt = choice.value;
                            _closedAtError = null;
                          }),
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    SmashSwitchRow(
                      label: '알림 보내기',
                      description: '전체 부원에게 새 투표 알림을 보내요.',
                      value: _sendNotification,
                      onChanged: (v) => setState(() => _sendNotification = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SmashSpacing.lg),
              // 마감 시각 거절은 마감 시각 칸 아래에 알린다 (칸이 보이지 않으면 일반 안내로 알린다)
              if (serverError != null &&
                  !(state.createErrorCode == pollInvalidCloseTimeCode &&
                      _closeRejectedShown)) ...[
                const SmashInlineNotice(
                  tone: SmashNoticeTone.danger,
                  message: '투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.',
                ),
                const SizedBox(height: SmashSpacing.md),
              ],
              SmashButton(
                label: '등록',
                isLoading: submitting,
                onPressed: submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
