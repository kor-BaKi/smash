import '../../core/error/error_messages.dart';

/// 활동 화면에서 어떤 일을 하다가 실패했는가 (문구를 고르는 기준)
enum ActivityAction { participate, carryover, cancel, travelType }

/// 활동 응답이 실패했을 때 사용자에게 보여 줄 것.
///
/// - [message]는 해요체 문구다. 서버 코드를 아는 경우는 이 앱의 문구를 쓰고, 모르는 경우는 [ErrorMessages]의 중앙 문구를 쓴다
/// - [reload]가 true이면 서버 상태와 화면이 어긋났다는 뜻이라서 활동을 다시 불러와 맞춘다
///   (마감, 취소된 활동, 이미 쓴 이월 날짜 등: 화면의 버튼과 상태는 서버가 다시 알려 준 값을 따른다)
class ActivityFailure {
  const ActivityFailure({
    required this.message,
    this.code,
    this.reload = false,
  });

  final String message;

  /// 서버가 준 오류 코드 (없으면 null: 연결 실패, 시간 초과 등)
  final String? code;
  final bool reload;

  /// 코드별 문구. 표에 없는 코드는 중앙 문구로 떨어진다
  factory ActivityFailure.from(Object error, ActivityAction action) {
    final code = ErrorMessages.codeOf(error);
    switch (code) {
      case 'VOTE_CLOSED':
        return ActivityFailure(
          code: code,
          message: '마감됐어요. 응답은 바꿀 수 없어요.',
          reload: true,
        );
      case 'INVALID_CARRYOVER_TARGET':
        return ActivityFailure(
          code: code,
          message: '이 날짜로는 이월할 수 없어요. 다른 날짜를 골라 주세요.',
          reload: true,
        );
      case 'INVALID_REQUEST':
        return ActivityFailure(
          code: code,
          message: '지금은 응답할 수 없어요.',
          reload: true,
        );
      case 'NOT_PARTICIPATED':
        return ActivityFailure(
          code: code,
          message: '먼저 참여를 응답해 주세요.',
          reload: true,
        );
      case 'RESOURCE_NOT_FOUND':
        return ActivityFailure(
          code: code,
          message: action == ActivityAction.cancel
              ? '응답한 기록이 없어요. 화면을 새로 불러왔어요.'
              : '활동을 찾을 수 없어요. 화면을 새로 불러왔어요.',
          reload: true,
        );
    }
    return ActivityFailure(code: code, message: ErrorMessages.of(error));
  }
}
