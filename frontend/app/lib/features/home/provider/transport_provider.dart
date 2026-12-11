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

class TransportNotifier extends StateNotifier<TransportState> {
  TransportNotifier() : super(const TransportState());

  // 택시 그룹 조회
  Future<void> loadGroups(int activityId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final data = await TransportApi.getGroups(activityId);
      final groups = data
          .map((json) => TransportGroupInfo.fromJson(json))
          .toList();
      state = state.copyWith(groups: groups, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '그룹 정보를 불러오지 못했습니다.',
      );
    }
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
