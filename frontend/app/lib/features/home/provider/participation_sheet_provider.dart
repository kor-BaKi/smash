import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/activity_api.dart';
import '../../../core/api/member_register_api.dart';
import '../../../core/api/transport_api.dart';
import '../model/activity_detail_model.dart';
import '../model/member_register_model.dart';
import '../model/participation_sheet_model.dart';

/// 참여 현황 시트가 보는 활동: 활동, 그 활동의 조(미응답 계산용), 임원인가
typedef ParticipationSheetKey = ({int activityId, int groupId, bool isAdmin});

enum SheetPhase {
  /// 처음 불러오는 중
  loading,

  /// 응답 목록을 받았다
  ready,

  /// 불러오지 못했다 (다시 시도)
  failed,

  /// 활동을 찾을 수 없다 (404)
  gone,
}

/// 응답 목록 말고 임원에게만 더 받는 것(미응답 계산용 조원, 호차 유무)의 상태
enum SheetSideStatus { idle, loading, ready, failed }

class ParticipationSheetState {
  const ParticipationSheetState({
    this.phase = SheetPhase.loading,
    this.detail,
    this.loadError,
    this.members = const [],
    this.membersStatus = SheetSideStatus.idle,
    this.hasTransport,
    this.transportStatus = SheetSideStatus.idle,
  });

  final SheetPhase phase;

  /// 서버가 준 활동 응답 (summary와 응답별 이름 목록)
  final ActivityDetail? detail;
  final Object? loadError;

  /// 활동의 조 전체 부원 (임원이 미응답을 계산하는 데 쓴다)
  final List<RegisteredMember> members;
  final SheetSideStatus membersStatus;

  /// 이 활동에 호차 배정이 있는가 (모르면 null: 호출 전이나 실패)
  final bool? hasTransport;
  final SheetSideStatus transportStatus;

  /// 이 활동에 응답하지 않은 부원 (조원을 받았고 응답 목록도 있을 때만)
  List<ParticipantInfo>? get noResponse {
    final d = detail;
    if (d == null || membersStatus != SheetSideStatus.ready) return null;
    return computeNoResponse(members: members, detail: d);
  }

  /// 참여 쪽 사람들(참여, 이월, 타조참, 자유참석)의 줄: 이름 가나다 순
  List<ResponseRow> get participating {
    final d = detail;
    return d == null ? const [] : participatingRows(d);
  }

  /// 불참한 사람들의 줄: 이름 가나다 순
  List<ResponseRow> get absent {
    final d = detail;
    return d == null ? const [] : absentRows(d);
  }

  /// 미응답 사람들의 줄 (조원을 받지 못했거나 받는 중이면 null)
  List<ResponseRow>? get noResponseRowsOrNull {
    final people = noResponse;
    return people == null ? null : noResponseRows(people);
  }

  ParticipationSheetState copyWith({
    SheetPhase? phase,
    ActivityDetail? detail,
    Object? loadError,
    bool clearLoadError = false,
    List<RegisteredMember>? members,
    SheetSideStatus? membersStatus,
    bool? hasTransport,
    SheetSideStatus? transportStatus,
  }) {
    return ParticipationSheetState(
      phase: phase ?? this.phase,
      detail: detail ?? this.detail,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      members: members ?? this.members,
      membersStatus: membersStatus ?? this.membersStatus,
      hasTransport: hasTransport ?? this.hasTransport,
      transportStatus: transportStatus ?? this.transportStatus,
    );
  }
}

int? _statusOf(Object error) =>
    error is DioException ? error.response?.statusCode : null;

/// 활동 하나의 응답 현황. 서버 호출은 기존 API 그대로이다 (오류 종류를 알아야 해서 예외를 삼키지 않는 같은 함수를 직접 부른다):
/// - 모두: `GET /activities/{id}` (응답별 이름 목록과 인원 수. 불참 이름도 서버가 모두에게 준다)
/// - 임원만: `GET /admin/groups/{조}/members` (미응답 계산), `GET /activities/{id}/transport-groups` (호차 배정이 있는가)
///
/// 응답 목록이 실패하면 시트 전체가 실패이고, 임원용 추가 정보가 실패하면 그 구역(미응답, 호차 버튼 문구)만 안내로 바뀐다.
class ParticipationSheetNotifier
    extends StateNotifier<ParticipationSheetState> {
  ParticipationSheetNotifier(this.key) : super(const ParticipationSheetState());

  final ParticipationSheetKey key;
  int _seq = 0;

  /// 받는다. [silent]이면 보이던 내용을 그대로 두고 조용히 바꾼다 (당겨서 새로고침)
  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.detail == null) {
      state = state.copyWith(phase: SheetPhase.loading, clearLoadError: true);
    }
    if (key.isAdmin) {
      state = state.copyWith(
        membersStatus: state.membersStatus == SheetSideStatus.ready
            ? SheetSideStatus.ready
            : SheetSideStatus.loading,
        transportStatus: state.transportStatus == SheetSideStatus.ready
            ? SheetSideStatus.ready
            : SheetSideStatus.loading,
      );
    }
    await Future.wait([
      _loadDetail(seq),
      if (key.isAdmin) _loadMembers(seq),
      if (key.isAdmin) _loadTransport(seq),
    ]);
  }

  Future<void> _loadDetail(int seq) async {
    try {
      final data = await ActivityApi.getActivityDetail(key.activityId);
      if (seq != _seq) return;
      state = state.copyWith(
        phase: SheetPhase.ready,
        detail: ActivityDetail.fromJson(data),
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (_statusOf(e) == 404) {
        state = state.copyWith(phase: SheetPhase.gone, loadError: e);
      } else if (state.detail == null) {
        state = state.copyWith(phase: SheetPhase.failed, loadError: e);
      }
      // 이미 보던 내용이 있으면 갱신 실패는 그대로 둔다
    }
  }

  Future<void> _loadMembers(int seq) async {
    try {
      final data = await MemberRegisterApi.getGroupMembers(key.groupId);
      if (seq != _seq) return;
      state = state.copyWith(
        members: [
          for (final e in data)
            RegisteredMember.fromJson(e as Map<String, dynamic>),
        ],
        membersStatus: SheetSideStatus.ready,
      );
    } catch (_) {
      if (seq != _seq) return;
      if (state.membersStatus != SheetSideStatus.ready) {
        state = state.copyWith(membersStatus: SheetSideStatus.failed);
      }
    }
  }

  Future<void> _loadTransport(int seq) async {
    try {
      final data = await TransportApi.getGroups(key.activityId);
      if (seq != _seq) return;
      state = state.copyWith(
        hasTransport: data.isNotEmpty,
        transportStatus: SheetSideStatus.ready,
      );
    } catch (_) {
      if (seq != _seq) return;
      if (state.transportStatus != SheetSideStatus.ready) {
        state = state.copyWith(transportStatus: SheetSideStatus.failed);
      }
    }
  }

  /// 미응답 구역만 다시 시도한다 (임원)
  Future<void> retryNoResponse() async {
    if (!key.isAdmin) return;
    final seq = _seq;
    state = state.copyWith(membersStatus: SheetSideStatus.loading);
    await _loadMembers(seq);
  }
}

final participationSheetProvider = StateNotifierProvider.autoDispose
    .family<
      ParticipationSheetNotifier,
      ParticipationSheetState,
      ParticipationSheetKey
    >((ref, key) => ParticipationSheetNotifier(key));
