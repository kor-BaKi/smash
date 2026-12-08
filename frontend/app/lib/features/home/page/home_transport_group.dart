import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/radius.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../provider/auth_provider.dart';
import '../provider/transport_provider.dart';
import 'taxi_settlement_page.dart';

/// 활동 카드 안의 호차 영역 (응답한 사람의 카드에만 나온다).
///
/// | 상태 | 보이는 것 |
/// |---|---|
/// | 불러오는 중 | 자리 표시 (스크린리더는 "호차를 불러오고 있어요") |
/// | 불러오기 실패 | "호차를 불러오지 못했어요"와 "다시 시도" (같은 호차 조회를 다시 부른다. 새 서버 호출은 없다) |
/// | 배정 전 | 시계 아이콘과 "호차 배정을 기다리고 있어요" (중립 회색 면) |
/// | 배정됨 | 자동차 아이콘, "N호차", 인원수, 같은 호차 사람들의 이름표, "택시비 정산" 버튼 (연한 주색 면) |
///
/// 대기와 배정됨은 색뿐 아니라 아이콘과 문구가 다르다. 이 영역은 주색과 중립 회색만 쓴다 (투표색과 성공색을 쓰지 않는다).
/// 정산 화면(`TaxiSettlementPage`)으로 가는 버튼은 S3c에서 정산을 새로 만들 때까지 모양만 새 보조 알약 버튼이다.
class HomeTransportGroup extends ConsumerStatefulWidget {
  const HomeTransportGroup({super.key, required this.activityId});

  final int activityId;

  @override
  ConsumerState<HomeTransportGroup> createState() => _HomeTransportGroupState();
}

class _HomeTransportGroupState extends ConsumerState<HomeTransportGroup> {
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  void _load() {
    // 목록에서 만들어지자마자 화면 밖으로 나가 사라질 수 있다 (사라진 뒤에는 ref를 쓸 수 없다)
    if (!mounted) return;
    ref
        .read(transportByActivityProvider(widget.activityId).notifier)
        .loadGroups(widget.activityId);
  }

  /// 카드 안에 놓는 면
  Widget _box({required Color color, required Widget child}) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: SmashRadius.circular(SmashRadius.md),
    ),
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.all(SmashSpacing.md - 2),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authProvider).user?.id;
    if (userId == null) return const SizedBox();

    final state = ref.watch(transportByActivityProvider(widget.activityId));
    final myGroup = ref
        .read(transportByActivityProvider(widget.activityId).notifier)
        .findMyGroup(userId);

    if (myGroup == null) {
      if (state.isLoading) return const _TransportSkeleton();
      if (state.errorMessage != null) {
        return SmashInlineNotice(
          tone: SmashNoticeTone.warning,
          message: '호차를 불러오지 못했어요',
          actionLabel: '다시 시도',
          onAction: _load,
        );
      }
      return _box(
        color: SmashColors.background,
        child: const Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.schedule,
                size: 20,
                color: SmashColors.textSecondary,
              ),
            ),
            SizedBox(width: SmashSpacing.sm),
            Expanded(
              child: SmashLabel(
                '호차 배정을 기다리고 있어요',
                style: SmashText.caption,
              ),
            ),
          ],
        ),
      );
    }

    return _box(
      color: SmashColors.brandTintSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ExcludeSemantics(
                child: Icon(
                  Icons.directions_car,
                  size: 20,
                  color: SmashColors.brand,
                ),
              ),
              const SizedBox(width: SmashSpacing.sm),
              Flexible(
                child: SmashLabel(
                  '${myGroup.groupNumber}호차',
                  style: SmashText.bodyStrong,
                ),
              ),
              const SizedBox(width: SmashSpacing.sm),
              SmashBadge(label: '${myGroup.members.length}명'),
            ],
          ),
          const SizedBox(height: SmashSpacing.sm),
          Wrap(
            spacing: SmashSpacing.xs,
            runSpacing: SmashSpacing.xs,
            children: [
              for (final m in myGroup.members)
                SmashBadge(
                  label: m.name,
                  tone: m.userId == userId
                      ? SmashBadgeTone.info
                      : SmashBadgeTone.neutral,
                  showIcon: false,
                ),
            ],
          ),
          const SizedBox(height: SmashSpacing.md - 2),
          SmashButton(
            label: '택시비 정산',
            variant: SmashButtonVariant.secondary,
            size: SmashButtonSize.medium,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TaxiSettlementPage(
                  activityId: widget.activityId,
                  groupId: myGroup.groupId,
                  groupNumber: myGroup.groupNumber,
                  myUserId: userId,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 호차를 불러오는 동안의 자리 표시
class _TransportSkeleton extends StatelessWidget {
  const _TransportSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '호차를 불러오고 있어요',
      child: const ExcludeSemantics(
        child: SmashSkeletonPulse(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: SmashColors.background,
              borderRadius: BorderRadius.all(Radius.circular(SmashRadius.md)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(SmashSpacing.md - 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SmashSkeleton(width: 96, height: 20),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
