import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';
import 'free_period_models.dart';

/// 자유활동 기간 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum FreePeriodErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 400: 종료일이 시작일보다 앞이거나 오늘보다 이전이다
  invalid,

  /// 409 OVERLAPPING_PERIOD: 이미 있는 기간과 겹친다
  overlap,

  /// 404: 그 기간이 없다 (이미 지워졌다)
  notFound,

  /// 그 밖의 서버 오류
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

FreePeriodErrorKind freePeriodErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return FreePeriodErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return FreePeriodErrorKind.concurrent;
  final status = error is DioException ? error.response?.statusCode : null;
  final code = ErrorMessages.codeOf(error);
  if (code == 'OVERLAPPING_PERIOD') return FreePeriodErrorKind.overlap;
  if (status == 404 || code == 'RESOURCE_NOT_FOUND') {
    return FreePeriodErrorKind.notFound;
  }
  if (status == 400) return FreePeriodErrorKind.invalid;
  return FreePeriodErrorKind.failed;
}

/// 어떤 쓰기였는가 (실패 문구가 다르다)
enum FreePeriodOp { save, delete }

/// 자유활동 기간 화면의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class FreePeriodMessages {
  const FreePeriodMessages._();

  /// 화면 제목: 관리자 메뉴 항목 이름과 같다
  static const title = '자유활동 기간 설정';

  static const intro =
      '자유활동 기간에 새로 만들어지는 활동은 자유활동이 돼요. 이미 만들어진 활동은 바뀌지 않아요. 자유활동은 보장 횟수에 들어가지 않아요.';

  // 구역
  static const sectionOngoing = '진행 중';
  static const sectionUpcoming = '예정';
  static const sectionPast = '지난 기간';
  static const ongoingChip = '진행 중';
  static String days(int n) => '$n일';

  // 추가와 수정
  static const addLabel = '기간 추가';
  static const addTitle = '자유활동 기간 추가';
  static const editTitle = '자유활동 기간 수정';
  static const startField = '시작일';
  static const endField = '종료일';
  static const startPicker = '시작일 고르기';
  static const endPicker = '종료일 고르기';
  static const pickHint = '날짜를 골라 주세요';
  static const addSubmit = '추가하기';
  static const saveSubmit = '저장하기';
  static const cancel = '취소';
  static const leaveMessage = '바꾼 날짜가 사라져요.';
  static const leaveStay = '계속 고르기';
  static const saving = '저장하는 중이에요. 잠시만 기다려 주세요.';
  static const deleting = '삭제하는 중이에요. 잠시만 기다려 주세요.';
  static const deleteInSheet = '이 기간 삭제하기';

  // 지난 기간
  static const pastTitle = '지난 기간';
  static const pastNotEditable = '지난 기간은 수정할 수 없어요.';
  static const close = '닫기';

  // 삭제 확인
  static const deleteTitle = '이 기간을 삭제할까요?';
  static const deleteEffects = [
    '이미 만들어진 활동은 그대로예요.',
    '삭제한 기간은 되돌릴 수 없어요. 필요하면 다시 추가해 주세요.',
  ];
  static const deleteConfirm = '삭제하기';
  static const deleteCancel = '돌아가기';

  // 시트 안 사전 검사
  static const endBeforeStart = '종료일은 시작일 이후로 골라 주세요.';
  static const endInPast = '지난 날짜로는 만들 수 없어요.';
  static const overlaps = '이미 있는 자유활동 기간과 겹쳐요.';

  static String? forProblem(PeriodInputProblem problem) => switch (problem) {
    PeriodInputProblem.none => null,
    PeriodInputProblem.endBeforeStart => endBeforeStart,
    PeriodInputProblem.endInPast => endInPast,
    PeriodInputProblem.overlaps => overlaps,
  };

  // 성공
  static const added = '기간을 추가했어요.';
  static const saved = '저장했어요.';
  static const deleted = '삭제했어요.';

  // 오류
  static const invalid = '날짜를 확인해 주세요. 종료일은 시작일 이후, 오늘 이후여야 해요.';
  static const overlap = overlaps;
  static const notFound = '기간을 찾을 수 없어요. 새로고침해 주세요.';
  static const saveFailed = '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const deleteFailed = '삭제하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const saveUnknown = '저장됐는지 확인하지 못했어요.';
  static const deleteUnknown = '삭제됐는지 확인하지 못했어요.';

  static String forError(FreePeriodErrorKind kind, FreePeriodOp op) =>
      switch (kind) {
        FreePeriodErrorKind.invalid => invalid,
        FreePeriodErrorKind.overlap => overlap,
        FreePeriodErrorKind.concurrent => ErrorMessages.concurrent,
        FreePeriodErrorKind.notFound => notFound,
        FreePeriodErrorKind.failed =>
          op == FreePeriodOp.save ? saveFailed : deleteFailed,
        FreePeriodErrorKind.unknownOutcome =>
          op == FreePeriodOp.save ? saveUnknown : deleteUnknown,
      };

  // 상태
  static const loading = '자유활동 기간을 불러오고 있어요';
  static const loadFailedTitle = '자유활동 기간을 불러오지 못했어요';
  static const loadFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static const emptyTitle = '설정된 자유활동 기간이 없어요';
  static const emptyMessage = '기간을 추가하면 그 기간에 새로 만들어지는 활동이 자유활동이 돼요.';
}
