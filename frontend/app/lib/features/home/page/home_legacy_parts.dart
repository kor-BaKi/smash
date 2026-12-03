import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/radius.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../provider/activity_provider.dart';
import '../provider/auth_provider.dart';
import '../provider/transport_provider.dart';
import 'taxi_settlement_page.dart';

/// 홈 탭 안에서 새로 만들기 전까지 임시로 남겨 둔 조각들. D4에서 **모양만** 새 디자인(흰 카드, 중립 회색, 알약 버튼)으로
/// 바꿨다. 기능과 서버 호출, 문구는 그대로다 (문구는 옛 말투를 그대로 둔다: 그래서 이 파일은 문구 지킴이 대상이 아니다).
///
/// - [showLegacyTravelTypeDialog]: 이동 방법 선택 대화상자. S3b-2에서 카드 안의 선택으로 바꾸고 지운다
/// - [LegacyTransportGroup]: 내 호차와 택시비 정산 진입. S3b-2(호차)와 S3c(정산)에서 바꾸고 지운다
/// 옛 투표 카드는 D4에서 새 투표 카드(`HomePollCard`)로 교체해 지웠다.
///
/// 어두운 옛 팔레트(`AppColors`)는 이 파일에서 쓰지 않는다 (`home_legacy_parts_test`가 지킨다).

/// 이동 방법을 고르는 대화상자. 고르면 닫히고 그 값을 서버에 보낸다 (바깥을 눌러도 닫히지 않는다)
Future<void> showLegacyTravelTypeDialog(
  BuildContext context,
  WidgetRef ref,
  int activityId,
) async {
  await showSmashDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => SmashDialog(
      title: '이동 방법을 선택해주세요',
      message: '정문에서 함께 이동하시나요?',
      actions: [
        SmashButton(
          label: '같이 가겠습니다',
          onPressed: () {
            Navigator.of(context).pop();
            ref
                .read(activityProvider.notifier)
                .updateTravelType(activityId, 'TOGETHER');
          },
        ),
        SmashButton(
          label: '따로 가겠습니다',
          variant: SmashButtonVariant.secondary,
          onPressed: () {
            Navigator.of(context).pop();
            ref
                .read(activityProvider.notifier)
                .updateTravelType(activityId, 'ALONE');
          },
        ),
      ],
    ),
  );
}

/// 활동 카드 안의 호차 영역: 배정 전에는 대기 안내, 배정되면 호차 번호와 같은 호차 사람들, 택시비 정산 버튼
class LegacyTransportGroup extends ConsumerStatefulWidget {
  final int activityId;
  const LegacyTransportGroup({super.key, required this.activityId});

  @override
  ConsumerState<LegacyTransportGroup> createState() =>
      _LegacyTransportGroupState();
}

class _LegacyTransportGroupState extends ConsumerState<LegacyTransportGroup> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      // 목록에서 만들어지자마자 화면 밖으로 나가 사라질 수 있다 (사라진 뒤에는 ref를 쓸 수 없다)
      if (!mounted) return;
      ref
          .read(transportByActivityProvider(widget.activityId).notifier)
          .loadGroups(widget.activityId);
    });
  }

  /// 카드 안에 놓는 연한 회색 상자
  Widget _box({required Widget child}) => DecoratedBox(
    decoration: BoxDecoration(
      color: SmashColors.background,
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

    ref.watch(transportByActivityProvider(widget.activityId));
    final myGroup = ref
        .read(transportByActivityProvider(widget.activityId).notifier)
        .findMyGroup(userId);

    if (myGroup == null) {
      return _box(
        child: Row(
          children: [
            const ExcludeSemantics(
              child: Icon(
                Icons.directions_car_outlined,
                size: 20,
                color: SmashColors.textSecondary,
              ),
            ),
            const SizedBox(width: SmashSpacing.sm),
            const Expanded(
              child: SmashLabel('택시 그룹 배정 대기 중', style: SmashText.caption),
            ),
          ],
        ),
      );
    }

    return _box(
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
              SmashLabel(
                '${myGroup.members.length}명',
                style: SmashText.caption,
              ),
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
