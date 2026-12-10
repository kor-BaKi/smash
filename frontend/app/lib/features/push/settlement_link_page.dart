import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/spacing.dart';
import '../home/model/transport_model.dart';
import '../home/page/taxi_settlement_page.dart';
import '../home/provider/auth_provider.dart';
import '../home/provider/transport_provider.dart';
import 'push_state.dart';

/// 택시비 정산 알림이 여는 화면. 알림에는 활동 번호와 호차 id만 있어서(호차 번호와 내 번호는 없다),
/// 그 활동의 호차 목록을 받아 호차 번호를 찾은 뒤 정산 화면([TaxiSettlementPage])을 보인다.
///
/// - 호차를 찾지 못하거나(호차가 바뀜, 사라짐) 받지 못하면 닫히고 홈에서 안내가 뜬다
/// - 정산 화면 자체는 아직 옛 디자인이다 (S3c에서 새로 만든다)
class SettlementLinkPage extends ConsumerStatefulWidget {
  const SettlementLinkPage({
    super.key,
    required this.activityId,
    required this.groupId,
  });

  final int activityId;
  final int groupId;

  @override
  ConsumerState<SettlementLinkPage> createState() => _SettlementLinkPageState();
}

class _SettlementLinkPageState extends ConsumerState<SettlementLinkPage> {
  bool _requested = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      setState(() => _requested = true);
      ref
          .read(transportByActivityProvider(widget.activityId).notifier)
          .loadGroups(widget.activityId);
    });
  }

  void _closeWithNotice() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(pushNoticeProvider.notifier).state = PushNotice(
        PushMessages.settlementNotFound,
        DateTime.now().microsecondsSinceEpoch,
      );
      Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transportByActivityProvider(widget.activityId));
    final userId = ref.watch(authProvider.select((s) => s.user?.id));
    TransportGroupInfo? group;
    for (final g in state.groups) {
      if (g.groupId == widget.groupId) group = g;
    }
    if (group != null && userId != null) {
      return TaxiSettlementPage(
        activityId: widget.activityId,
        groupId: group.groupId,
        groupNumber: group.groupNumber,
        myUserId: userId,
      );
    }
    final waiting = !_requested || state.isLoading;
    if (!waiting) _closeWithNotice();
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '택시비 정산',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: const Padding(
          padding: EdgeInsets.all(SmashSpacing.md),
          child: SmashSkeletonPulse(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SmashSkeleton(height: 28),
                SizedBox(height: SmashSpacing.md),
                SmashSkeleton(height: 96),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
