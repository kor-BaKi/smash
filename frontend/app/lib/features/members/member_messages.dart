import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 부원 관리 화면의 안내 문구 (서버 오류 코드별. 서버 문구를 그대로 쓰지 않는다. 화면, 갤러리, 테스트가 같은 글자를 쓴다)
class MemberMessages {
  const MemberMessages._();

  static const lastAdminRole = '마지막 임원은 부원으로 바꿀 수 없어요. 다른 임원을 먼저 지정해 주세요.';
  static const lastAdminDelete = '마지막 임원은 삭제할 수 없어요. 다른 임원을 먼저 지정해 주세요.';
  static const selfDelete = '내 계정은 설정에서 탈퇴해 주세요.';
  static const selfRole = '내 권한은 여기서 바꿀 수 없어요.';
  static const deleteNotFound = '이미 삭제되었거나 없는 부원이에요.';
  static const deleteNotRemoved = '지웠다고 했는데 목록에 그대로 있어요. 잠시 후 다시 확인해 주세요.';
  static const gone = '이미 삭제되었거나 없는 부원이에요. 목록으로 돌아갈게요.';
  static const noPhone = '등록되지 않았어요';
  static const noDepartment = '등록되지 않았어요';
  static const callFailed = '전화를 걸 수 없어요. 번호를 직접 눌러 걸어 주세요.';
  static const groupNotActive = '활동 중인 부원만 조에 넣을 수 있어요.';
  static const notesPrivate = '나에게만 보여요. 다른 임원은 볼 수 없어요.';

  /// 서버가 준 오류의 HTTP 상태 (서버 응답이 아니면 null)
  static int? statusOf(Object? error) =>
      error is DioException ? error.response?.statusCode : null;

  /// 서버가 준 오류 코드 (없으면 null)
  static String? codeOf(Object? error) => ErrorMessages.codeOf(error);
}
