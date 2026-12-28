import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';

/// 부원 관리 화면의 안내 문구 (서버 오류 코드별. 서버 문구를 그대로 쓰지 않는다. 화면, 갤러리, 테스트가 같은 글자를 쓴다)
class MemberMessages {
  const MemberMessages._();

  static const lastAdminRole = '마지막 임원은 부원으로 바꿀 수 없어요. 다른 임원을 먼저 지정해 주세요.';
  static const lastAdminDelete = '마지막 임원은 삭제할 수 없어요. 다른 임원을 먼저 지정해 주세요.';
  static const selfDelete = '내 계정은 내 정보에서 탈퇴해 주세요.';
  static const selfRole = '내 권한은 여기서 바꿀 수 없어요.';
  static const deleteNotFound = '이미 삭제되었거나 없는 부원이에요.';
  static const deleteNotRemoved = '지웠다고 했는데 목록에 그대로 있어요. 잠시 후 다시 확인해 주세요.';
  static const gone = '이미 삭제되었거나 없는 부원이에요. 목록으로 돌아갈게요.';
  static const noPhone = '등록되지 않았어요';
  static const noDepartment = '등록되지 않았어요';
  static const callFailed = '전화를 걸 수 없어요. 번호를 직접 눌러 걸어 주세요.';
  static const groupNotActive = '활동 중인 부원만 조에 넣을 수 있어요.';
  static const notesPrivate = '나에게만 보여요. 다른 임원은 볼 수 없어요.';

  static const distinctNameNotice = '모든 부원에게 보여요. 상대가 불편해할 별명은 피해 주세요.';
  static const distinctNameRequired = '구분 이름을 입력해 주세요.';
  static const distinctNameTooLong = '10자까지 쓸 수 있어요.';
  static const distinctNameTaken = '이름이 같은 다른 부원이 이미 쓰고 있어요. 다르게 적어 주세요.';
  static const distinctNameNotActive = '활동 중인 부원만 구분 이름을 정할 수 있어요.';
  static const distinctNameUnset = '아직 정하지 않았어요';
  static const distinctNameHidden = '지금은 이름이 같은 부원이 없어서 화면에 보이지 않아요.';

  /// 부원 관리 위쪽의 안내
  static String needDistinctNames(int count) =>
      '이름이 같은 부원 $count명의 구분 이름을 정해 주세요';

  /// 구분 이름을 저장하거나 지우지 못한 이유
  static String distinctNameError(Object? error) => switch (codeOf(error)) {
    'DUPLICATE_DISTINCT_NAME' => distinctNameTaken,
    'MEMBER_NOT_ACTIVE' => distinctNameNotActive,
    _ => '저장하지 못했어요. ${ErrorMessages.of(error)}',
  };

  /// 서버가 준 오류의 HTTP 상태 (서버 응답이 아니면 null)
  static int? statusOf(Object? error) =>
      error is DioException ? error.response?.statusCode : null;

  /// 서버가 준 오류 코드 (없으면 null)
  static String? codeOf(Object? error) => ErrorMessages.codeOf(error);
}
