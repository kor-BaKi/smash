import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 탈퇴 요청의 결과. 오류 객체는 비밀번호가 든 요청을 갖고 있어서 화면에 넘기지 않고 종류만 넘긴다
enum WithdrawResult {
  done,
  wrongPassword,

  /// 마지막 임원이라 탈퇴할 수 없다
  lastAdmin,

  /// 연결되지 않아서 탈퇴하지 않았다
  offline,

  /// 답을 받지 못했다. 서버에서는 탈퇴했을 수 있다
  unknown,

  /// 다른 요청과 겹쳤다
  concurrent,

  /// 비밀번호를 너무 많이 틀렸다
  tooMany,

  /// 그 밖의 이유로 탈퇴하지 못했다
  failed;

  /// 시트에 보일 이유 ([done]이면 null)
  String? get message => switch (this) {
    done => null,
    wrongPassword => '비밀번호가 올바르지 않아요.',
    lastAdmin => '마지막 임원은 탈퇴할 수 없어요. 다른 임원을 먼저 정해 주세요.',
    offline => ErrorMessages.offline,
    unknown => '응답을 받지 못해서 탈퇴했는지 알 수 없어요. 연결을 확인하고 다시 시도해 주세요.',
    concurrent => ErrorMessages.concurrent,
    tooMany => ErrorMessages.tooManyRequests,
    failed => '탈퇴하지 못했어요. 잠시 후 다시 시도해 주세요.',
  };
}

WithdrawResult withdrawFailure(Object error) {
  if (ErrorMessages.isConcurrent(error)) return WithdrawResult.concurrent;
  switch (ErrorMessages.codeOf(error)) {
    case 'INVALID_PASSWORD':
      return WithdrawResult.wrongPassword;
    case 'LAST_ADMIN':
      return WithdrawResult.lastAdmin;
    case 'TOO_MANY_ATTEMPTS':
      return WithdrawResult.tooMany;
    case 'RESOURCE_NOT_FOUND': // 앞 요청이 답만 받지 못하고 탈퇴는 됐다
      return WithdrawResult.done;
  }
  if (error is DioException &&
      (error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout)) {
    return WithdrawResult.unknown;
  }
  return ErrorMessages.isOffline(error)
      ? WithdrawResult.offline
      : WithdrawResult.failed;
}
