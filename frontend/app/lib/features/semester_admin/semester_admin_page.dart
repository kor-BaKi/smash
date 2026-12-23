import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../free_period_admin/free_period_models.dart'
    show periodDateText, periodSpokenDate;
import '../home/provider/activity_provider.dart';
import 'semester_admin_messages.dart';
import 'semester_admin_models.dart';
import 'semester_admin_provider.dart';
import 'semester_admin_sheets.dart';
import 'semester_current.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class SemesterAdminPreset {
  const SemesterAdminPreset({
    this.openAdd = false,
    this.addStart,
    this.addEnd,
    this.sheetError,
    this.openSemesterId,
    this.openDelete = false,
    this.snack,
  });

  /// 화면이 열리면 "학기 추가" 시트를 연다
  final bool openAdd;

  /// 추가 시트에 미리 넣는 날짜 (사전 검사 장면)
  final DateTime? addStart;
  final DateTime? addEnd;

  /// 시트가 열릴 때 이미 보이는 실패 문구 (오류 장면)
  final String? sheetError;

  /// 화면이 열리면 그 학기를 누른 것처럼 수정 시트를 연다 (지난 학기는 열리지 않는다)
  final int? openSemesterId;

  /// [openSemesterId]의 삭제 확인 시트를 바로 연다
  final bool openDelete;

  /// 화면이 열리면 띄우는 오류 토스트
  final String? snack;
}

/// 학기 일정: 학기의 시작일과 종강일을 보고, 추가하고, 고치고, 지운다. 이 기간에만 활동 투표가 올라온다.
///
/// - 학기는 "진행 중", "예정", "지난 학기"로 나눠 보인다 (비는 구역은 숨긴다). 구역은 서버가 준 상태로 가른다.
///   날짜 선택의 "오늘"은 서버의 오늘(응답 머리글)이다. 지난 학기는 보기만 된다 (고치거나 지울 수 없다)
/// - 추가는 앱바의 + 아이콘, 수정은 진행 중과 예정 학기를 눌러 연다. 삭제는 수정 시트에서 확인 시트를 거친다
/// - 쓰기 실패는 오류 코드별 문구를 토스트와 시트 안에 함께 보인다. 겹침은 겹치는 학기를 알린다. 404이면 목록을 다시 받는다.
///   결과를 모르면(연결 끊김, 시간 초과) 목록을 다시 받아 확인한다
/// - 저장(추가, 수정)이 성공하면 홈의 활동과 방학 안내를 다시 받는다 (서버가 오늘이 학기 안이면 오늘 활동을 바로 만든다)
class SemesterAdminPage extends ConsumerStatefulWidget {
  const SemesterAdminPage({super.key, this.preset});

  final SemesterAdminPreset? preset;

  @override
  ConsumerState<SemesterAdminPage> createState() => _SemesterAdminPageState();
}

class _SemesterAdminPageState extends ConsumerState<SemesterAdminPage> {
  SemesterAdminNotifier get _n => ref.read(semesterAdminProvider.notifier);
  SemesterAdminState get _state => ref.read(semesterAdminProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _n.load();
      if (!mounted) return;
      final preset = widget.preset;
      if (preset == null) return;
      if (preset.snack != null) {
        showSmashSnackBar(context, preset.snack!, tone: SmashSnackTone.error);
      }
      if (preset.openAdd) {
        _add(fromPreset: true);
      } else if (preset.openSemesterId != null) {
        final semester = _state.semesters
            .where((s) => s.id == preset.openSemesterId)
            .firstOrNull;
        if (semester == null || !semester.editable) return;
        if (preset.openDelete) {
          _confirmDelete(semester, fromPreset: true);
        } else {
          _open(semester, fromPreset: true);
        }
      }
    });
  }

  void _toast(String text, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, text, tone: tone);
  }

  /// 홈이 서버의 새 학기 규칙을 보게 한다: 방학 안내를 다시 받고, 오늘 활동 목록도 다시 받는다
  void _refreshHome() {
    ref.invalidate(semesterCurrentProvider);
    ref.read(activityProvider.notifier).loadTodayActivities(silent: true);
  }

  /// 쓰기 하나: 실패하면 오류 토스트를 띄우고 문구를 돌려준다 (성공이면 성공 토스트를 띄우고 null).
  /// 저장이 성공하면 홈을 다시 받는다
  Future<String?> _run(
    Future<SemesterAdminResult> Function() action,
    SemesterOp op,
    String success, {
    required DateTime start,
    required DateTime end,
    int? selfId,
  }) async {
    final result = await action();
    if (!mounted) return null;
    if (result.ok) {
      _toast(success);
      if (op == SemesterOp.save) {
        _refreshHome();
      } else {
        ref.invalidate(semesterCurrentProvider);
      }
      return null;
    }
    final today = _state.today;
    final overlapping = result.error == SemesterErrorKind.overlap
        ? overlappingSemester(start, end, [
            for (final s in _state.semesters)
              if (s.id != selfId) s,
          ])
        : null;
    final message = SemesterAdminMessages.forError(
      result.error!,
      op,
      overlapping: overlapping,
      today: today,
    );
    _toast(message, tone: SmashSnackTone.error);
    return message;
  }

  Future<void> _add({bool fromPreset = false}) async {
    final today = _state.today;
    if (today == null || _state.phase != SemesterAdminPhase.ready) return;
    await showSemesterEditSheet(
      context,
      today: today,
      others: _state.semesters,
      onSubmit: (s, e) => _run(
        () => _n.add(s, e),
        SemesterOp.save,
        SemesterAdminMessages.added,
        start: s,
        end: e,
      ),
      initialStart: fromPreset ? widget.preset?.addStart : null,
      initialEnd: fromPreset ? widget.preset?.addEnd : null,
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
  }

  Future<void> _open(AdminSemester semester, {bool fromPreset = false}) async {
    final today = _state.today;
    if (today == null || !semester.editable) return;
    final outcome = await showSemesterEditSheet(
      context,
      semester: semester,
      today: today,
      others: [
        for (final s in _state.semesters)
          if (s.id != semester.id) s,
      ],
      onSubmit: (s, e) => _run(
        () => _n.update(semester.id, s, e),
        SemesterOp.save,
        SemesterAdminMessages.saved,
        start: s,
        end: e,
        selfId: semester.id,
      ),
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
    if (!mounted || outcome != SemesterSheetOutcome.delete) return;
    await _confirmDelete(semester);
  }

  Future<void> _confirmDelete(
    AdminSemester semester, {
    bool fromPreset = false,
  }) async {
    final today = _state.today;
    if (today == null) return;
    await showDeleteSemesterSheet(
      context,
      semester: semester,
      today: today,
      isLast: _state.semesters.length == 1,
      onConfirm: () => _run(
        () => _n.delete(semester.id),
        SemesterOp.delete,
        SemesterAdminMessages.deleted,
        start: semester.start,
        end: semester.end,
      ),
      initialError: fromPreset ? widget.preset?.sheetError : null,
    );
  }

  // ------------------------------------------------------------ 화면

  Widget _intro() => SmashPanel(
    child: SmashLabel(SemesterAdminMessages.intro, style: SmashText.body),
  );

  Widget _row(AdminSemester semester, DateTime today, {required bool last}) {
    final ended = semester.status == SemesterStatus.ended;
    final color = ended ? SmashColors.textSecondary : SmashColors.text;
    final spoken = [
      '${periodSpokenDate(semester.start, today)}부터 ${periodSpokenDate(semester.end, today)}까지',
      SemesterAdminMessages.days(semester.days),
      if (semester.status == SemesterStatus.ongoing)
        SemesterAdminMessages.ongoingChip,
      if (ended) SemesterAdminMessages.sectionEnded,
    ].join(', ');
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SmashSpacing.md,
        vertical: SmashSpacing.sm,
      ),
      child: ExcludeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: SmashSpacing.xs,
                    children: [
                      SmashLabel(
                        periodDateText(semester.start, today),
                        style: SmashText.body.copyWith(color: color),
                      ),
                      SmashLabel(
                        '~',
                        style: SmashText.body.copyWith(color: color),
                      ),
                      SmashLabel(
                        periodDateText(semester.end, today),
                        style: SmashText.body.copyWith(color: color),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: SmashSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SmashLabel(
                        SemesterAdminMessages.days(semester.days),
                        style: SmashText.tabular(
                          SmashText.caption.copyWith(
                            color: SmashColors.textSecondary,
                          ),
                        ),
                      ),
                      if (semester.status == SemesterStatus.ongoing)
                        const SmashBadge(
                          label: SemesterAdminMessages.ongoingChip,
                          tone: SmashBadgeTone.info,
                          showIcon: false,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (!ended) ...[
              const SizedBox(width: SmashSpacing.xs),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: SmashColors.textSecondary,
              ),
            ],
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ended)
          // 지난 학기는 보기만 된다: 누를 수 없다
          Semantics(container: true, label: spoken, child: content)
        else
          SmashPressable(
            semanticLabel: spoken,
            minSize: const Size(double.infinity, 56),
            onPressed: () => _open(semester),
            builder: (context, states) => ColoredBox(
              color: states.contains(WidgetState.pressed)
                  ? SmashColors.surfacePressed
                  : Colors.transparent,
              child: content,
            ),
          ),
        if (!last)
          const Divider(height: 1, thickness: 1, color: SmashColors.line),
      ],
    );
  }

  Widget _section(
    String title,
    List<AdminSemester> list,
    DateTime today, {
    String? note,
  }) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashSectionHeader(title: title),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: SmashLabel(
              note,
              style: SmashText.caption.copyWith(
                color: SmashColors.textSecondary,
              ),
            ),
          ),
        SmashPanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < list.length; i++)
                _row(list[i], today, last: i == list.length - 1),
            ],
          ),
        ),
      ],
    );
  }

  Widget _skeleton() => Semantics(
    container: true,
    label: SemesterAdminMessages.loading,
    child: const ExcludeSemantics(
      child: SmashSkeletonPulse(
        child: Column(
          children: [
            SmashSkeleton(height: 72),
            SizedBox(height: SmashSpacing.md),
            SmashSkeleton(height: 56),
            SizedBox(height: SmashSpacing.sm),
            SmashSkeleton(height: 56),
          ],
        ),
      ),
    ),
  );

  Widget _body(SemesterAdminState state) {
    switch (state.phase) {
      case SemesterAdminPhase.loading:
        return _skeleton();
      case SemesterAdminPhase.failed:
        return SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: SemesterAdminMessages.loadFailedTitle,
            message: SemesterAdminMessages.loadFailedMessage,
            actionLabel: SemesterAdminMessages.retry,
            onAction: _n.load,
            liveRegion: true,
          ),
        );
      case SemesterAdminPhase.ready:
        final sections = state.sections;
        final today = state.today!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _intro(),
            if (sections.isEmpty) ...[
              const SizedBox(height: SmashSpacing.md),
              SmashPanel(
                child: SmashStateMessage(
                  icon: Icons.school_outlined,
                  title: SemesterAdminMessages.emptyTitle,
                  message: SemesterAdminMessages.emptyMessage,
                  actionLabel: SemesterAdminMessages.addLabel,
                  onAction: _add,
                ),
              ),
            ] else ...[
              _section(
                SemesterAdminMessages.sectionOngoing,
                sections.ongoing,
                today,
              ),
              _section(
                SemesterAdminMessages.sectionUpcoming,
                sections.upcoming,
                today,
              ),
              _section(
                SemesterAdminMessages.sectionEnded,
                sections.ended,
                today,
                note: SemesterAdminMessages.endedNote,
              ),
            ],
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(semesterAdminProvider);
    return Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(
          title: SemesterAdminMessages.title,
          onBack: () => Navigator.of(context).maybePop(),
          actions: [
            if (state.phase == SemesterAdminPhase.ready)
              SmashIconButton(
                icon: Icons.add,
                semanticLabel: SemesterAdminMessages.addLabel,
                onPressed: _add,
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _n.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(SmashSpacing.md),
            children: [_body(state)],
          ),
        ),
      ),
    );
  }
}
