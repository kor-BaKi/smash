import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 납부 확인 화면에서 마지막에 고른 조 (조 번호 하나, 또는 "전체").
/// 회비와 관련해 기기에 남기는 것은 이것뿐이다. 로그아웃하면 토큰과 함께 지워진다 (`TokenStorage.deleteAll`)
class DuesFilterStorage {
  const DuesFilterStorage();

  static const _storage = FlutterSecureStorage();
  static const _key = 'dues_group_filter';
  static const _all = 'all';

  /// 고른 적이 없거나 읽지 못하면 null. 전체를 골랐으면 `groupId`가 null이다
  Future<({int? groupId})?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == _all) return (groupId: null);
      final id = raw == null ? null : int.tryParse(raw);
      return id == null ? null : (groupId: id);
    } catch (_) {
      return null;
    }
  }

  /// 저장하지 못해도 화면은 그대로 쓴다 (다음에 처음 조로 열릴 뿐이다)
  Future<void> write(int? groupId) async {
    try {
      await _storage.write(key: _key, value: groupId?.toString() ?? _all);
    } catch (_) {}
  }
}

final duesFilterStorageProvider = Provider<DuesFilterStorage>(
  (ref) => const DuesFilterStorage(),
);
