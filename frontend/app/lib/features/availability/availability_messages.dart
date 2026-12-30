import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 가능 요일 제출이 실패한 종류 (서버 오류 코드로 가른다. 서버 문구는 쓰지 않는다)
enum AvailabilityErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 조가 이미 정해졌다 (409 ALREADY_ASSIGNED)
  alreadyAssigned,

  /// 내 계정이 활동 중이 아니거나 탈퇴했다 (403 NOT_ACTIVE)
  notActive,

  /// 고른 조가 없다 (404)
  notFound,

  /// 서버가 그 밖의 이유로 거절했다 (400 INVALID_REQUEST 포함)
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

AvailabilityErrorKind availabilityErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return AvailabilityErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) {
    return AvailabilityErrorKind.concurrent;
  }
  final status = error is DioException ? error.response?.statusCode : null;
  final code = ErrorMessages.codeOf(error);
  if (code == 'ALREADY_ASSIGNED') return AvailabilityErrorKind.alreadyAssigned;
  if (code == 'NOT_ACTIVE') return AvailabilityErrorKind.notActive;
  if (status == 404) return AvailabilityErrorKind.notFound;
  return AvailabilityErrorKind.failed;
}

/// 가능 요일 화면, 홈 안내 카드의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class AvailabilityMessages {
  const AvailabilityMessages._();

  // 오류
  static const alreadyAssigned = '이미 조가 정해졌어요. 홈에서 내 조를 확인해 주세요.';
  static const notActive = '활동 중인 부원만 가능 요일을 낼 수 있어요.';
  static const notFound = '조를 찾을 수 없어요. 새로고침해 주세요.';
  static const failed = '가능 요일을 제출하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const unknownOutcome = '제출됐는지 확인하지 못했어요.';

  static String forError(AvailabilityErrorKind kind) => switch (kind) {
    AvailabilityErrorKind.concurrent => ErrorMessages.concurrent,
    AvailabilityErrorKind.alreadyAssigned => alreadyAssigned,
    AvailabilityErrorKind.notActive => notActive,
    AvailabilityErrorKind.notFound => notFound,
    AvailabilityErrorKind.failed => failed,
    AvailabilityErrorKind.unknownOutcome => unknownOutcome,
  };

  // 성공
  static const submitted = '가능 요일을 제출했어요.';
  static const saved = '가능 요일을 저장했어요.';

  // 화면
  static const title = '가능 요일 제출';
  static const intro = '조는 학기마다 새로 정해요. 참여할 수 있는 조를 모두 골라 주세요.';
  static const hint = '많이 고를수록 조를 정하기 쉬워요.';
  static String selectedCount(int n) => '$n개 선택했어요';
  static const submit = '제출하기';
  static const save = '저장하기';
  static const notCreated = '만들어지지 않았어요';
  static const loadFailedTitle = '가능 요일 화면을 불러오지 못했어요';
  static const noGroupsTitle = '아직 만들어진 조가 없어요';
  static const noGroupsMessage = '임원이 조를 만들면 낼 수 있어요.';
  static const assignedTitle = '이미 조가 정해졌어요';
  static const assignedMessage = '홈에서 내 조를 확인해 주세요.';
  static const goHome = '홈으로 가기';
  static const leaveMessage = '나가면 선택이 사라져요.';

  // 홈 안내 카드
  static const cardAskTitle = '가능 요일을 내 주세요';
  static const cardAskBody = '조는 학기마다 새로 정해요. 참여할 수 있는 조를 모두 골라 제출해 주세요.';
  static const cardAskButton = '가능 요일 제출하기';
  static const cardDoneTitle = '가능 요일을 냈어요';
  static String cardDoneBody(int n) => '$n개 조를 골랐어요. 조가 정해질 때까지 수정할 수 있어요.';
  static const cardDoneButton = '수정하기';
  static const cardCheckFailed = '냈는지 확인하지 못했어요.';
  static const cardRetry = '다시 시도';
  static const cardChecking = '가능 요일을 확인하고 있어요';
}
