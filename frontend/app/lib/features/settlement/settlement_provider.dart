import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/taxi_settlement_api.dart';
import '../../core/error/error_messages.dart';
import '../home/provider/auth_provider.dart';
import 'settlement_model.dart';

/// 정산 화면이 어떤 모습인가
enum SettlementPhase {
  /// 처음 불러오는 중
  loading,

  /// 정산이 아직 없다 (404): 등록 화면
  none,

  /// 정산이 있다: 결제자 화면이나 탑승자 화면
  ready,

  /// 이 호차의 탑승자가 아니다 (403)
  forbidden,

  /// 불러오지 못했다 (네트워크, 서버 오류)
  failed,
}

/// 정산 하나를 가리키는 키 (활동과 호차)
typedef SettlementKey = ({int activityId, int groupId});

/// 등록할 값 (보내는 값은 서버 API 그대로)
class SettlementInput {
  const SettlementInput({
    required this.totalAmount,
    required this.bank,
    required this.account,
    required this.notify,
  });

  final int totalAmount;
  final String bank;
  final String account;
  final bool notify;

  /// 계좌번호가 로그나 오류 보고에 섞이지 않게 숨긴다
  @override
  String toString() => 'SettlementInput(total: $totalAmount, notify: $notify)';
}

/// 등록 결과
enum SettlementCreateResult {
  /// 등록됐다
  created,

  /// 이미 정산이 있었다 (409, 또는 실패한 줄 알았는데 서버에는 등록돼 있었다): 서버 값을 보인다
  alreadyExisted,

  /// 다른 요청과 겹쳐서 등록되지 않았다 (409 CONCURRENT_REQUEST). 입력은 그대로 두고, 다시 등록하기 전에 먼저 조회한다
  concurrent,

  /// 탑승자가 아니다 (403)
  forbidden,

  /// 호차나 활동이 없다 (404)
  groupGone,

  /// 입력이 거절됐다 (400)
  invalid,

  /// 실패했다 (네트워크, 서버 오류). 서버에 등록됐는지는 알 수 없다: 다시 등록하기 전에 먼저 조회한다
  failed,

  /// 다른 요청이 진행 중이라 아무것도 하지 않았다
  busy,
}

enum SettlementDeleteResult { deleted, failed, concurrent, forbidden, busy }

/// 납부 확인(PATCH) 결과. 응답을 놓쳤을 뿐 처리됐을 수 있어서,
/// 실패하면 서버에서 다시 받아 실제 상태를 확인한다
enum SettlementToggleResult {
  /// 이미 같은 사람의 요청이 진행 중이거나 대상이 없어 아무것도 하지 않았다
  ignored,

  /// 정상 처리됐다
  done,

  /// 요청은 실패했지만 서버를 다시 받아 보니 눌렀던 결과대로 처리돼 있었다 (응답만 놓쳤다)
  appliedDespiteError,

  /// 다른 요청과 겹쳐서 처리되지 않았다 (409 CONCURRENT_REQUEST): 서버 상태로 맞추거나 눌렀던 것을 되돌렸다
  concurrent,

  /// 요청이 실패했고 서버를 다시 받아 보니 처리되지 않았다: 서버 상태로 맞췄다
  notApplied,

  /// 요청이 실패했고 서버 상태도 확인하지 못했다: 눌렀던 것을 되돌렸다
  revertedUnverified,
}

class SettlementState {
  const SettlementState({
    this.phase = SettlementPhase.loading,
    this.info,
    this.submitting = false,
    this.deleting = false,
    this.busyUserIds = const {},
    this.loadError,
  });

  final SettlementPhase phase;
  final SettlementInfo? info;

  /// 등록 요청이 진행 중이다
  final bool submitting;

  /// 삭제 요청이 진행 중이다
  final bool deleting;

  /// 확인 처리(PATCH)가 진행 중인 탑승자
  final Set<int> busyUserIds;

  /// 불러오기 실패의 원인 (문구는 화면이 만든다)
  final Object? loadError;

  SettlementState copyWith({
    SettlementPhase? phase,
    SettlementInfo? info,
    bool clearInfo = false,
    bool? submitting,
    bool? deleting,
    Set<int>? busyUserIds,
    Object? loadError,
    bool clearLoadError = false,
  }) => SettlementState(
    phase: phase ?? this.phase,
    info: clearInfo ? null : (info ?? this.info),
    submitting: submitting ?? this.submitting,
    deleting: deleting ?? this.deleting,
    busyUserIds: busyUserIds ?? this.busyUserIds,
    loadError: clearLoadError ? null : (loadError ?? this.loadError),
  );
}

int? _statusOf(Object error) =>
    error is DioException ? error.response?.statusCode : null;

/// 호차 하나의 정산: 불러오기, 등록, 납부 확인, 삭제. 서버 호출은 [TaxiSettlementApi]의 경로와 값 그대로이다
/// (조회는 오류 종류를 알아야 해서 같은 경로를 직접 부른다).
class SettlementNotifier extends StateNotifier<SettlementState> {
  SettlementNotifier(this.key) : super(const SettlementState());

  final SettlementKey key;

  /// 가장 최근에 시작한 불러오기만 결과를 반영한다
  int _loadSeq = 0;

  /// 등록 요청이 결과를 모른 채 끝났다 (네트워크나 서버 오류): 다음 등록 전에 먼저 조회한다
  bool _createUncertain = false;

  Future<Map<String, dynamic>> _fetch() async {
    final response = await ApiClient.instance.get(
      '/activities/${key.activityId}/transport-groups/${key.groupId}/settlement',
    );
    return Map<String, dynamic>.from(response.data['data'] as Map);
  }

  /// 서버 값으로 맞춘다. [silent]이면 보이는 내용을 그대로 두고 조용히 바꾼다 (실패해도 보이던 것은 그대로).
  /// 404는 "아직 정산이 없음"이다 (화면을 연 쪽이 호차가 있음을 알고 있다).
  /// 서버의 답을 받아 화면에 반영했으면 true (정산 없음 404, 탑승자 아님 403도 답이다), 받지 못했으면 false.
  Future<bool> load({bool silent = false}) async {
    final seq = ++_loadSeq;
    if (!silent && state.info == null) {
      state = state.copyWith(
        phase: SettlementPhase.loading,
        clearLoadError: true,
      );
    }
    try {
      final info = SettlementInfo.fromJson(await _fetch());
      if (seq != _loadSeq) return true;
      state = state.copyWith(
        phase: SettlementPhase.ready,
        info: info,
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _loadSeq) return true;
      final status = _statusOf(e);
      if (status == 404) {
        state = state.copyWith(
          phase: SettlementPhase.none,
          clearInfo: true,
          clearLoadError: true,
        );
        return true;
      } else if (status == 403) {
        state = state.copyWith(
          phase: SettlementPhase.forbidden,
          clearInfo: true,
        );
        return true;
      } else if (state.info == null) {
        state = state.copyWith(phase: SettlementPhase.failed, loadError: e);
      }
      // 이미 정산을 보고 있었다면 갱신 실패는 보이던 내용을 그대로 둔다
      return false;
    }
    return true;
  }

  /// 정산을 등록한다. 중복 등록을 막으려고:
  /// - 요청 중에는 다시 부르지 않는다 ([SettlementCreateResult.busy])
  /// - 지난 요청이 결과를 모른 채 끝났다면 먼저 조회해서, 이미 등록돼 있으면 등록하지 않고 그 정산을 보인다
  /// - 409를 받으면 정산을 다시 불러와 보인다
  Future<SettlementCreateResult> create(SettlementInput input) async {
    if (state.submitting) return SettlementCreateResult.busy;
    state = state.copyWith(submitting: true);
    try {
      if (_createUncertain) {
        try {
          final existing = SettlementInfo.fromJson(await _fetch());
          _createUncertain = false;
          state = state.copyWith(
            phase: SettlementPhase.ready,
            info: existing,
            submitting: false,
          );
          return SettlementCreateResult.alreadyExisted;
        } catch (e) {
          final status = _statusOf(e);
          if (status == 403) {
            state = state.copyWith(
              phase: SettlementPhase.forbidden,
              submitting: false,
            );
            return SettlementCreateResult.forbidden;
          }
          if (status != 404) {
            // 조회도 안 된다: 아직 알 수 없다
            state = state.copyWith(submitting: false);
            return SettlementCreateResult.failed;
          }
          // 404: 아직 등록되지 않았다. 이어서 등록한다
        }
      }
      final data = await TaxiSettlementApi.create(
        key.activityId,
        key.groupId,
        input.totalAmount,
        input.bank,
        input.account,
        sendNotification: input.notify,
      );
      _createUncertain = false;
      state = state.copyWith(
        phase: SettlementPhase.ready,
        info: SettlementInfo.fromJson(Map<String, dynamic>.from(data)),
        submitting: false,
        clearLoadError: true,
      );
      return SettlementCreateResult.created;
    } catch (e) {
      final status = _statusOf(e);
      state = state.copyWith(submitting: false);
      if (ErrorMessages.isConcurrent(e)) {
        _createUncertain = true;
        return SettlementCreateResult.concurrent;
      }
      switch (status) {
        case 409:
          await load();
          return SettlementCreateResult.alreadyExisted;
        case 403:
          state = state.copyWith(phase: SettlementPhase.forbidden);
          return SettlementCreateResult.forbidden;
        case 404:
          return SettlementCreateResult.groupGone;
        case 400:
          return SettlementCreateResult.invalid;
        default:
          // 응답이 없거나 서버 오류: 서버에 등록됐는지 알 수 없다
          _createUncertain = true;
          return SettlementCreateResult.failed;
      }
    }
  }

  /// 결제자가 탑승자 한 명의 납부 확인을 지금 보이는 것의 반대로 바꾼다. 서버에는 바꿀 값을 보낸다. 화면은 바로 바꿔 보이고(낙관적),
  /// 끝나면 서버에서 다시 받아 맞춘다. 같은 사람의 요청이 진행 중이면 무시한다 ([SettlementToggleResult.ignored]).
  ///
  /// 시간 초과나 네트워크 오류로 실패해도 처리됐을 수 있다. 그래서 실패하면 되돌리기 전에
  /// 서버의 실제 상태를 먼저 받아 맞추고, 그것마저 실패했을 때만 눌렀던 것을 되돌린다.
  Future<SettlementToggleResult> togglePayment(int userId) async {
    final info = state.info;
    if (info == null || state.busyUserIds.contains(userId)) {
      return SettlementToggleResult.ignored;
    }
    final before = info.paymentOf(userId);
    if (before == null) return SettlementToggleResult.ignored;
    final expectedPaid = !before.isPaid;
    state = state.copyWith(
      busyUserIds: {...state.busyUserIds, userId},
      info: info.withPayments([
        for (final p in info.payments)
          if (p.userId == userId)
            p.isPaid
                ? p.copyWith(isPaid: false, clearPaidAt: true)
                : p.copyWith(isPaid: true)
          else
            p,
      ]),
    );
    Object? error;
    try {
      await TaxiSettlementApi.setPayment(info.id, userId, expectedPaid);
    } catch (e) {
      error = e;
    }
    // 요청 중 잠금은 서버 상태를 받는 동안에도 유지한다 (그 사이 다시 누를 수 없다)
    final verified = await load(silent: true);
    state = state.copyWith(busyUserIds: {...state.busyUserIds}..remove(userId));
    if (error == null) return SettlementToggleResult.done;
    if (!verified) {
      final current = state.info;
      state = state.copyWith(
        info: current?.withPayments([
          for (final p in current.payments)
            if (p.userId == userId) before else p,
        ]),
      );
      return ErrorMessages.isConcurrent(error)
          ? SettlementToggleResult.concurrent
          : SettlementToggleResult.revertedUnverified;
    }
    final now = state.info?.paymentOf(userId);
    if (now == null) {
      // 정산이 사라졌거나 권한이 바뀌었다: 화면이 그 상태를 보인다
      return SettlementToggleResult.ignored;
    }
    if (now.isPaid == expectedPaid) {
      return SettlementToggleResult.appliedDespiteError;
    }
    return ErrorMessages.isConcurrent(error)
        ? SettlementToggleResult.concurrent
        : SettlementToggleResult.notApplied;
  }

  /// 결제자가 정산을 삭제한다 (알림은 가지 않는다). 삭제하면 정산이 없는 상태가 된다
  Future<SettlementDeleteResult> delete() async {
    final info = state.info;
    if (info == null || state.deleting) return SettlementDeleteResult.busy;
    state = state.copyWith(deleting: true);
    try {
      await TaxiSettlementApi.delete(info.id);
      state = state.copyWith(
        phase: SettlementPhase.none,
        clearInfo: true,
        deleting: false,
      );
      return SettlementDeleteResult.deleted;
    } catch (e) {
      final status = _statusOf(e);
      state = state.copyWith(deleting: false);
      if (status == 404) {
        // 이미 없다: 같은 결과이다
        state = state.copyWith(phase: SettlementPhase.none, clearInfo: true);
        return SettlementDeleteResult.deleted;
      }
      if (status == 403) return SettlementDeleteResult.forbidden;
      // 응답을 놓쳤을 뿐 서버에서는 지워졌을 수 있다: 서버 상태를 받아 보고, 정산이 없으면 지워진 것이다
      await load(silent: true);
      return state.info == null && state.phase == SettlementPhase.none
          ? SettlementDeleteResult.deleted
          : ErrorMessages.isConcurrent(e)
          ? SettlementDeleteResult.concurrent
          : SettlementDeleteResult.failed;
    }
  }
}

/// 로그인한 사용자가 바뀌면 새로 만들어진다 (다른 사람의 정산이 잠깐이라도 보이지 않게)
final settlementProvider =
    StateNotifierProvider.family<
      SettlementNotifier,
      SettlementState,
      SettlementKey
    >((ref, key) {
      ref.watch(authProvider.select((state) => state.user?.id));
      return SettlementNotifier(key);
    });
