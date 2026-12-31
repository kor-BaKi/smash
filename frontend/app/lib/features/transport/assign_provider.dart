import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/activity_api.dart';
import '../../core/api/transport_api.dart';
import '../../core/error/error_messages.dart';
import '../home/model/activity_detail_model.dart';
import '../home/model/activity_model.dart';
import '../home/model/transport_model.dart';
import '../home/provider/auth_provider.dart';
import 'assign_model.dart';

enum AssignPhase {
  /// 처음 불러오는 중
  loading,

  /// 오늘 활동이 없다
  noActivity,

  /// 배정할 수 있다
  ready,

  /// 불러오지 못했다 (다시 시도)
  failed,

  /// 활동을 찾을 수 없다 (404)
  gone,
}

/// 저장 결과. 화면은 이것으로 안내를 고른다
enum AssignSaveResult {
  /// 저장됐다
  saved,

  /// 요청은 실패했지만 서버를 다시 받아 보니 이 배정이 저장돼 있었다 (응답만 놓쳤다)
  savedDespiteError,

  /// 정산이 있는 호차가 있어서 서버가 거절했다 (409). 배정은 그대로 남는다
  conflict,

  /// 서버가 값을 거절했다 (400, 404, 다른 요청과 겹친 409 등). [AssignState.lastMessage]에 서버 문구가 있다
  rejected,

  /// 저장하지 못했고 서버를 다시 받아 보니 서버의 배정은 그대로이다. 배정은 화면에 남는다
  notSaved,

  /// 저장하지 못했고 서버 상태도 확인하지 못했다. 배정은 화면에 남는다
  unverified,

  /// 저장할 수 없는 상태이거나 이미 진행 중이라 아무것도 하지 않았다
  ignored,
}

enum AssignResetResult { done, conflict, failed, ignored }

class AssignState {
  const AssignState({
    this.phase = AssignPhase.loading,
    this.activities = const [],
    this.activityId,
    this.pool = AssignPool.empty,
    this.known = const {},
    this.server = AssignDraft.empty,
    this.draft = AssignDraft.empty,
    this.activeGroup = 0,
    this.saving = false,
    this.resetting = false,
    this.conflict = false,
    this.conflictMessage,
    this.serverChanged = false,
    this.loadError,
    this.lastMessage,
  });

  final AssignPhase phase;
  final List<AssignActivity> activities;
  final int? activityId;
  final AssignPool pool;

  /// 이름과 학번을 아는 모든 사람 (후보, 이동 방법 미선택, 혼자 이동, 서버 배정의 사람). 호차에 있는 사람의 이름을 찾는 데 쓴다
  final Map<int, AssignPerson> known;

  /// 서버가 마지막으로 알려 준 배정
  final AssignDraft server;

  /// 화면에서 만들고 있는 배정
  final AssignDraft draft;

  /// 사람을 누르면 들어갈 호차 (0부터)
  final int activeGroup;
  final bool saving;
  final bool resetting;

  /// 정산이 있어서 서버가 바꾸지 못하게 했다 (마지막 저장이나 초기화가 409)
  final bool conflict;
  final String? conflictMessage;

  /// 작업하는 동안 서버의 배정이 바뀌었다
  final bool serverChanged;
  final Object? loadError;

  /// 마지막으로 서버가 거절한 이유 (한글 문구)
  final String? lastMessage;

  bool get busy => saving || resetting;

  /// 저장하지 않은 변경이 있는가
  bool get dirty => !draft.sameAs(server);

  /// 아직 호차에 넣지 않은 후보
  List<AssignPerson> get unassigned => [
    for (final p in pool.candidates)
      if (!draft.contains(p.userId)) p,
  ];

  AssignActivity? get activity {
    for (final a in activities) {
      if (a.activityId == activityId) return a;
    }
    return null;
  }

  /// 이름 옆에 보일 학번 끝 4자리. 이 활동에 이름이 같은 사람이 또 있는데 구분 이름이 없을 때만 있다
  String? tailOf(int userId) {
    final p = known[userId];
    if (p == null || p.isWithdrawn || p.shownName != p.name) return null;
    final same = known.values.where((o) => o.name == p.name).length;
    return same > 1 ? p.studentNoTail : null;
  }

  /// 호차에 들어 있는 사람의 상태
  AssignMemberStatus statusOf(int userId) {
    if (pool.isCandidate(userId)) return AssignMemberStatus.candidate;
    final person = known[userId];
    if (person != null && person.isWithdrawn) {
      return AssignMemberStatus.withdrawn;
    }
    return AssignMemberStatus.changed;
  }

  /// 후보가 아닌데 호차에 있는 사람 (응답이 바뀐 사람, 탈퇴한 회원)
  List<int> get staleMembers => [
    for (final id in draft.assignedIds)
      if (statusOf(id) != AssignMemberStatus.candidate) id,
  ];

  /// 저장하지 못하는 이유 (없으면 null)
  AssignBlocker? get blocker {
    if (!dirty) return AssignBlocker.unchanged;
    if (draft.assignedCount == 0) return AssignBlocker.nothingAssigned;
    if (draft.emptyGroupIndexes.isNotEmpty) return AssignBlocker.emptyGroup;
    return null;
  }

  AssignState copyWith({
    AssignPhase? phase,
    List<AssignActivity>? activities,
    int? activityId,
    AssignPool? pool,
    Map<int, AssignPerson>? known,
    AssignDraft? server,
    AssignDraft? draft,
    int? activeGroup,
    bool? saving,
    bool? resetting,
    bool? conflict,
    String? conflictMessage,
    bool clearConflictMessage = false,
    bool? serverChanged,
    Object? loadError,
    bool clearLoadError = false,
    String? lastMessage,
    bool clearLastMessage = false,
  }) {
    return AssignState(
      phase: phase ?? this.phase,
      activities: activities ?? this.activities,
      activityId: activityId ?? this.activityId,
      pool: pool ?? this.pool,
      known: known ?? this.known,
      server: server ?? this.server,
      draft: draft ?? this.draft,
      activeGroup: activeGroup ?? this.activeGroup,
      saving: saving ?? this.saving,
      resetting: resetting ?? this.resetting,
      conflict: conflict ?? this.conflict,
      conflictMessage: clearConflictMessage
          ? null
          : (conflictMessage ?? this.conflictMessage),
      serverChanged: serverChanged ?? this.serverChanged,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
    );
  }
}

int? _statusOf(Object error) =>
    error is DioException ? error.response?.statusCode : null;

/// "2026-12-10" → "12월 10일" (모르는 모양이면 null)
String? _dateText(String raw) {
  final m = RegExp(r'^\d{4}-(\d{2})-(\d{2})').firstMatch(raw);
  if (m == null) return null;
  return '${int.parse(m.group(1)!)}월 ${int.parse(m.group(2)!)}일';
}

/// 임원의 호차 배정. 서버 호출은 [TransportApi]와 [ActivityApi]의 경로와 값 그대로이다
/// (오류 종류를 알아야 해서 예외를 삼키지 않는 같은 함수를 직접 부른다).
///
/// - 열 때 오늘 활동(서버가 정한 오늘)을 받아 내 조의 활동을 고른다. 활동마다 서버의 현재 배정과 응답자를 받는다
/// - 서버는 "전체 교체"만 지원해서 저장은 항상 전체 호차 목록을 보낸다 ([AssignDraft.toRequest])
/// - 서버를 다시 받을 때([refresh]) 저장하지 않은 변경이 있으면 그 변경을 덮어쓰지 않는다
class TransportAssignNotifier extends StateNotifier<AssignState> {
  TransportAssignNotifier() : super(const AssignState());

  int _seq = 0;

  /// 오늘 활동과 선택한 활동의 배정을 처음 불러온다. [initialActivityId]가 있으면 그 활동을 고른다
  Future<void> load({int? initialActivityId, String? initialLabel}) async {
    final seq = ++_seq;
    state = const AssignState();
    try {
      final today = (await ActivityApi.getTodayActivities())
          .map((e) => TodayActivity.fromJson(e as Map<String, dynamic>))
          .toList();
      if (seq != _seq) return;
      final activities = [
        for (final a in today)
          AssignActivity(
            activityId: a.activityId,
            label: a.groupLabel,
            dateText: _dateText(a.activityDate),
            isMine: a.isMyGroup,
            isToday: true,
          ),
      ];
      if (initialActivityId != null &&
          !activities.any((a) => a.activityId == initialActivityId)) {
        activities.insert(
          0,
          AssignActivity(
            activityId: initialActivityId,
            label: initialLabel ?? '선택한 활동',
          ),
        );
      }
      if (activities.isEmpty) {
        state = state.copyWith(phase: AssignPhase.noActivity);
        return;
      }
      final chosen =
          initialActivityId ??
          (activities.where((a) => a.isMine).firstOrNull ?? activities.first)
              .activityId;
      state = state.copyWith(activities: activities, activityId: chosen);
      await _loadActivity(chosen, seq: seq, initial: true);
    } catch (e) {
      if (seq != _seq) return;
      state = state.copyWith(phase: AssignPhase.failed, loadError: e);
    }
  }

  /// 다른 활동을 고른다 (저장하지 않은 변경은 부르는 쪽이 먼저 확인한다)
  Future<void> selectActivity(int activityId) async {
    if (state.busy || activityId == state.activityId) return;
    final seq = ++_seq;
    state = state.copyWith(
      activityId: activityId,
      phase: AssignPhase.loading,
      draft: AssignDraft.empty,
      server: AssignDraft.empty,
      pool: AssignPool.empty,
      known: const {},
      conflict: false,
      clearConflictMessage: true,
      serverChanged: false,
      activeGroup: 0,
    );
    await _loadActivity(activityId, seq: seq, initial: true);
  }

  Future<(List<TransportGroupInfo>, List<ActivityParticipant>)> _fetch(
    int activityId,
  ) async {
    final results = await Future.wait([
      TransportApi.getGroups(activityId),
      ActivityApi.getParticipants(activityId),
    ]);
    final groups = results[0]
        .map((e) => TransportGroupInfo.fromJson(e as Map<String, dynamic>))
        .toList();
    final participants = results[1]
        .map((e) => ActivityParticipant.fromJson(e as Map<String, dynamic>))
        .toList();
    return (groups, participants);
  }

  Map<int, AssignPerson> _knownFrom(
    AssignPool pool,
    List<TransportGroupInfo> groups,
    Map<int, AssignPerson> previous,
  ) {
    final known = <int, AssignPerson>{...previous};
    for (final g in groups) {
      for (final m in g.members) {
        known[m.userId] = AssignPerson(
          userId: m.userId,
          name: m.name,
          distinctName: m.distinctName,
          studentNo: known[m.userId]?.studentNo,
        );
      }
    }
    for (final p in [...pool.candidates, ...pool.undecided, ...pool.alone]) {
      known[p.userId] = p;
    }
    return known;
  }

  int _firstOpenGroup(AssignDraft draft, [int from = 0]) {
    for (var i = from; i < draft.groupCount; i++) {
      if (!draft.isFull(i)) return i;
    }
    for (var i = 0; i < from && i < draft.groupCount; i++) {
      if (!draft.isFull(i)) return i;
    }
    return draft.groupCount == 0 ? 0 : draft.groupCount - 1;
  }

  Future<void> _loadActivity(
    int activityId, {
    required int seq,
    required bool initial,
  }) async {
    try {
      final (groups, participants) = await _fetch(activityId);
      if (seq != _seq) return;
      final pool = AssignPool.fromParticipants(participants);
      final server = AssignDraft.fromServer(groups);
      // 처음에는 비어 있어도 호차 하나를 보여 준다 (사람을 바로 넣을 수 있게)
      final draft = server.groupCount == 0 ? const AssignDraft([[]]) : server;
      state = state.copyWith(
        phase: AssignPhase.ready,
        pool: pool,
        known: _knownFrom(pool, groups, const {}),
        server: server,
        draft: draft,
        activeGroup: _firstOpenGroup(draft),
        serverChanged: false,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (_statusOf(e) == 404) {
        state = state.copyWith(phase: AssignPhase.gone, loadError: e);
      } else {
        state = state.copyWith(phase: AssignPhase.failed, loadError: e);
      }
    }
  }

  /// "다시 시도": 처음부터 다시 불러온다
  Future<void> retry({int? initialActivityId}) async {
    final id = state.activityId;
    if (id == null || state.activities.isEmpty) {
      await load(initialActivityId: initialActivityId);
      return;
    }
    final seq = ++_seq;
    state = state.copyWith(phase: AssignPhase.loading, clearLoadError: true);
    await _loadActivity(id, seq: seq, initial: true);
  }

  /// 서버 값을 다시 받는다 (앱 복귀, 당겨서 새로고침). 저장하지 않은 변경이 있으면 지우지 않는다:
  /// 후보와 서버의 배정만 새로 받고, 서버의 배정이 바뀌었다면 알린다 ([AssignState.serverChanged]).
  /// 실패하면 보이던 것을 그대로 둔다
  Future<void> refresh() async {
    final id = state.activityId;
    if (id == null || state.phase != AssignPhase.ready || state.busy) return;
    final seq = ++_seq;
    try {
      final (groups, participants) = await _fetch(id);
      if (seq != _seq || state.busy) return;
      final pool = AssignPool.fromParticipants(participants);
      final server = AssignDraft.fromServer(groups);
      final known = _knownFrom(pool, groups, state.known);
      if (!state.dirty) {
        final draft = server.groupCount == 0 ? const AssignDraft([[]]) : server;
        state = state.copyWith(
          pool: pool,
          known: known,
          server: server,
          draft: draft,
          activeGroup: state.activeGroup < draft.groupCount
              ? state.activeGroup
              : _firstOpenGroup(draft),
          serverChanged: false,
        );
      } else {
        state = state.copyWith(
          pool: pool,
          known: known,
          server: server,
          serverChanged: state.serverChanged || !server.sameAs(state.server),
        );
      }
    } catch (_) {
      // 갱신 실패는 보이던 내용을 그대로 둔다
    }
  }

  /// 화면의 배정을 서버의 배정으로 바꾼다 ("서버 배정으로 바꾸기")
  void adoptServer() {
    final draft = state.server.groupCount == 0
        ? const AssignDraft([[]])
        : state.server;
    state = state.copyWith(
      draft: draft,
      activeGroup: _firstOpenGroup(draft),
      serverChanged: false,
    );
  }

  // ------------------------------------------------------------ 배정 편집

  void selectGroup(int index) {
    if (state.busy || index < 0 || index >= state.draft.groupCount) return;
    state = state.copyWith(activeGroup: index);
  }

  /// 사람을 넣을 호차(선택한 호차)에 넣는다. 4명이 되면 다음에 비어 있는 호차로 옮겨 간다
  AssignAddResult addPerson(int userId) {
    if (state.busy) return AssignAddResult.noGroup;
    if (!state.pool.isCandidate(userId)) return AssignAddResult.notCandidate;
    final (draft, result) = state.draft.add(state.activeGroup, userId);
    if (result != AssignAddResult.added) return result;
    var active = state.activeGroup;
    if (draft.isFull(active)) {
      final next = _nextOpenGroup(draft, active);
      if (next != null) active = next;
    }
    state = state.copyWith(
      draft: draft,
      activeGroup: active,
      conflict: false,
      clearConflictMessage: true,
    );
    return AssignAddResult.added;
  }

  int? _nextOpenGroup(AssignDraft draft, int from) {
    for (var i = from + 1; i < draft.groupCount; i++) {
      if (!draft.isFull(i)) return i;
    }
    for (var i = 0; i < from; i++) {
      if (!draft.isFull(i)) return i;
    }
    return null;
  }

  void removePerson(int userId) {
    if (state.busy) return;
    final draft = state.draft.remove(userId);
    // 4명이던 호차에서 뺐다면 그 호차가 다시 넣을 수 있는 호차이다
    final from = state.draft.groupOf(userId);
    state = state.copyWith(
      draft: draft,
      activeGroup: from ?? state.activeGroup,
      conflict: false,
      clearConflictMessage: true,
    );
  }

  void addGroup() {
    if (state.busy) return;
    final draft = state.draft.addGroup();
    state = state.copyWith(draft: draft, activeGroup: draft.groupCount - 1);
  }

  void removeGroup(int index) {
    if (state.busy) return;
    final draft = state.draft.removeGroup(index);
    if (identical(draft, state.draft)) return;
    var active = state.activeGroup;
    if (draft.groupCount == 0) {
      state = state.copyWith(draft: const AssignDraft([[]]), activeGroup: 0);
      return;
    }
    if (active > index) active -= 1;
    if (active >= draft.groupCount) active = draft.groupCount - 1;
    state = state.copyWith(draft: draft, activeGroup: active);
  }

  /// 남은 사람을 앞 호차의 빈 자리부터 순서대로 채운다 (호차가 모자라면 새로 만든다)
  void fillRemaining() {
    if (state.busy) return;
    final draft = state.draft.fill([
      for (final p in state.unassigned) p.userId,
    ]);
    state = state.copyWith(
      draft: draft,
      activeGroup: _firstOpenGroup(draft),
      conflict: false,
      clearConflictMessage: true,
    );
  }

  // ------------------------------------------------------------ 저장과 초기화

  /// 서버가 준 한글 문구 (없으면 중앙 문구)
  String _messageOf(Object error) => ErrorMessages.of(error);

  /// 서버에 저장한다 (전체 교체). 서버의 새 배정이 화면의 기준이 된다
  Future<AssignSaveResult> save() async {
    final id = state.activityId;
    if (id == null || state.busy || state.blocker != null) {
      return AssignSaveResult.ignored;
    }
    final sent = state.draft.withoutEmpty();
    state = state.copyWith(
      saving: true,
      conflict: false,
      clearConflictMessage: true,
      clearLastMessage: true,
    );
    try {
      final data = await TransportApi.assign(id, sent.toRequest());
      final groups = data
          .map((e) => TransportGroupInfo.fromJson(e as Map<String, dynamic>))
          .toList();
      final server = AssignDraft.fromServer(groups);
      state = state.copyWith(
        saving: false,
        server: server,
        draft: server,
        known: _knownFrom(state.pool, groups, state.known),
        activeGroup: _firstOpenGroup(server),
        serverChanged: false,
      );
      return AssignSaveResult.saved;
    } catch (e) {
      final status = _statusOf(e);
      final concurrent = ErrorMessages.isConcurrent(e);
      if (status == 409 && !concurrent) {
        state = state.copyWith(
          saving: false,
          conflict: true,
          conflictMessage: _messageOf(e),
        );
        return AssignSaveResult.conflict;
      }
      if (concurrent || status == 400 || status == 404) {
        // 부원이나 활동이 바뀌었거나 다른 임원이 함께 저장했을 수 있다: 후보를 다시 받아 맞춘다 (화면의 배정은 지우지 않는다)
        state = state.copyWith(saving: false, lastMessage: _messageOf(e));
        await refresh();
        return AssignSaveResult.rejected;
      }
      // 응답이 없거나 서버 오류: 서버에 저장됐는지 모른다. 서버의 실제 상태를 받아 본다
      return _verifyAfterFailure(id, sent);
    }
  }

  Future<AssignSaveResult> _verifyAfterFailure(int id, AssignDraft sent) async {
    try {
      final (groups, participants) = await _fetch(id);
      final pool = AssignPool.fromParticipants(participants);
      final server = AssignDraft.fromServer(groups);
      final known = _knownFrom(pool, groups, state.known);
      if (server.sameAs(sent)) {
        state = state.copyWith(
          saving: false,
          pool: pool,
          known: known,
          server: server,
          draft: server,
          activeGroup: _firstOpenGroup(server),
          serverChanged: false,
        );
        return AssignSaveResult.savedDespiteError;
      }
      state = state.copyWith(
        saving: false,
        pool: pool,
        known: known,
        server: server,
        serverChanged: false,
      );
      return AssignSaveResult.notSaved;
    } catch (_) {
      state = state.copyWith(saving: false);
      return AssignSaveResult.unverified;
    }
  }

  /// 전체 초기화 (확인은 부르는 쪽이 먼저 받는다)
  Future<AssignResetResult> resetAll() async {
    final id = state.activityId;
    if (id == null || state.busy) return AssignResetResult.ignored;
    state = state.copyWith(
      resetting: true,
      conflict: false,
      clearConflictMessage: true,
      clearLastMessage: true,
    );
    try {
      await TransportApi.reset(id);
      state = state.copyWith(
        resetting: false,
        server: AssignDraft.empty,
        draft: const AssignDraft([[]]),
        activeGroup: 0,
        serverChanged: false,
      );
      return AssignResetResult.done;
    } catch (e) {
      if (_statusOf(e) == 409 && !ErrorMessages.isConcurrent(e)) {
        state = state.copyWith(
          resetting: false,
          conflict: true,
          conflictMessage: _messageOf(e),
        );
        return AssignResetResult.conflict;
      }
      // 서버에서는 지워졌을 수 있다: 서버의 실제 상태를 받아 본다
      try {
        final (groups, participants) = await _fetch(id);
        final pool = AssignPool.fromParticipants(participants);
        final server = AssignDraft.fromServer(groups);
        final known = _knownFrom(pool, groups, state.known);
        if (server.groupCount == 0) {
          state = state.copyWith(
            resetting: false,
            pool: pool,
            known: known,
            server: server,
            draft: const AssignDraft([[]]),
            activeGroup: 0,
          );
          return AssignResetResult.done;
        }
        state = state.copyWith(
          resetting: false,
          pool: pool,
          known: known,
          server: server,
          lastMessage: _messageOf(e),
        );
      } catch (_) {
        state = state.copyWith(resetting: false, lastMessage: _messageOf(e));
      }
      return AssignResetResult.failed;
    }
  }
}

final transportAssignProvider =
    StateNotifierProvider.autoDispose<TransportAssignNotifier, AssignState>((
      ref,
    ) {
      // 로그인한 사람이 바뀌면 새로 시작한다
      ref.watch(authProvider.select((state) => state.user?.id));
      return TransportAssignNotifier();
    });
