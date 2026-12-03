import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../model/poll_model.dart';
import '../provider/activity_provider.dart';
import '../provider/auth_provider.dart';
import '../provider/poll_provider.dart';
import '../provider/transport_provider.dart';
import 'poll_result_dialog.dart';
import 'taxi_settlement_page.dart';

/// 홈 탭 안에서 아직 옛 디자인인 조각들 (활동 카드와 홈 골격은 S3b-1에서 새 디자인으로 바뀌었다).
///
/// - [LegacyPollSection]: 진행 중인 투표 카드. S3b-3에서 새 투표 카드로 바꾸고 지운다
/// - [showLegacyTravelTypeDialog]: 이동 방법 선택 대화상자. S3b-2에서 카드 안의 선택으로 바꾸고 지운다
/// - [LegacyTransportGroup]: 내 호차와 택시비 정산 진입. S3b-2(호차)와 S3c(정산)에서 바꾸고 지운다
/// 이 파일의 글자는 옛 규칙을 그대로 둔다 (문구 지킴이 대상이 아니다). 새 화면으로 바뀔 때 함께 고친다.

/// 옛 디자인 조각을 밝은 새 카드 안에 놓을 때 까는 어두운 바탕 (옛 조각은 어두운 바탕 위에서 읽히도록 만들어졌다)
class LegacyIsland extends StatelessWidget {
  const LegacyIsland({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(padding: const EdgeInsets.all(8), child: child),
    );
  }
}

/// 진행 중인 투표 카드들 (옛 디자인). 진행 중인 투표가 없으면 아무것도 그리지 않는다
class LegacyPollSection extends ConsumerWidget {
  const LegacyPollSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref
        .watch(pollProvider)
        .polls
        .where((p) => !p.isExpired)
        .toList();
    return Column(
      children: [
        for (final entry in open.asMap().entries)
          _PollCard(poll: entry.value, index: entry.key),
      ],
    );
  }
}

class _PollCard extends ConsumerWidget {
  final PollInfo poll;
  final int index;
  const _PollCard({required this.poll, required this.index});

  static const _cardColors = [
    AppColors.green,
    AppColors.coral,
    AppColors.lime,
    AppColors.accentViolet,
    AppColors.accentBlue,
  ];

  List<List<PollOptionResult>> _groupOptions() {
    final options = poll.options;
    final count = options.length;
    if (count <= 4) return [options];
    final topCount = count <= 6 ? (count / 2).ceil() : 4;
    return [options.sublist(0, topCount), options.sublist(topCount)];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pollProvider);
    final hasVoted = poll.myVotedOptionId != null;
    final rows = _groupOptions();

    final votedOption = hasVoted
        ? poll.options.firstWhere((o) => o.id == poll.myVotedOptionId)
        : null;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: _cardColors[index % _cardColors.length],
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            poll.isAnonymous ? '익명 투표' : '기명 투표',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.white.withValues(alpha: 0.6),
              letterSpacing: 0.07,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            poll.title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: AppColors.white,
              height: 1.15,
            ),
          ),
          if (poll.closedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              '마감: ${poll.closedAt!.substring(0, 16).replaceAll('T', ' ')}',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.white.withValues(alpha: 0.6),
              ),
            ),
          ],
          const SizedBox(height: 16),

          if (!hasVoted)
            Column(
              children: rows.map((row) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: row.asMap().entries.map((entry) {
                      final option = entry.value;
                      final isLast = entry.key == row.length - 1;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: isLast ? 0 : 8),
                          child: GestureDetector(
                            onTap: state.isSubmitting
                                ? null
                                : () => ref
                                      .read(pollProvider.notifier)
                                      .vote(poll.id, option.id),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              decoration: BoxDecoration(
                                color: AppColors.overlay.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                option.content,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                );
              }).toList(),
            )
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.overlay.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: const BoxDecoration(
                      color: AppColors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check,
                      size: 13,
                      color: AppColors.lime,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "'${votedOption!.content}'에 투표했어요",
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: state.isSubmitting
                        ? null
                        : () => ref
                              .read(pollProvider.notifier)
                              .cancelVote(poll.id),
                    child: Text(
                      '다시 투표',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.white.withValues(alpha: 0.6),
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 8),
          Center(
            child: GestureDetector(
              onTap: () => showDialog(
                context: context,
                builder: (_) => PollResultDialog(pollId: poll.id),
              ),
              child: Text(
                '결과 보기 ›',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.white.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showLegacyTravelTypeDialog(
  BuildContext context,
  WidgetRef ref,
  int activityId,
) async {
  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text(
        '이동 방법을 선택해주세요',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.white,
        ),
      ),
      content: const Text(
        '정문에서 함께 이동하시나요?',
        style: TextStyle(fontSize: 14, color: AppColors.gray),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              ref
                  .read(activityProvider.notifier)
                  .updateTravelType(activityId, 'TOGETHER');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.lime,
              foregroundColor: AppColors.onPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              '같이 가겠습니다',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              ref
                  .read(activityProvider.notifier)
                  .updateTravelType(activityId, 'ALONE');
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.gray,
              side: const BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              '따로 가겠습니다',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );
}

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

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authProvider).user?.id;
    if (userId == null) return const SizedBox();

    ref.watch(transportByActivityProvider(widget.activityId));
    final myGroup = ref
        .read(transportByActivityProvider(widget.activityId).notifier)
        .findMyGroup(userId);

    if (myGroup == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.overlay.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          children: [
            Icon(
              Icons.directions_car_outlined,
              size: 14,
              color: AppColors.gray,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '택시 그룹 배정 대기 중',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.gray,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.overlay.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_car,
                size: 14,
                color: AppColors.onPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                '${myGroup.groupNumber}호차',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${myGroup.members.length}명',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.onPrimary.withValues(alpha: 0x88 / 0xFF),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: myGroup.members.map((m) {
              final isMe = m.userId == userId;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isMe
                      ? AppColors.onPrimary
                      : AppColors.overlay.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  m.name,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isMe ? AppColors.lime : AppColors.onPrimary,
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => Navigator.push(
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
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.onPrimary,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: const Text(
                '택시비 정산',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.lime,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
