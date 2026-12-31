import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 조 관리와 새 학기 조 편성의 오류 종류 (서버 오류 코드로 가른다. 서버 문구는 쓰지 않는다)
enum GroupErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 활동 중이 아닌 계정 (409 MEMBER_NOT_ACTIVE)
  notActive,

  /// 임원이 아니거나 조장과 부조장이 같은 사람이거나, 배정 내용이 맞지 않음 (400 INVALID_REQUEST)
  invalid,

  /// 부원이나 조를 찾을 수 없음 (404)
  notFound,

  /// 미리보기를 만든 뒤 대상 부원이 바뀜 (409 ASSIGNMENT_CONFLICT)
  conflict,

  /// 서버가 그 밖의 오류로 거절했다 (요청은 처리되지 않았다)
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과). 서버 값을 다시 받아 확인해야 한다
  unknownOutcome,
}

GroupErrorKind groupErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return GroupErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return GroupErrorKind.concurrent;
  final status = error is DioException ? error.response?.statusCode : null;
  final code = ErrorMessages.codeOf(error);
  if (code == 'MEMBER_NOT_ACTIVE') return GroupErrorKind.notActive;
  if (code == 'ASSIGNMENT_CONFLICT') return GroupErrorKind.conflict;
  if (status == 404) return GroupErrorKind.notFound;
  if (status == 400 && code == 'INVALID_REQUEST') return GroupErrorKind.invalid;
  return GroupErrorKind.failed;
}

/// 안내 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class GroupMessages {
  const GroupMessages._();

  static const notActiveLeader = '활동 중인 부원만 지정할 수 있어요.';
  static const notActiveAssign = '활동 중인 부원만 조에 넣을 수 있어요.';
  static const invalidLeader = '임원이 아니거나 같은 사람이에요. 다른 임원을 골라 주세요.';
  static const notFound = '부원이나 조를 찾을 수 없어요. 새로고침해 주세요.';
  static const saveFailed = '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';

  static const confirmConflict = '미리보기를 만든 뒤 부원 상태가 바뀌었어요.';
  static const confirmInvalid = '배정 내용이 맞지 않아요.';
  static const confirmNotFound = '부원이나 조를 찾을 수 없어요.';
  static const confirmUnknown = '결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.';
  static const confirmFailed = '확정하지 못했어요. 잠시 후 다시 시도해 주세요.';

  static const resetUnknown = '결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.';
  static const resetFailed = '초기화하지 못했어요. 잠시 후 다시 시도해 주세요.';

  static const manualUnknown = '저장됐는지 확인하지 못했어요. 새로고침해서 확인해 주세요.';

  static const manualSavedBeforeConfirm = '확정할 때 저장돼요.';
  static const manualSavedNow = '바로 저장돼요.';

  /// 확정은 됐지만 직접 정한 부원 중 일부를 저장하지 못했을 때 완료 화면 위에 보이는 안내
  static String directPartial(int n) => '$n명은 저장하지 못했어요. 아래에서 조를 다시 정해 주세요.';

  static const unsubmittedNotice = '미제출 부원은 배정 못 함으로 남아요. 조 정하기로 직접 정할 수 있어요.';
  static const statusFailed = '가능 요일 제출 현황을 불러오지 못했어요.';
  static const allSubmitted = '모든 부원이 가능 요일을 냈어요.';

  static const previewFailed = '미리보기를 만들지 못했어요.';
  static const summaryFailed = '영향을 불러오지 못했어요.';

  /// 조장/부조장 지정, 조에서 빼기 같은 쓰기 오류 문구
  static String forWrite(GroupErrorKind kind) => switch (kind) {
    GroupErrorKind.concurrent => ErrorMessages.concurrent,
    GroupErrorKind.notActive => notActiveLeader,
    GroupErrorKind.invalid => invalidLeader,
    GroupErrorKind.notFound => notFound,
    GroupErrorKind.conflict => saveFailed,
    GroupErrorKind.failed => saveFailed,
    GroupErrorKind.unknownOutcome => saveFailed,
  };

  /// 이 조 소속이 아닌 사람을 조장(부조장)으로 고를 때 옮기면 달라지는 것
  static const moveEffect = '옮기면 회비 금액과 계좌, 활동 횟수가 이 조 기준으로 바뀌어요.';
  static const moveUnknown = '결과를 확인하지 못했어요. 새로고침해서 조장과 소속을 확인해 주세요.';

  /// "이 조로 옮기고 지정"이 다 되지 않았을 때: 무엇이 됐고 무엇이 안 됐는지
  static String forLeaderMove(
    GroupErrorKind kind, {
    required String role,
    bool assigned = false,
    bool moved = false,
  }) {
    // 하나만 됐으면 무엇이 됐는지가 먼저이고, 그 뒤에 이유를 붙인다
    final why = kind == GroupErrorKind.concurrent
        ? ' ${ErrorMessages.concurrent}'
        : '';
    if (assigned) return '$role으로 지정했지만 이 조로 옮기지 못했어요. 소속은 그대로예요.$why';
    if (moved) return '이 조로 옮겼지만 $role으로 지정하지 못했어요. 다시 지정해 주세요.$why';
    if (kind == GroupErrorKind.concurrent) {
      return '$role으로 지정하지 못했고 조도 옮기지 않았어요.$why';
    }
    if (kind == GroupErrorKind.unknownOutcome) return moveUnknown;
    return '${forWrite(kind)} 조도 옮기지 않았어요.';
  }

  /// 자동 배정 확정 오류 문구
  static String forConfirm(GroupErrorKind kind) => switch (kind) {
    GroupErrorKind.concurrent => ErrorMessages.concurrent,
    GroupErrorKind.conflict => confirmConflict,
    GroupErrorKind.invalid => confirmInvalid,
    GroupErrorKind.notFound => confirmNotFound,
    GroupErrorKind.notActive => confirmConflict,
    GroupErrorKind.unknownOutcome => confirmUnknown,
    GroupErrorKind.failed => confirmFailed,
  };

  /// 확정 전후 직접 배정(조 정하기) 오류 문구
  static String forManualAssign(GroupErrorKind kind) => switch (kind) {
    GroupErrorKind.concurrent => ErrorMessages.concurrent,
    GroupErrorKind.notActive => notActiveAssign,
    GroupErrorKind.notFound => notFound,
    GroupErrorKind.unknownOutcome => manualUnknown,
    GroupErrorKind.invalid => saveFailed,
    GroupErrorKind.conflict => saveFailed,
    GroupErrorKind.failed => saveFailed,
  };

  /// 새 학기 초기화 오류 문구
  static String forReset(GroupErrorKind kind) => switch (kind) {
    GroupErrorKind.concurrent => ErrorMessages.concurrent,
    GroupErrorKind.unknownOutcome => resetUnknown,
    _ => resetFailed,
  };
}
