import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../availability/availability_messages.dart';
import '../../availability/availability_page.dart';
import '../../availability/availability_provider.dart';

/// 조가 아직 배정되지 않은 부원과 임원에게 홈 맨 위에 보이는 안내 카드: 가능 요일을 냈는지에 따라 4가지로 보인다.
///
/// - 확인 중: 단추 없이 조용한 자리 표시 (카드 높이가 크게 뛰지 않게 같은 높이로 잡는다)
/// - 안 냄: "가능 요일을 내 주세요" + "가능 요일 제출하기"
/// - 냄: "가능 요일을 냈어요" + 고른 조 수 + "수정하기" (조가 정해질 때까지 수정할 수 있다)
/// - 확인 실패: "안 냄"과 같은 카드에 "냈는지 확인하지 못했어요."와 "다시 시도"가 붙는다. 안 냈다고 단정하지 않는다
///
/// 홈에서 조가 없을 때만 그려지고(`user.groupId == null`), 그려질 때 내 가능 요일(`GET /me/availability`)을 받는다.
/// 당겨서 새로고침, 앱 복귀, 가능 요일 화면에서 돌아올 때, 제출 성공 때 다시 받는다.
/// 임원도 같은 카드와 화면으로 낸다 (서버가 역할을 검사하지 않는다). 조가 정해져서 조가 생기면 카드는 사라진다.
/// 홈 전체를 가리지 않는다: 조가 없어도 오늘의 활동이 있으면 아래에 이어서 보인다 (다른 조 활동에 타조참은 가능하다)
class NeedGroupNotice extends ConsumerStatefulWidget {
  const NeedGroupNotice({super.key});

  @override
  ConsumerState<NeedGroupNotice> createState() => _NeedGroupNoticeState();
}

class _NeedGroupNoticeState extends ConsumerState<NeedGroupNotice> {
  AvailabilitySummaryNotifier get _n =>
      ref.read(availabilitySummaryProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _n.load(silent: true);
    });
  }

  Future<void> _open() async {
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const AvailabilityPage()));
    if (mounted) _n.load(silent: true);
  }

  /// 확인 중: 움직이지 않는 자리 표시 (카드 높이가 뛰지 않게 내용과 같은 높이로 잡고, 깜빡이지 않는다)
  Widget _checking() => Semantics(
    container: true,
    label: AvailabilityMessages.cardChecking,
    child: const ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmashSkeleton(height: 28, width: 28, circle: true),
          SizedBox(height: SmashSpacing.sm),
          SmashSkeleton(height: 24, width: 180),
          SizedBox(height: SmashSpacing.xs),
          SmashSkeleton(height: 16),
          SizedBox(height: SmashSpacing.xs),
          SmashSkeleton(height: 16, width: 220),
          SizedBox(height: SmashSpacing.md),
          SmashSkeleton(height: 50),
        ],
      ),
    ),
  );

  Widget _content(AvailabilitySummary s) {
    final done = s.phase == SummaryPhase.ready && s.submitted;
    final failed = s.phase == SummaryPhase.failed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.groups_outlined, size: 28, color: SmashColors.brand),
        const SizedBox(height: SmashSpacing.sm),
        Semantics(
          header: true,
          child: SmashLabel(
            done
                ? AvailabilityMessages.cardDoneTitle
                : AvailabilityMessages.cardAskTitle,
            style: SmashText.heading,
          ),
        ),
        const SizedBox(height: SmashSpacing.xs),
        SmashLabel(
          done
              ? AvailabilityMessages.cardDoneBody(s.count!)
              : AvailabilityMessages.cardAskBody,
          style: SmashText.body.copyWith(color: SmashColors.textSecondary),
        ),
        if (failed) ...[
          const SizedBox(height: SmashSpacing.xs),
          Semantics(
            liveRegion: true,
            child: SmashLabel(
              AvailabilityMessages.cardCheckFailed,
              style: SmashText.caption.copyWith(color: SmashColors.warning),
            ),
          ),
        ],
        const SizedBox(height: SmashSpacing.md),
        SmashButton(
          label: done
              ? AvailabilityMessages.cardDoneButton
              : AvailabilityMessages.cardAskButton,
          variant: done
              ? SmashButtonVariant.secondary
              : SmashButtonVariant.primary,
          onPressed: _open,
        ),
        if (failed) ...[
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: AvailabilityMessages.cardRetry,
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: () => _n.load(),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(availabilitySummaryProvider);
    return SmashPanel(
      variant: SmashPanelVariant.tinted,
      child: summary.phase == SummaryPhase.checking
          ? _checking()
          : _content(summary),
    );
  }
}
