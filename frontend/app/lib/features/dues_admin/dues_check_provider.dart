import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/dues_filter_storage.dart';
import '../dues_member/dues_member_models.dart' show MyDuesLevel;
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_provider.dart';
import 'dues_admin_remote.dart';

// 갤러리와 테스트가 가짜로 바꿔 끼운다
export '../../core/storage/dues_filter_storage.dart';

/// 납부 확인 화면의 상태
class DuesCheckState {
  const DuesCheckState({
    this.phase = DuesPhase.loading,
    this.gone = false,
    this.detail,
    this.today,
    this.members = const [],
    this.groupId,
    this.unconfirmedOnly = false,
    this.kept = const {},
    this.busy = const {},
    this.reminding = false,
    this.reminded = const {},
  });

  final DuesPhase phase;

  /// 회차가 없어졌다 (다른 임원이 지웠다)
  final bool gone;
  final DuesRoundDetail? detail;
  final DateTime? today;

  /// 화면에 보이는 순서. 받을 때만 정렬하고, 체크한 뒤에는 순서를 바꾸지 않는다
  final List<DuesMember> members;

  /// 고른 조 (null이면 전체)
  final int? groupId;

  /// "송금 확인 안 된 사람만 보기"
  final bool unconfirmedOnly;

  /// [unconfirmedOnly]일 때 방금 확인했지만 줄이 사라지지 않게 남겨 두는 부원
  final Set<int> kept;

  /// 저장 중인 부원 (그 줄만 잠근다)
  final Set<int> busy;
  final bool reminding;

  /// 오늘 이미 독촉을 보낸 범위 (null은 전체. 서버도 전체와 조를 따로 센다)
  final Set<int?> reminded;

  DuesGroupStatus? get group =>
      detail?.groups.where((g) => g.groupId == groupId).firstOrNull;

  /// 고른 범위의 부원 (합계와 독촉의 기준. [unconfirmedOnly]와 상관없다)
  Iterable<DuesMember> get scope =>
      groupId == null ? members : members.where((m) => m.groupId == groupId);

  /// 목록에 보일 부원
  List<DuesMember> get visible => [
    for (final m in scope)
      if (!unconfirmedOnly || !m.confirmed || kept.contains(m.userId)) m,
  ];

  int get checkedCount => scope.where((m) => m.checked).length;
  int get unpaidCount => scope.where((m) => !m.checked).length;

  /// 체크한 부원의 금액을 모두 더한 값 (요일마다 금액이 다르다)
  int get checkedAmount {
    final amounts = {
      for (final g in detail?.groups ?? const <DuesGroupStatus>[])
        g.groupId: g.amount,
    };
    return scope
        .where((m) => m.checked)
        .fold(0, (sum, m) => sum + (amounts[m.groupId] ?? 0));
  }

  /// 고른 범위의 예상 금액 (서버 값)
  int get expected => group?.expected ?? detail?.totalExpected ?? 0;

  bool get remindedToday => reminded.contains(groupId);

  DuesCheckState copyWith({
    List<DuesMember>? members,
    bool? unconfirmedOnly,
    Set<int>? kept,
    Set<int>? busy,
    bool? reminding,
    Set<int?>? reminded,
  }) => DuesCheckState(
    phase: phase,
    gone: gone,
    detail: detail,
    today: today,
    members: members ?? this.members,
    groupId: groupId,
    unconfirmedOnly: unconfirmedOnly ?? this.unconfirmedOnly,
    kept: kept ?? this.kept,
    busy: busy ?? this.busy,
    reminding: reminding ?? this.reminding,
    reminded: reminded ?? this.reminded,
  );
}

/// 부원별 납부 체크와 독촉.
///
/// - 누르면 화면을 먼저 바꾸고, 실패하면 원래대로 돌린다. 자동으로 다시 보내지 않는다
/// - 결과를 모르면(시간 초과 등) 목록을 다시 받아 서버의 값으로 맞춘다
/// - 체크하기 전에 떠난 목록 응답이 늦게 와도 그 부원의 새 상태를 덮지 않는다 ([_changedAt])
class DuesCheckNotifier extends StateNotifier<DuesCheckState> {
  DuesCheckNotifier(this._remote, this._storage, this.roundId)
    : super(const DuesCheckState());

  final DuesAdminRemote _remote;
  final DuesFilterStorage _storage;
  final int roundId;

  /// 목록 요청과 체크의 앞뒤를 가리는 번호 (시각이 아니다)
  int _clock = 0;
  int _fetchSeq = 0;
  Future<bool>? _latest;

  /// 부원별로 마지막 체크가 시작되거나 끝난 때
  final Map<int, int> _changedAt = {};

  /// 저장 중인 부원의 원래 상태 (실패하면 이 값으로 돌아간다)
  final Map<int, MyDuesLevel> _before = {};

  /// 처음 연다. [groupId]는 조별 현황에서 누른 조, [myGroupId]는 내 조.
  /// 누른 조 → 마지막에 고른 조 → 내 조 순서로 고르고, 회차에 없는 조면 전체다
  Future<void> open({int? groupId, int? myGroupId, DateTime? today}) async {
    state = DuesCheckState(today: today);
    var picked = groupId;
    if (picked == null) {
      final saved = await _storage.read();
      picked = saved == null ? myGroupId : saved.groupId;
    } else {
      await _storage.write(picked);
    }
    if (!mounted) return;
    state = DuesCheckState(today: today, groupId: picked);
    await refresh();
  }

  Future<void> retry() async {
    state = DuesCheckState(today: state.today, groupId: state.groupId);
    await refresh();
  }

  /// 다시 받는다. 받지 못하면 보이던 목록을 그대로 두고 false
  Future<bool> refresh() {
    final seq = ++_fetchSeq;
    return _latest = _fetch(seq, ++_clock);
  }

  Future<bool> _fetch(int seq, int startedAt) async {
    try {
      final result = await _remote.fetchDetail(roundId);
      if (!mounted) return false;
      // 더 늦게 떠난 요청이 있으면 그 결과를 따른다
      if (seq != _fetchSeq) return _latest!;
      _land(result, startedAt);
      return true;
    } catch (e) {
      if (!mounted) return false;
      if (seq != _fetchSeq) return _latest!;
      final gone = duesErrorKindOf(e) == DuesErrorKind.notFound;
      if (gone || state.phase != DuesPhase.ready) {
        state = DuesCheckState(
          phase: DuesPhase.failed,
          gone: gone,
          today: state.today,
          groupId: state.groupId,
        );
      }
      return false;
    }
  }

  void _land(DuesDetailResult result, int startedAt) {
    final shown = {for (final m in state.members) m.userId: m.level};
    final members = [
      for (final m in result.detail.members)
        () {
          final id = m.userId;
          if (_before.containsKey(id)) {
            // 저장이 실패로 끝나면 서버의 값으로 돌아간다
            _before[id] = m.level;
            return m.withLevel(shown[id] ?? m.level);
          }
          return (_changedAt[id] ?? 0) > startedAt
              ? m.withLevel(shown[id] ?? m.level)
              : m;
        }(),
    ];
    final today = result.serverToday ?? state.today;
    final groupId = state.groupId;
    state = DuesCheckState(
      phase: DuesPhase.ready,
      detail: result.detail,
      today: today,
      members: sortDuesMembers(members),
      groupId: result.detail.groups.any((g) => g.groupId == groupId)
          ? groupId
          : null,
      unconfirmedOnly: state.unconfirmedOnly,
      busy: state.busy,
      reminding: state.reminding,
      // 날이 바뀌면 다시 보낼 수 있다
      reminded: today == state.today ? state.reminded : const {},
    );
  }

  /// 조를 고르고 기기에 기억한다
  void pickGroup(int? groupId) {
    final s = state;
    if (s.groupId == groupId) return;
    _storage.write(groupId);
    state = DuesCheckState(
      phase: s.phase,
      detail: s.detail,
      today: s.today,
      members: s.members,
      groupId: groupId,
      unconfirmedOnly: s.unconfirmedOnly,
      busy: s.busy,
      reminding: s.reminding,
      reminded: s.reminded,
    );
  }

  void showUnconfirmedOnly(bool value) =>
      state = state.copyWith(unconfirmedOnly: value, kept: const {});

  void _show(int userId, MyDuesLevel level) => state = state.copyWith(
    members: [
      for (final m in state.members)
        if (m.userId == userId) m.withLevel(level) else m,
    ],
  );

  /// 체크(송금 확인)하거나 미납으로 되돌린다. 그 부원을 저장 중이면 아무것도 하지 않고 null을 돌려준다
  Future<DuesWriteResult?> setPaid(int userId, bool paid) async {
    final member = state.members.where((m) => m.userId == userId).firstOrNull;
    if (member == null || state.busy.contains(userId)) return null;
    final target = paid ? MyDuesLevel.confirmed : MyDuesLevel.none;
    _before[userId] = member.level;
    _changedAt[userId] = ++_clock;
    _show(userId, target);
    state = state.copyWith(
      busy: {...state.busy, userId},
      kept: {...state.kept, userId},
    );
    DuesWriteResult result;
    try {
      final saved = await _remote.setPayment(roundId, userId, paid);
      _settle(userId, saved);
      result = const DuesWriteResult.ok();
    } catch (e) {
      _settle(userId, _before[userId]!);
      result = await _afterFailure(duesErrorKindOf(e), userId, target);
    }
    if (mounted) state = state.copyWith(busy: {...state.busy}..remove(userId));
    return result;
  }

  void _settle(int userId, MyDuesLevel level) {
    _before.remove(userId);
    _changedAt[userId] = ++_clock;
    if (mounted) _show(userId, level);
  }

  Future<DuesWriteResult> _afterFailure(
    DuesErrorKind kind,
    int userId,
    MyDuesLevel target,
  ) async {
    switch (kind) {
      case DuesErrorKind.unknownOutcome:
        if (!mounted || !await refresh()) return DuesWriteResult.failed(kind);
        final landed = state.members.any(
          (m) => m.userId == userId && m.level == target,
        );
        return landed
            ? const DuesWriteResult.ok()
            : const DuesWriteResult.failed(DuesErrorKind.failed);
      case DuesErrorKind.notFound ||
          DuesErrorKind.notActive ||
          DuesErrorKind.concurrent:
        // 부원이 활동 중이 아니거나 조에서 빠졌거나, 다른 임원이 함께 바꿨다: 최신 목록으로 바꾼다
        if (mounted) await refresh();
        return DuesWriteResult.failed(kind);
      default:
        return DuesWriteResult.failed(kind);
    }
  }

  /// 갤러리에서 이미 보낸 장면을 보이려는 것 (앱에서는 쓰지 않는다)
  void previewReminded(int groupId) =>
      state = state.copyWith(reminded: {groupId});

  /// 고른 범위의 미납 부원에게 알림을 보낸다. **결과를 몰라도 자동으로 다시 보내지 않는다** (서버가 하루 한 번을 지킨다)
  Future<DuesWriteResult> remind() async {
    if (state.reminding) {
      return const DuesWriteResult.failed(DuesErrorKind.failed);
    }
    final scope = state.groupId;
    state = state.copyWith(reminding: true);
    DuesErrorKind? error;
    try {
      await _remote.remind(roundId, scope);
    } catch (e) {
      error = duesErrorKindOf(e);
    }
    if (mounted) {
      final sent = error == null || error == DuesErrorKind.alreadySent;
      state = state.copyWith(
        reminding: false,
        reminded: sent ? {...state.reminded, scope} : null,
      );
      if (error == DuesErrorKind.notFound || error == DuesErrorKind.invalid) {
        await refresh();
      }
    }
    return error == null
        ? const DuesWriteResult.ok()
        : DuesWriteResult.failed(error);
  }
}

final duesCheckProvider = StateNotifierProvider.autoDispose
    .family<DuesCheckNotifier, DuesCheckState, int>(
      (ref, roundId) => DuesCheckNotifier(
        ref.watch(duesAdminRemoteProvider),
        ref.watch(duesFilterStorageProvider),
        roundId,
      ),
    );
