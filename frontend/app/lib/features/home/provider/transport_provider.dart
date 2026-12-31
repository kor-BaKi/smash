import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/transport_api.dart';
import '../model/transport_model.dart';

class TransportState {
  final List<TransportGroupInfo> groups;
  final bool isLoading;
  final String? errorMessage;

  const TransportState({
    this.groups = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  TransportState copyWith({
    List<TransportGroupInfo>? groups,
    bool? isLoading,
    String? errorMessage,
  }) {
    return TransportState(
      groups: groups ?? this.groups,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

/// 앱으로 돌아올 때 호차를 다시 받는 최소 간격
const transportMinInterval = Duration(seconds: 30);

class TransportNotifier extends StateNotifier<TransportState> {
  TransportNotifier({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const TransportState());

  /// 간격 계산에만 쓴다
  final DateTime Function() _now;
  DateTime? _lastDone;

  /// 가장 최근에 시작한 요청만 결과를 반영한다 (늦게 온 옛 응답이 덮어쓰지 않게)
  int _seq = 0;

  // 택시 그룹 조회
  // silent이면 불러오는 중 표시를 켜지 않고, 실패해도 보이던 것을 그대로 둔다 (새로고침과 앱 복귀)
  Future<void> loadGroups(int activityId, {bool silent = false}) async {
    final seq = ++_seq;
    if (!silent) state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final data = await TransportApi.getGroups(activityId);
      if (!mounted || seq != _seq) return;
      _lastDone = _now();
      final groups = data
          .map((json) => TransportGroupInfo.fromJson(json))
          .toList();
      state = state.copyWith(groups: groups, isLoading: false);
    } catch (e) {
      if (!mounted || seq != _seq) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: silent && !state.isLoading
            ? state.errorMessage
            : '그룹 정보를 불러오지 못했습니다.',
      );
    }
  }

  /// 앱으로 돌아왔을 때: 받는 중이거나 마지막으로 받은 지 [transportMinInterval]이 지나지 않았으면 받지 않는다
  Future<void> refreshIfStale(int activityId) async {
    if (state.isLoading) return;
    final last = _lastDone;
    if (last != null && _now().difference(last) < transportMinInterval) return;
    await loadGroups(activityId, silent: true);
  }

  // 내가 속한 그룹 찾기 (부원)
  TransportGroupInfo? findMyGroup(int userId) {
    for (final group in state.groups) {
      if (group.members.any((m) => m.userId == userId)) {
        return group;
      }
    }
    return null;
  }
}

final transportByActivityProvider =
    StateNotifierProvider.family<TransportNotifier, TransportState, int>((
      ref,
      activityId,
    ) {
      return TransportNotifier();
    });
