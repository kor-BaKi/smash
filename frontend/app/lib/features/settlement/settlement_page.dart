import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/spacing.dart';
import '../../core/error/error_messages.dart';
import '../home/model/transport_model.dart';
import '../home/provider/auth_provider.dart';
import '../home/provider/transport_provider.dart';
import 'settlement_create_form.dart';
import 'settlement_model.dart';
import 'settlement_provider.dart';
import 'settlement_toss.dart';
import 'settlement_views.dart';
import 'settlement_widgets.dart';

/// 택시 정산 (활동과 호차 기준). 하나의 화면이 내 역할과 정산 유무에 따라 네 가지 모습이 된다.
///
/// | 상황 | 모습 |
/// |---|---|
/// | 정산이 없고 내가 탑승자 | **정산 시작하기**: 총액, 은행, 계좌번호, 알림을 입력해 등록 ([SettlementCreateForm]) |
/// | 정산이 있고 내가 결제자 | 받을 금액 요약, 탑승자별 확인, 내 계좌, 정산 삭제 ([SettlementPayerView]) |
/// | 정산이 있고 내가 탑승자 | "OOO님께 N원을 보내 주세요", 계좌 복사, 내 확인 상태 ([SettlementRiderView]) |
/// | 탑승자가 아니거나(403) 호차가 없거나 불러오지 못함 | 알맞은 안내 |
///
/// - 열 때와 앱이 돌아왔을 때 서버 값으로 맞추고, 당겨서 새로고침한다. 정산 조회의 404는 "아직 정산 없음"이다
/// - 진입은 홈의 호차 영역과 푸시 알림(`/home/settlement/:activityId/:groupId`) 두 곳이고 둘 다 이 화면이다.
///   뒤로 가면 홈이다
class SettlementPage extends ConsumerStatefulWidget {
  const SettlementPage({
    super.key,
    required this.activityId,
    required this.groupId,
    this.preset,
  });

  final int activityId;
  final int groupId;

  /// 갤러리와 테스트가 상태를 서버 없이 보려는 값
  final SettlementPagePreset? preset;

  @override
  ConsumerState<SettlementPage> createState() => _SettlementPageState();
}

class _SettlementPageState extends ConsumerState<SettlementPage>
    with WidgetsBindingObserver {
  bool _requested = false;
  bool _openedDeleteConfirm = false;

  SettlementKey get _key =>
      (activityId: widget.activityId, groupId: widget.groupId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      setState(() => _requested = true);
      _loadAll();
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadAll(silent: true);
  }

  Future<void> _loadAll({bool silent = false}) async {
    await Future.wait([
      ref
          .read(transportByActivityProvider(widget.activityId).notifier)
          .loadGroups(widget.activityId),
      ref.read(settlementProvider(_key).notifier).load(silent: silent),
    ]);
  }

  void _toast(String message, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, message, tone: tone);
  }

  Future<void> _create(SettlementInput input) async {
    final result = await ref
        .read(settlementProvider(_key).notifier)
        .create(input);
    if (!mounted) return;
    switch (result) {
      case SettlementCreateResult.created:
        _toast(input.notify ? '정산을 등록하고 탑승자에게 알림을 보냈어요.' : '정산을 등록했어요.');
      case SettlementCreateResult.alreadyExisted:
        _toast('이미 정산이 등록됐어요. 등록된 정산을 보여 드려요.');
      case SettlementCreateResult.concurrent:
        _toast(ErrorMessages.concurrent, tone: SmashSnackTone.error);
      case SettlementCreateResult.forbidden:
        break; // 화면이 "탑승자만 볼 수 있어요"로 바뀐다
      case SettlementCreateResult.groupGone:
        _toast('호차를 찾을 수 없어요. 홈에서 다시 확인해 주세요.', tone: SmashSnackTone.error);
        _loadAll(silent: true);
      case SettlementCreateResult.invalid:
        _toast('입력한 내용을 확인해 주세요.', tone: SmashSnackTone.error);
      case SettlementCreateResult.failed:
        _toast(
          '정산을 등록하지 못했어요. 다시 등록하면 먼저 이미 등록됐는지 확인해요.',
          tone: SmashSnackTone.error,
        );
      case SettlementCreateResult.busy:
        break;
    }
  }

  Future<void> _toggle(int userId) async {
    final result = await ref
        .read(settlementProvider(_key).notifier)
        .togglePayment(userId);
    if (!mounted) return;
    switch (result) {
      case SettlementToggleResult.ignored:
      case SettlementToggleResult.done:
        break;
      case SettlementToggleResult.appliedDespiteError:
        // 처리는 됐고 응답만 놓쳤다: 오류처럼 보이지 않게 알린다
        _toast('서버 상태를 다시 확인했어요. 확인 상태가 바뀌었어요.');
      case SettlementToggleResult.concurrent:
        _toast(ErrorMessages.concurrent, tone: SmashSnackTone.error);
      case SettlementToggleResult.notApplied:
        _toast(
          '확인 상태를 바꾸지 못했어요. 서버 상태를 다시 확인했어요. 잠시 후 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
      case SettlementToggleResult.revertedUnverified:
        _toast(
          '확인 상태를 바꾸지 못했어요. 서버 상태를 확인하지 못했으니 당겨서 새로고침해 주세요.',
          tone: SmashSnackTone.error,
        );
    }
  }

  /// 토스 송금 화면을 연다. 열 수 없으면(미설치, 열기 실패, 예외) 계좌번호를 복사하고 안내한다.
  /// 주소(은행, 계좌, 금액)는 어디에도 남기지 않는다
  Future<void> _openToss(SettlementInfo info) async {
    var opened = false;
    try {
      opened = await ref.read(tossLauncherProvider)(
        SettlementToss.uri(
          bank: info.accountBank,
          accountNumber: info.accountNumber,
          amount: info.amountPerPerson,
        ),
      );
    } catch (_) {
      opened = false;
    }
    if (opened || !mounted) return;
    await copyAndNotify(
      context,
      info.accountNumber,
      SettlementToss.unavailableMessage,
    );
  }

  Future<void> _delete() async {
    final confirmed = await showSmashConfirm(
      context: context,
      title: '정산을 삭제할까요?',
      message: '탑승자에게 알림이 가지 않아요. 삭제하면 되돌릴 수 없고, 필요하면 다시 등록해야 해요.',
      confirmLabel: '삭제',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final result = await ref.read(settlementProvider(_key).notifier).delete();
    switch (result) {
      case SettlementDeleteResult.deleted:
        _toast('정산을 삭제했어요.');
      case SettlementDeleteResult.forbidden:
        _toast('결제자만 정산을 삭제할 수 있어요.', tone: SmashSnackTone.error);
      case SettlementDeleteResult.concurrent:
        _toast(ErrorMessages.concurrent, tone: SmashSnackTone.error);
      case SettlementDeleteResult.failed:
        _toast('정산을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.', tone: SmashSnackTone.error);
      case SettlementDeleteResult.busy:
        break;
    }
  }

  Widget _message({
    required IconData icon,
    required String title,
    String? message,
    String? actionLabel,
    VoidCallback? onAction,
  }) => SmashPanel(
    child: SmashStateMessage(
      icon: icon,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      liveRegion: true,
    ),
  );

  Widget _skeleton() => Semantics(
    container: true,
    label: '정산을 불러오고 있어요',
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmashSkeleton(height: 64),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 120),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 48),
          ],
        ),
      ),
    ),
  );

  void _openDeleteConfirmOnce() {
    if (_openedDeleteConfirm || !(widget.preset?.openDeleteConfirm ?? false)) {
      return;
    }
    _openedDeleteConfirm = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _delete();
    });
  }

  Widget _content(SettlementState state, TransportState groups, int? myId) {
    final groupLoading =
        !_requested || (groups.isLoading && groups.groups.isEmpty);
    TransportGroupInfo? group;
    for (final g in groups.groups) {
      if (g.groupId == widget.groupId) group = g;
    }

    if (groupLoading) return _skeleton();
    if (group == null) {
      if (groups.errorMessage != null) {
        return _message(
          icon: Icons.error_outline,
          title: '호차 정보를 불러오지 못했어요',
          message: '잠시 후 다시 시도해 주세요.',
          actionLabel: '다시 시도',
          onAction: _loadAll,
        );
      }
      return _message(
        icon: Icons.local_taxi_outlined,
        title: '호차를 찾을 수 없어요',
        message: '호차가 바뀌었거나 없어졌을 수 있어요. 홈에서 오늘 활동을 다시 확인해 주세요.',
        actionLabel: '돌아가기',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }
    final isMember = myId != null && group.members.any((m) => m.userId == myId);
    if (!isMember || state.phase == SettlementPhase.forbidden) {
      return _message(
        icon: Icons.lock_outline,
        title: '이 호차의 탑승자만 볼 수 있어요',
        message: '탑승자가 아니라서 이 정산을 볼 수 없어요.',
        actionLabel: '돌아가기',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }

    switch (state.phase) {
      case SettlementPhase.loading:
        return _skeleton();
      case SettlementPhase.failed:
        return _message(
          icon: Icons.error_outline,
          title: '정산을 불러오지 못했어요',
          message: ErrorMessages.of(state.loadError),
          actionLabel: '다시 시도',
          onAction: _loadAll,
        );
      case SettlementPhase.forbidden:
        return const SizedBox.shrink();
      case SettlementPhase.none:
        return SettlementCreateForm(
          key: const ValueKey('settlement-create'),
          group: group,
          submitting: state.submitting,
          onSubmit: _create,
          preset: widget.preset,
        );
      case SettlementPhase.ready:
        final info = state.info!;
        if (info.payerUserId == myId) {
          _openDeleteConfirmOnce();
          return SettlementPayerView(
            info: info,
            busyUserIds: state.busyUserIds,
            deleting: state.deleting,
            onToggle: _toggle,
            onCopyNumber: () =>
                copyAndNotify(context, info.accountNumber, '계좌번호를 복사했어요.'),
            onDelete: _delete,
          );
        }
        return SettlementRiderView(
          info: info,
          myUserId: myId,
          onToss: () => _openToss(info),
          onCopyNumber: () =>
              copyAndNotify(context, info.accountNumber, '계좌번호를 복사했어요.'),
          onCopyAll: () => copyAndNotify(
            context,
            '${info.accountBank} ${info.accountNumber}',
            '은행과 계좌번호를 복사했어요.',
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(settlementProvider(_key));
    final groups = ref.watch(transportByActivityProvider(widget.activityId));
    final myId = ref.watch(authProvider.select((s) => s.user?.id));
    final barInset = MediaQuery.paddingOf(context).bottom;

    return SmashScaffold(
      appBar: SmashAppBar(
        title: '택시 정산',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.md,
            SmashSpacing.lg + barInset,
          ),
          children: [_content(state, groups, myId)],
        ),
      ),
    );
  }
}
