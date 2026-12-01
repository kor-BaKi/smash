import 'package:flutter/material.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import 'availability_page.dart';

/// 조가 아직 배정되지 않은 부원(임원)에게 홈 맨 위에 보이는 안내 카드.
///
/// 홈 전체를 가리지 않는다: 조가 없어도 오늘의 활동이 있으면 아래에 이어서 보인다 (다른 조 활동에 타조참은 가능하다).
/// 부원은 가능 요일을 제출하는 곳으로 가고, 임원은 운영 탭을 안내한다 (임원은 조가 없어도 운영 기능을 쓴다).
class NeedGroupNotice extends StatelessWidget {
  const NeedGroupNotice({super.key, required this.isAdmin});
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return SmashPanel(
      variant: SmashPanelVariant.tinted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.groups_outlined,
            size: 28,
            color: SmashColors.brand,
          ),
          const SizedBox(height: SmashSpacing.sm),
          const SmashLabel(
            '아직 조가 배정되지 않았어요',
            style: SmashText.heading,
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            isAdmin ? '운영 탭에서 운영 기능을 쓸 수 있어요.' : '참여할 수 있는 요일을 먼저 제출해 주세요.',
            style: SmashText.body.copyWith(color: SmashColors.textSecondary),
          ),
          if (!isAdmin) ...[
            const SizedBox(height: SmashSpacing.md),
            SmashButton(
              label: '가능 요일 제출하기',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AvailabilityPage()),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
