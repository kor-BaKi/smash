import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';
import '../free_period_admin/free_period_models.dart';
import 'semester_admin_models.dart';

/// 학기 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum SemesterErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 400 INVALID_INPUT: 종강일이 시작일보다 앞이거나 오늘 이전이다, 이미 끝난 학기이다, 날짜 모양이 틀렸다
  invalid,

  /// 409 OVERLAPPING_PERIOD: 다른 학기와 겹친다
  overlap,

  /// 404 RESOURCE_NOT_FOUND: 그 학기가 없다 (이미 지워졌다)
  notFound,

  /// 그 밖의 서버 오류
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

SemesterErrorKind semesterErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return SemesterErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return SemesterErrorKind.concurrent;
  final status = error is DioException ? error.response?.statusCode : null;
  final code = ErrorMessages.codeOf(error);
  if (code == 'OVERLAPPING_PERIOD' || status == 409) {
    return SemesterErrorKind.overlap;
  }
  if (status == 404 || code == 'RESOURCE_NOT_FOUND') {
    return SemesterErrorKind.notFound;
  }
  if (status == 400 || code == 'INVALID_INPUT') {
    return SemesterErrorKind.invalid;
  }
  return SemesterErrorKind.failed;
}

/// 어떤 쓰기였는가 (실패 문구가 다르다)
enum SemesterOp { save, delete }

/// 학기 일정 화면의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class SemesterAdminMessages {
  const SemesterAdminMessages._();

  /// 화면 제목: 운영 메뉴 항목 이름과 같다
  static const title = '학기 일정';

  static const intro =
      '학기 시작일과 종강일을 정해요. 이 기간에만 활동 투표가 올라와요. 등록된 학기가 없으면 방학에도 매일 올라와요.';

  // 구역
  static const sectionOngoing = '진행 중';
  static const sectionUpcoming = '예정';
  static const sectionEnded = '지난 학기';
  static const endedNote = '지난 학기는 보기만 할 수 있어요.';
  static const ongoingChip = '진행 중';
  static String days(int n) => '$n일';

  // 추가와 수정
  static const addLabel = '학기 추가';
  static const addTitle = '학기 추가';
  static const editTitle = '학기 수정';
  static const startField = '시작일';
  static const endField = '종강일';
  static const startPicker = '시작일 고르기';
  static const endPicker = '종강일 고르기';
  static const pickHint = '날짜를 골라 주세요';
  static const addSubmit = '추가하기';
  static const saveSubmit = '저장하기';
  static const cancel = '취소';
  static const leaveMessage = '바꾼 날짜가 사라져요.';
  static const leaveStay = '계속 고르기';
  static const saving = '저장하는 중이에요. 잠시만 기다려 주세요.';
  static const deleting = '삭제하는 중이에요. 잠시만 기다려 주세요.';
  static const deleteInSheet = '이 학기 삭제하기';
  static const ongoingEditNotice = '이미 만든 활동은 그대로 남고 앞으로 만들 활동에만 적용돼요.';

  // 삭제 확인
  static const deleteTitle = '이 학기를 삭제할까요?';
  static const deleteEffects = [
    '이미 만든 활동은 그대로예요.',
    '삭제한 학기는 되돌릴 수 없어요. 필요하면 다시 추가해 주세요.',
  ];
  static const lastSemesterWarning = '등록된 학기가 없으면 방학에도 투표가 올라와요.';
  static const deleteConfirm = '삭제하기';
  static const deleteCancel = '돌아가기';

  // 시트 안 사전 검사
  static const endBeforeStart = '종강일은 시작일 이후로 골라 주세요.';
  static const endInPast = '지난 날짜로는 만들 수 없어요.';
  static const overlapsGeneric = '이미 있는 학기와 겹쳐요.';

  /// 겹치는 학기를 알려 준다: "이미 있는 학기(9월 1일 ~ 12월 18일)와 겹쳐요."
  static String overlapsWith(AdminSemester other, DateTime today) =>
      '이미 있는 학기(${periodSpokenDate(other.start, today)} ~ ${periodSpokenDate(other.end, today)})와 겹쳐요.';

  static String? forProblem(
    SemesterInputProblem problem, {
    AdminSemester? overlapping,
    DateTime? today,
  }) => switch (problem) {
    SemesterInputProblem.none => null,
    SemesterInputProblem.endBeforeStart => endBeforeStart,
    SemesterInputProblem.endInPast => endInPast,
    SemesterInputProblem.overlaps =>
      overlapping != null && today != null
          ? overlapsWith(overlapping, today)
          : overlapsGeneric,
  };

  // 성공
  static const added = '학기를 추가했어요.';
  static const saved = '저장했어요.';
  static const deleted = '삭제했어요.';

  // 오류
  static const invalid = '날짜를 확인해 주세요. 종강일은 시작일 이후, 오늘 이후여야 해요.';
  static const invalidDelete = '지난 학기는 삭제할 수 없어요.';
  static const notFound = '학기를 찾을 수 없어요. 새로고침해 주세요.';
  static const saveFailed = '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const deleteFailed = '삭제하지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const saveUnknown = '저장됐는지 확인하지 못했어요.';
  static const deleteUnknown = '삭제됐는지 확인하지 못했어요.';

  /// [overlapping]은 겹친다는 오류일 때 안내할 학기 (화면이 목록에서 찾는다). 없으면 일반 문구다
  static String forError(
    SemesterErrorKind kind,
    SemesterOp op, {
    AdminSemester? overlapping,
    DateTime? today,
  }) => switch (kind) {
    SemesterErrorKind.invalid =>
      op == SemesterOp.delete ? invalidDelete : invalid,
    SemesterErrorKind.overlap =>
      overlapping != null && today != null
          ? overlapsWith(overlapping, today)
          : overlapsGeneric,
    SemesterErrorKind.concurrent => ErrorMessages.concurrent,
    SemesterErrorKind.notFound => notFound,
    SemesterErrorKind.failed =>
      op == SemesterOp.save ? saveFailed : deleteFailed,
    SemesterErrorKind.unknownOutcome =>
      op == SemesterOp.save ? saveUnknown : deleteUnknown,
  };

  // 상태
  static const loading = '학기 일정을 불러오고 있어요';
  static const loadFailedTitle = '학기 일정을 불러오지 못했어요';
  static const loadFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static const emptyTitle = '등록된 학기가 없어요';
  static const emptyMessage = '학기를 추가하면 그 기간에만 활동 투표가 올라와요. 지금은 방학에도 매일 올라와요.';
}

/// 홈의 방학 안내 문구 (홈 빈 상태가 쓴다)
class VacationMessages {
  const VacationMessages._();

  static String nextStarts(DateTime start) =>
      '지금은 방학이에요. 다음 학기는 ${start.month}월 ${start.day}일에 시작해요.';
  static const nextUnknown = '지금은 방학이에요. 다음 학기 일정은 아직 정해지지 않았어요.';
}
