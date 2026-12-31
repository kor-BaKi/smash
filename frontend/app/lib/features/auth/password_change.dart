import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 비밀번호 변경 결과. 오류 객체는 비밀번호가 든 요청을 갖고 있어서 화면에 넘기지 않고 종류만 넘긴다
enum PasswordChangeResult {
  done,

  /// 현재 비밀번호가 틀렸다
  wrongPassword,

  /// 연결되지 않아서 바뀌지 않았다
  offline,

  /// 답을 받지 못했다. 서버에서는 바뀌었을 수 있다
  unknown,

  /// 다른 요청과 겹쳤다
  concurrent,

  /// 그 밖의 이유로 바뀌지 않았다
  failed;

  /// 시트에 보일 이유 ([done]이면 null)
  String? get message => switch (this) {
    done => null,
    wrongPassword => '현재 비밀번호가 올바르지 않아요.',
    offline => ErrorMessages.offline,
    unknown =>
      '응답을 받지 못해서 바뀌었는지 알 수 없어요. 다시 시도했을 때 현재 비밀번호가 올바르지 않다고 나오면 이미 바뀐 거예요.',
    concurrent => ErrorMessages.concurrent,
    failed => '비밀번호를 변경하지 못했어요. 잠시 후 다시 시도해 주세요.',
  };
}

PasswordChangeResult passwordChangeFailure(Object error) {
  if (ErrorMessages.isConcurrent(error)) return PasswordChangeResult.concurrent;
  if (ErrorMessages.codeOf(error) == 'INVALID_PASSWORD') {
    return PasswordChangeResult.wrongPassword;
  }
  if (error is DioException &&
      (error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout)) {
    return PasswordChangeResult.unknown;
  }
  return ErrorMessages.isOffline(error)
      ? PasswordChangeResult.offline
      : PasswordChangeResult.failed;
}
