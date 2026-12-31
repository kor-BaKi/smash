import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 정규활동 요일 저장이 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum ScheduleErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 서버가 요청이 올바르지 않다고 했다 (400 INVALID_REQUEST, INVALID_INPUT)
  invalid,

  /// 서버가 그 밖의 이유로 거절했거나 서버 오류이다
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

ScheduleErrorKind scheduleErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return ScheduleErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return ScheduleErrorKind.concurrent;
  final code = ErrorMessages.codeOf(error);
  if (code == 'INVALID_REQUEST' || code == 'INVALID_INPUT') {
    return ScheduleErrorKind.invalid;
  }
  return ScheduleErrorKind.failed;
}

/// 정규활동 요일 화면의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class ScheduleMessages {
  const ScheduleMessages._();

  /// 화면 제목: 관리자 메뉴 항목 이름과 같다
  static const title = '정규활동 요일';

  // 안내
  static const intro =
      '켜진 요일과 시간대는 매일 자정에 활동이 자동으로 만들어져요. 이미 만들어진 활동은 바뀌지 않아요.';
  static const intro2 = '조가 만들어진 칸만 켤 수 있어요.';

  // 칸
  static const on = '켜짐';
  static const off = '꺼짐';
  static const changed = '바꿨어요';
  static const noGroup = '조가 아직 없어요';
  static const noGroupWarning = '조가 없어서 활동이 만들어지지 않아요';
  static const notConfigured = '아직 설정되지 않았어요';
  static const blockedHint = '이 시간대의 조를 먼저 만들어 주세요. 조 관리에서 만들 수 있어요.';
  static const goGroups = '조 관리로 가기';

  // 저장 바
  static const save = '저장하기';
  static String changedCount(int n) => '$n칸을 바꿨어요';

  // 끄기 확인 시트
  static String offTitle(int n) => '$n칸을 끌까요?';
  static const offEffects = [
    '끄면 그 이후 날짜에는 활동이 만들어지지 않아요.',
    '이미 만든 활동은 그대로예요.',
    '부원의 보장 횟수가 줄 수 있어요.',
  ];
  static const offConfirm = '끄고 저장하기';
  static const offCancel = '돌아가기';

  // 성공
  static const saved = '저장했어요.';

  // 오류
  static const invalid = '저장하지 못했어요. 새로고침한 뒤 다시 시도해 주세요.';
  static const failed = '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const unknownOutcome = '저장됐는지 확인하지 못했어요.';

  static String forError(ScheduleErrorKind kind) => switch (kind) {
    ScheduleErrorKind.concurrent => ErrorMessages.concurrent,
    ScheduleErrorKind.invalid => invalid,
    ScheduleErrorKind.failed => failed,
    ScheduleErrorKind.unknownOutcome => unknownOutcome,
  };

  // 상태
  static const loading = '정규활동 요일을 불러오고 있어요';
  static const loadFailedTitle = '정규활동 요일을 불러오지 못했어요';
  static const loadFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static const emptyTitle = '설정된 요일이 없어요';
  static const emptyMessage = '서버에 정규활동 요일이 아직 없어요. 새로고침해 주세요.';
  static const leaveMessage = '나가면 바꾼 내용이 사라져요.';
  static const leaveStay = '계속 바꾸기';
  static const saving = '저장하는 중이에요. 잠시만 기다려 주세요.';
}
