import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/availability_api.dart';
import '../../core/api/group_api.dart';
import '../members/member_models.dart';

/// 가능 요일 화면과 홈 안내 카드가 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다
abstract class AvailabilityRemote {
  const AvailabilityRemote();

  /// 만들어진 조 (`GET /groups`)
  Future<List<MemberGroup>> groups();

  /// 내가 낸 가능 요일의 조 번호 (`GET /me/availability`)
  Future<List<int>> mine();

  /// 가능 요일 제출 (`PUT /me/availability`, 전체 교체). 서버가 저장한 조 번호를 돌려준다
  Future<List<int>> submit(List<int> groupIds);
}

class ApiAvailabilityRemote extends AvailabilityRemote {
  const ApiAvailabilityRemote();

  @override
  Future<List<MemberGroup>> groups() async => sortGroups([
    for (final j in await GroupApi.getGroups())
      if (j is Map<String, dynamic>) ?MemberGroup.tryFromJson(j),
  ]);

  @override
  Future<List<int>> mine() => AvailabilityApi.getMyAvailability();

  @override
  Future<List<int>> submit(List<int> groupIds) =>
      AvailabilityApi.submitAvailability(groupIds);
}

final availabilityRemoteProvider = Provider<AvailabilityRemote>(
  (ref) => const ApiAvailabilityRemote(),
);
