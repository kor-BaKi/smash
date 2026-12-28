import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../activity_admin/activity_confirm_sheet.dart';
import 'waiting_member_models.dart';
import 'waiting_member_widgets.dart';
import 'waiting_members_provider.dart';
import 'waiting_register_sheet.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class WaitingMembersPreset {
  const WaitingMembersPreset({
    this.filter,
    this.openMenuFor,
    this.openConfirm,
    this.openRegister = false,
    this.registerPrefill,
    this.registerSubmitOnOpen = false,
    this.snack,
  });

  final WaitingStatus? filter;

  /// 열자마자 그 사람의 처리 메뉴를 연다 (id)
  final int? openMenuFor;

  /// 열자마자 첫 사람의 확인 시트를 연다: 'reject', 'restore', 'delete'
  final String? openConfirm;
  final bool openRegister;
  final WaitingRegisterInput? registerPrefill;
  final bool registerSubmitOnOpen;
  final String? snack;
}

/// 운영 탭 "지원서 관리"에서 여는 "가입 대기 관리": 아직 가입하지 않은 합격자와 직접 등록한 사람을 보고 처리한다.
///
/// 수명주기: 합격하거나 직접 등록하면 가입 전 계정이 생기고, 그 사람이 가입코드와 학번으로 앱에 가입하면 자동으로 부원이 된다
/// (임원이 승인하는 단계는 없다). 이 화면의 사람은 아직 가입하지 않은 사람(가입 전)과 불합격 처리된 사람뿐이다.
/// - 위쪽 요약과 상태 칩(가입 전, 불합격)의 숫자는 전체 수이다. 사람이 수십 명 수준이고 칩으로 한 번 더 나뉘어서 검색은 두지 않았다
/// - 줄마다 처리 메뉴: 가입 전은 불합격 처리와 삭제, 불합격은 불합격 취소와 삭제. 모두 영향을 알리는 확인 시트를 거친다
/// - 직접 등록은 지원서 없이 부원을 들이는 예외 상황용 보조 단추이다 (한 명씩)
/// - 열 때, 앱으로 돌아올 때, 당겨서 새로고침할 때 서버 값을 받는다. 처리가 끝나면(실패해도) 서버 목록을 다시 받아 맞춘다
class WaitingMembersPage extends ConsumerStatefulWidget {
  const WaitingMembersPage({super.key, this.preset});

  final WaitingMembersPreset? preset;

  @override
  ConsumerState<WaitingMembersPage> createState() => _WaitingMembersPageState();
}

class _WaitingMembersPageState extends ConsumerState<WaitingMembersPage>
    with WidgetsBindingObserver {
  late WaitingStatus _filter =
      widget.preset?.filter ?? WaitingStatus.beforeSignup;
  bool _presetShown = false;

  WaitingMembersNotifier get _n => ref.read(waitingMembersProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _n.load();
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
    if (state == AppLifecycleState.resumed) _n.refresh();
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  Object? get _lastError => ref.read(waitingMembersProvider).lastError;

  // ------------------------------------------------------------ 동작

  Future<void> _openMenu(WaitingMember m) async {
    final isRejected = m.status == WaitingStatus.rejected;
    final choice = await showSmashActionSheet<String>(
      context: context,
      title: '${m.name}님',
      actions: [
        if (isRejected)
          const SmashAction(value: 'restore', label: '불합격 취소', icon: Icons.undo)
        else
          const SmashAction(
            value: 'reject',
            label: '불합격 처리',
            icon: Icons.block,
          ),
        const SmashAction(
          value: 'delete',
          label: '삭제',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'reject':
        await _reject(m);
      case 'restore':
        await _restore(m);
      case 'delete':
        await _delete(m);
    }
  }

  Future<void> _reject(WaitingMember m) async {
    final ok = await showActivityConfirmSheet(
      context,
      rejectWaitingConfirm(m.name),
    );
    if (!ok || !mounted) return;
    _reportAction(
      await _n.reject(m.id),
      '불합격 처리했어요. 이 사람은 가입할 수 없어요.',
      '불합격 처리하지 못했어요.',
    );
  }

  Future<void> _restore(WaitingMember m) async {
    final ok = await showActivityConfirmSheet(
      context,
      restoreWaitingConfirm(m.name),
    );
    if (!ok || !mounted) return;
    _reportAction(
      await _n.restore(m.id),
      '불합격을 취소했어요. 가입 전 상태로 돌아왔어요.',
      '불합격을 취소하지 못했어요.',
    );
  }

  void _reportAction(WaitingActionResult result, String done, String failure) {
    if (!mounted) return;
    switch (result) {
      case WaitingActionResult.done:
        _toast(done);
      case WaitingActionResult.statusChanged:
        _toast(
          '그 사이에 상태가 바뀌었어요. 가입했거나 이미 처리됐을 수 있어요. 목록을 다시 받았어요.',
          tone: SmashSnackTone.error,
        );
      case WaitingActionResult.gone:
        _toast('이미 지워진 사람이에요. 목록을 다시 받았어요.', tone: SmashSnackTone.error);
      case WaitingActionResult.failedRechecked:
        _toast(
          '$failure ${ErrorMessages.of(_lastError)}',
          tone: SmashSnackTone.error,
        );
      case WaitingActionResult.failedUnverified:
        _toast(
          '$failure 상태도 확인하지 못했어요. 당겨서 새로고침해 주세요.',
          tone: SmashSnackTone.error,
        );
      case WaitingActionResult.ignored:
        break;
    }
  }

  Future<void> _delete(WaitingMember m) async {
    final ok = await showActivityConfirmSheet(
      context,
      deleteWaitingConfirm(m.name),
    );
    if (!ok || !mounted) return;
    final result = await _n.delete(m.id);
    if (!mounted) return;
    switch (result) {
      case WaitingDeleteResult.done:
        _toast('지웠어요.');
      case WaitingDeleteResult.doneAfterError:
        _toast('응답이 늦었지만 서버 목록에서 사라진 것을 확인했어요. 지웠어요.');
      case WaitingDeleteResult.notRemoved:
        _toast(WaitingDeleteMessages.notRemoved, tone: SmashSnackTone.error);
      case WaitingDeleteResult.notPending:
        _toast(WaitingDeleteMessages.notPending, tone: SmashSnackTone.error);
      case WaitingDeleteResult.alreadyDeleted:
        _toast(
          WaitingDeleteMessages.alreadyDeleted,
          tone: SmashSnackTone.error,
        );
      case WaitingDeleteResult.notFound:
        _toast(WaitingDeleteMessages.notFound, tone: SmashSnackTone.error);
      case WaitingDeleteResult.failedRechecked:
        _toast(
          '지우지 못했어요. ${ErrorMessages.of(_lastError)}',
          tone: SmashSnackTone.error,
        );
      case WaitingDeleteResult.failedUnverified:
        _toast(
          '지웠는지 확인하지 못했어요. 당겨서 새로고침해 확인해 주세요.',
          tone: SmashSnackTone.error,
        );
      case WaitingDeleteResult.ignored:
        break;
    }
  }

  Future<void> _openRegister({
    WaitingRegisterInput? prefill,
    bool submitOnOpen = false,
  }) async {
    final registered = await showWaitingRegisterSheet(
      context,
      onSubmit: _n.register,
      prefill: prefill,
      submitOnOpen: submitOnOpen,
    );
    if (registered && mounted) {
      _toast('등록했어요. 이 사람이 가입코드와 학번으로 가입하면 부원이 돼요.');
    }
  }

  void _presetOnce(WaitingMembersState state) {
    final p = widget.preset;
    if (_presetShown || p == null || state.phase != WaitingPhase.ready) return;
    if (p.openMenuFor == null && p.openConfirm == null && !p.openRegister) {
      return;
    }
    _presetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (p.openRegister) {
        _openRegister(
          prefill: p.registerPrefill,
          submitOnOpen: p.registerSubmitOnOpen,
        );
        return;
      }
      final target = p.openMenuFor != null
          ? state.byId(p.openMenuFor!)
          : state.items
                .where(
                  (m) =>
                      m.status ==
                      (p.openConfirm == 'restore'
                          ? WaitingStatus.rejected
                          : WaitingStatus.beforeSignup),
                )
                .firstOrNull;
      if (target == null) return;
      if (p.openMenuFor != null) {
        _openMenu(target);
        return;
      }
      final data = switch (p.openConfirm) {
        'restore' => restoreWaitingConfirm(target.name),
        'delete' => deleteWaitingConfirm(target.name),
        _ => rejectWaitingConfirm(target.name),
      };
      await showActivityConfirmSheet(context, data);
    });
  }

  // ------------------------------------------------------------ 화면

  Widget _summary(WaitingMembersState state) {
    final waiting = state.countOf(WaitingStatus.beforeSignup);
    return SmashPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: SmashLabel(
              '가입을 기다리는 $waiting명',
              style: SmashText.tabular(SmashText.heading),
            ),
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            '아직 가입하지 않은 합격자와 직접 등록한 사람이에요.',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
          const SizedBox(height: SmashSpacing.xs),
          SmashLabel(
            '이 사람들이 가입코드와 학번으로 앱에 가입하면 자동으로 부원이 돼요. 임원이 승인할 일은 없어요.',
            style: SmashText.caption.copyWith(color: SmashColors.textSecondary),
          ),
        ],
      ),
    );
  }

  /// 상태 전환 두 칸 (지원서 관리의 상태 전환과 같은 모양). 읽을 때는 "가입 전 3명"이다
  Widget _filters(WaitingMembersState state) =>
      SmashSegmentedControl<WaitingStatus>(
        compact: true,
        semanticLabel: '가입 대기 상태',
        selected: _filter,
        onChanged: (s) => setState(() => _filter = s),
        segments: [
          for (final s in WaitingStatus.values)
            SmashSegment(
              value: s,
              label: '${s.label} ${state.countOf(s)}',
              semanticLabel: '${s.label} ${state.countOf(s)}명',
            ),
        ],
      );

  Widget _card(WaitingMember m, bool busy) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
      child: SmashPanel(
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label:
                    '${m.name}, ${m.status.label}, 학번 ${m.studentNo}${busy ? ', 처리 중' : ''}',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SmashSpacing.sm,
                        runSpacing: SmashSpacing.xs,
                        children: [
                          SmashLabel(m.name, style: SmashText.bodyStrong),
                          WaitingStatusPill(status: m.status),
                        ],
                      ),
                      const SizedBox(height: SmashSpacing.xs),
                      SmashLabel(
                        busy ? '처리하는 중이에요' : m.studentNo,
                        style: SmashText.tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SmashIconButton(
              icon: Icons.more_vert,
              semanticLabel: '${m.name}님 처리 메뉴',
              onPressed: busy ? null : () => _openMenu(m),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _listBody(WaitingMembersState state) {
    switch (state.phase) {
      case WaitingPhase.loading:
        return [
          Semantics(
            container: true,
            label: '가입 대기 목록을 불러오고 있어요',
            child: const ExcludeSemantics(
              child: SmashSkeletonPulse(
                child: Column(
                  children: [
                    SmashSkeleton(height: 72),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 72),
                    SizedBox(height: SmashSpacing.sm),
                    SmashSkeleton(height: 72),
                  ],
                ),
              ),
            ),
          ),
        ];
      case WaitingPhase.failed:
        return [
          SmashPanel(
            child: SmashStateMessage(
              icon: Icons.error_outline,
              title: '가입 대기 목록을 불러오지 못했어요',
              message: ErrorMessages.of(state.loadError),
              actionLabel: '다시 시도',
              onAction: _n.load,
              liveRegion: true,
            ),
          ),
        ];
      case WaitingPhase.ready:
        if (state.items.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: Icons.person_outline,
                title: '가입을 기다리는 사람이 없어요',
                message: '지원서를 합격시키거나 직접 등록하면 여기에 나타나요.',
                liveRegion: true,
              ),
            ),
          ];
        }
        final shown = state.items.where((m) => m.status == _filter).toList();
        if (shown.isEmpty) {
          return [
            SmashPanel(
              child: SmashStateMessage(
                icon: WaitingStatusPill.iconOf(_filter),
                title: _filter == WaitingStatus.beforeSignup
                    ? '가입을 기다리는 사람이 없어요'
                    : '불합격 처리한 사람이 없어요',
                liveRegion: true,
              ),
            ),
          ];
        }
        return [
          SmashSectionHeader(
            title: '${_filter.label} ${shown.length}명',
            padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm),
          ),
          for (final m in shown) _card(m, state.busyIds.contains(m.id)),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(waitingMembersProvider);
    _presetOnce(state);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: '가입 대기 관리',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [
              if (state.phase == WaitingPhase.ready) ...[
                _summary(state),
                const SizedBox(height: SmashSpacing.md),
                if (state.items.isNotEmpty) ...[
                  _filters(state),
                  const SizedBox(height: SmashSpacing.sm),
                ],
              ],
              ..._listBody(state),
              if (state.phase == WaitingPhase.ready) ...[
                const SizedBox(height: SmashSpacing.md),
                SmashButton(
                  label: '한 명 직접 등록',
                  icon: Icons.person_add_alt_outlined,
                  variant: SmashButtonVariant.secondary,
                  isLoading: state.registering,
                  onPressed: state.registering ? null : () => _openRegister(),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: SmashSpacing.xs),
                  child: SmashLabel(
                    '지원서 없이 부원을 들여야 할 때만 쓰세요.',
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
