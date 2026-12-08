import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../provider/activity_provider.dart';

/// 갤러리와 테스트가 시트 안의 상태(서버에 보내는 중인 값, 실패 문구)를 서버 없이 보이려고 미리 넣는 값
class TravelSheetPreset {
  const TravelSheetPreset({this.pending, this.error});

  final String? pending;
  final String? error;
}

/// 이동 방법을 고르는 시트를 연다. 고른 뒤 서버에 반영되면 닫히고, "나중에 정할게요"로 닫으면 아무것도 보내지 않는다.
///
/// - 값과 호출은 예전과 같다: 같이 가요 = TOGETHER, 따로 가요 = ALONE, PATCH travel-type. 고르면 카드의 값이 먼저 바뀌고
///   (낙관적 갱신) 실패하면 되돌아간다 (`ActivityNotifier.updateTravelType`)
/// - 고르는 동안 시트는 서버 응답을 기다리며 열려 있다. 응답이 오면 닫히고, 실패하면 시트 안에 알리고 다시 고르거나 나중에 정할 수 있다
/// - 바깥을 누르거나 끌어서는 닫히지 않는다. 닫는 길은 "나중에 정할게요"(그리고 안드로이드의 뒤로 가기)이다.
///   정하지 않고 닫으면 이동 방법은 비어 있고, 카드의 "정하기"로 다시 열 수 있다
/// - 마감과 상관없이 열 수 있다 (서버도 마감 뒤에 바꿀 수 있게 둔다)
Future<void> showTravelTypeSheet(
  BuildContext context, {
  required int activityId,
  TravelSheetPreset? preset,
}) {
  return showSmashSheet<void>(
    context: context,
    title: '이동 방법을 골라 주세요',
    isDismissible: false,
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => _TravelSheet(activityId: activityId, preset: preset),
  );
}

/// 선택지: (서버 값, 버튼 글자, 한 줄 설명)
const _options = <(String, String, String)>[
  ('TOGETHER', '같이 가요', '정문에서 함께 이동해요'),
  ('ALONE', '따로 가요', '각자 이동해요'),
];

class _TravelSheet extends ConsumerStatefulWidget {
  const _TravelSheet({required this.activityId, this.preset});

  final int activityId;
  final TravelSheetPreset? preset;

  @override
  ConsumerState<_TravelSheet> createState() => _TravelSheetState();
}

class _TravelSheetState extends ConsumerState<_TravelSheet> {
  /// 서버에 보내는 중인 값
  late String? _pending = widget.preset?.pending;
  late String? _error = widget.preset?.error;

  Future<void> _choose(String value) async {
    if (_pending != null) return;
    setState(() {
      _pending = value;
      _error = null;
    });
    final failure = await ref
        .read(activityProvider.notifier)
        .updateTravelType(widget.activityId, value, announce: false);
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _pending = null;
      _error = failure.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 이미 정한 값 (카드가 보이는 값과 같다)
    final current = ref.watch(
      activityProvider.select(
        (s) => s.activities
            .where((a) => a.activityId == widget.activityId)
            .firstOrNull
            ?.myParticipation
            ?.travelType,
      ),
    );
    final busy = _pending != null;

    return PopScope(
      // 서버에 보내는 동안은 닫히지 않는다
      canPop: !busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SmashLabel('정문에서 함께 이동할까요?', style: SmashText.body),
          const SizedBox(height: SmashSpacing.lg),
          for (final (value, label, description) in _options) ...[
            _Option(
              value: value,
              label: label,
              description: description,
              chosen: current == value,
              loading: _pending == value,
              locked: busy,
              onPressed: () => _choose(value),
            ),
            const SizedBox(height: SmashSpacing.md),
          ],
          if (_error != null) ...[
            SmashInlineNotice(tone: SmashNoticeTone.warning, message: _error!),
            const SizedBox(height: SmashSpacing.md),
          ],
          SmashButton(
            label: '나중에 정할게요',
            variant: SmashButtonVariant.text,
            size: SmashButtonSize.medium,
            onPressed: busy ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// 알약 버튼과 한 줄 설명. 이미 정한 값은 체크 아이콘과 "지금 정한 방법이에요" 문구로도 알린다 (색만으로 구분하지 않는다)
class _Option extends StatelessWidget {
  const _Option({
    required this.value,
    required this.label,
    required this.description,
    required this.chosen,
    required this.loading,
    required this.locked,
    required this.onPressed,
  });

  final String value;
  final String label;
  final String description;
  final bool chosen;
  final bool loading;
  final bool locked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashButton(
          label: label,
          icon: chosen ? Icons.check : null,
          variant: chosen
              ? SmashButtonVariant.primary
              : SmashButtonVariant.secondary,
          isLoading: loading,
          semanticLabel: chosen ? '$label, 지금 정한 방법' : label,
          onPressed: locked ? null : onPressed,
        ),
        const SizedBox(height: SmashSpacing.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
          child: SmashLabel(
            chosen ? '$description · 지금 정한 방법이에요' : description,
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
