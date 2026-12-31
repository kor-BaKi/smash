import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'invite_code_models.dart';

/// 가입코드 화면이 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class InviteCodeRemote {
  const InviteCodeRemote();

  /// 목록 (`GET /admin/invite-codes`). 보통 0건 또는 1건이다
  Future<List<InviteCode>> fetch();

  /// 발급과 재발급 (`POST /admin/invite-codes`). 없으면 만들고, 있으면 코드를 바꾸며 다시 켠다
  Future<InviteCode> create();

  /// 켜고 끄기 (`PATCH /admin/invite-codes/{id}` 본문 `{isActive}`)
  Future<void> setActive(int id, bool isActive);
}

class ApiInviteCodeRemote extends InviteCodeRemote {
  const ApiInviteCodeRemote();

  @override
  Future<List<InviteCode>> fetch() async {
    final response = await ApiClient.instance.get<dynamic>(
      '/admin/invite-codes',
    );
    final data = (response.data as Map)['data'] as List;
    return [for (final j in data) ?InviteCode.tryFromJson(j)];
  }

  @override
  Future<InviteCode> create() async {
    final response = await ApiClient.instance.post<dynamic>(
      '/admin/invite-codes',
    );
    final code = InviteCode.tryFromJson((response.data as Map)['data']);
    if (code == null) throw const FormatException('invite code');
    return code;
  }

  @override
  Future<void> setActive(int id, bool isActive) async {
    await ApiClient.instance.patch<dynamic>(
      '/admin/invite-codes/$id',
      data: {'isActive': isActive},
    );
  }
}

final inviteCodeRemoteProvider = Provider<InviteCodeRemote>(
  (ref) => const ApiInviteCodeRemote(),
);
