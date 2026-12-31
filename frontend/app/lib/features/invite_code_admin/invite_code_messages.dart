import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 가입코드 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum InviteErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 대상 가입코드가 없다 (404)
  notFound,

  /// 서버가 거절했거나 서버 오류이다
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

InviteErrorKind inviteErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return InviteErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return InviteErrorKind.concurrent;
  final status = error is DioException ? error.response?.statusCode : null;
  if (status == 404 || ErrorMessages.codeOf(error) == 'RESOURCE_NOT_FOUND') {
    return InviteErrorKind.notFound;
  }
  return InviteErrorKind.failed;
}

/// 어떤 쓰기였는가 (실패 문구가 다르다)
enum InviteOp { create, toggle }

/// 가입코드 화면의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class InviteMessages {
  const InviteMessages._();

  /// 화면 제목: 관리자 메뉴 항목 이름과 같다
  static const title = '가입코드 관리';

  // 상태
  static const statusOn = '사용 중';
  static const statusOff = '꺼져 있어요';
  static const statusOnLine = '이 코드로 새 부원이 가입할 수 있어요.';
  static const statusOffLine = '지금은 새 부원이 가입할 수 없어요.';

  // 코드 영역
  static const codeLabel = '현재 가입코드';
  static const copy = '복사';
  static String shownSpoken(String spoken) => '가입코드, $spoken';

  // 스위치
  static const switchLabel = '가입코드 사용';
  static const switchDescription = '끄면 새 부원이 가입할 수 없어요. 이미 가입한 부원은 영향이 없어요.';

  // 안내 카드 (서버 가입 흐름: 코드, 학번, 비밀번호로 가입하고 미리 등록된 학번만 가능)
  static const guide =
      '부원은 이 코드와 학번으로 가입해요. 지원서에 합격했거나 임원이 미리 등록한 학번만 가입할 수 있어요.';

  // 만들기
  static const create = '가입코드 만들기';
  static const recreate = '코드 다시 만들기';
  static const created = '새 가입코드를 만들었어요.';
  static const copied = '가입코드를 복사했어요.';
  static const copyFailed = '복사하지 못했어요. 잠시 후 다시 시도해 주세요.';

  // 재발급 확인 시트
  static const reissueTitle = '코드를 다시 만들까요?';
  static const reissueBody =
      '이전 코드는 바로 쓸 수 없게 돼요. 꺼 둔 코드도 다시 켜져요. 이미 가입한 부원은 영향이 없어요.';
  static const reissueConfirm = '다시 만들기';
  static const reissueCancel = '취소';
  static const busy = '만드는 중이에요. 잠시만 기다려 주세요.';

  // 상태 화면
  static const loading = '가입코드를 불러오고 있어요';
  static const loadFailedTitle = '가입코드를 불러오지 못했어요.';
  static const loadFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static const emptyTitle = '아직 가입코드가 없어요';
  static const emptyMessage = '가입코드를 만들면 새 부원이 가입할 수 있어요.';

  // 쓰기 오류
  static const createFailed = '가입코드를 만들지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const toggleFailed = '상태를 바꾸지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const notFound = '가입코드를 찾을 수 없어요. 새로고침해 주세요.';
  static const unknown = '저장됐는지 확인하지 못했어요.';

  static String forError(InviteErrorKind kind, InviteOp op) => switch (kind) {
    InviteErrorKind.concurrent => ErrorMessages.concurrent,
    InviteErrorKind.notFound => notFound,
    InviteErrorKind.failed =>
      op == InviteOp.create ? createFailed : toggleFailed,
    InviteErrorKind.unknownOutcome => unknown,
  };
}
