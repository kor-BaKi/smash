import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';

/// 오늘 활동의 호차를 저장하면 알림이 간다는 안내 (배정 화면과 확인 시트가 같은 글자를 쓴다)
const assignNotifiesText = '저장하면 호차가 바뀐 부원에게 알림이 가요';

/// 저장 전에 확인 시트에 보이는 요약
class AssignSummaryData {
  const AssignSummaryData({
    required this.groupSizes,
    required this.unassignedCount,
    required this.staleCount,
    required this.replacesExisting,
    this.notifies = false,
  });

  /// 호차별 인원 (호차 번호 순서)
  final List<int> groupSizes;

  /// 호차에 넣지 않은 함께 이동 후보 수
  final int unassignedCount;

  /// 후보가 아닌데 호차에 남아 있는 사람 수 (응답이 바뀐 사람, 탈퇴한 회원)
  final int staleCount;

  /// 서버에 이미 배정이 있어서 바뀐다
  final bool replacesExisting;

  /// 오늘 활동이라 저장하면 호차가 바뀐 부원에게 알림이 간다
  final bool notifies;
}

/// 저장 확인 시트: 호차별 인원, 경고(배정 안 된 사람, 응답이 바뀐 사람), 기존 배정이 바뀐다는 안내.
/// 저장하려면 true, 돌아가면 false (닫아도 false)
Future<bool> showAssignConfirmSheet(
  BuildContext context,
  AssignSummaryData data,
) async {
  final result = await showSmashSheet<bool>(
    context: context,
    title: '이대로 저장할까요?',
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
          for (var i = 0; i < data.groupSizes.length; i++)
            _Row(label: '${i + 1}호차', value: '${data.groupSizes[i]}명'),
          const SizedBox(height: SmashSpacing.sm),
          if (data.unassignedCount > 0) ...[
            SmashInlineNotice(
              tone: SmashNoticeTone.warning,
              title: '배정 안 된 사람이 ${data.unassignedCount}명 있어요',
              message: '이 사람들은 호차 없이 남아요. 나중에 다시 배정할 수 있어요.',
            ),
            const SizedBox(height: SmashSpacing.sm),
          ],
          if (data.staleCount > 0) ...[
            SmashInlineNotice(
              tone: SmashNoticeTone.warning,
              title: '응답이 바뀐 사람이나 탈퇴한 부원이 ${data.staleCount}명 있어요',
              message: '이 사람들이 호차에 그대로 저장돼요. 빼려면 돌아가서 눌러 주세요.',
            ),
            const SizedBox(height: SmashSpacing.sm),
          ],
          if (data.replacesExisting) ...[
            const SmashInlineNotice(
              tone: SmashNoticeTone.info,
              title: '기존 배정이 바뀌어요',
              message: '저장하면 지금 서버의 배정이 이 배정으로 바뀌어요.',
            ),
            const SizedBox(height: SmashSpacing.sm),
          ],
          SmashLabel(
            data.notifies
                ? assignNotifiesText
                : '부원에게 알림은 가지 않아요. 부원 화면은 새로 불러올 때 바뀌어요.',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.md),
          SmashButton(
            label: '저장하기',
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
  return result ?? false;
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SmashSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SmashLabel(label, style: SmashText.body),
          SmashLabel(value, style: SmashText.tabular(SmashText.bodyStrong)),
        ],
      ),
    );
  }
}
