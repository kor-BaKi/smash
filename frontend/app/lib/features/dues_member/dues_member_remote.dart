import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'dues_member_models.dart';

/// 부원 쪽 회비가 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다.
/// 응답에는 계좌번호가 들어 있으므로 어떤 값도 로그나 오류 문구에 남기지 않는다
abstract class MyDuesRemote {
  const MyDuesRemote();

  /// 아직 2차가 아닌 내 회차 (`GET /me/dues/current`, 서버가 최신순 최대 2개)
  Future<List<MyDuesRound>> fetchCurrent();

  /// 1차: 토스 링크를 열었거나 계좌를 복사했다 (`POST /me/dues/rounds/{id}/opened`, 멱등)
  Future<MyDuesLevel> opened(int roundId);

  /// 2차: "송금했어요" (`POST /me/dues/rounds/{id}/confirm`, 멱등. 대상이 아니면 404)
  Future<MyDuesLevel> confirm(int roundId);

  /// 내 회비 내역 (`GET /me/dues/history`, 최신순 최대 24개)
  Future<List<MyDuesHistoryItem>> fetchHistory();
}

class ApiMyDuesRemote extends MyDuesRemote {
  const ApiMyDuesRemote();

  Object? _data(Object? body) => body is Map ? body['data'] : null;

  @override
  Future<List<MyDuesRound>> fetchCurrent() async {
    final response = await ApiClient.instance.get<dynamic>('/me/dues/current');
    final data = _data(response.data);
    if (data is! List) throw const FormatException('dues current');
    return [for (final j in data) ?MyDuesRound.tryFromJson(j)];
  }

  MyDuesLevel _level(Object? body) {
    final data = _data(body);
    final level = data is Map ? myDuesLevelOf(data['level']) : null;
    if (level == null) throw const FormatException('dues level');
    return level;
  }

  @override
  Future<MyDuesLevel> opened(int roundId) async {
    final response = await ApiClient.instance.post<dynamic>(
      '/me/dues/rounds/$roundId/opened',
    );
    return _level(response.data);
  }

  @override
  Future<MyDuesLevel> confirm(int roundId) async {
    final response = await ApiClient.instance.post<dynamic>(
      '/me/dues/rounds/$roundId/confirm',
    );
    return _level(response.data);
  }

  @override
  Future<List<MyDuesHistoryItem>> fetchHistory() async {
    final response = await ApiClient.instance.get<dynamic>('/me/dues/history');
    final data = _data(response.data);
    if (data is! List) throw const FormatException('dues history');
    return [for (final j in data) ?MyDuesHistoryItem.tryFromJson(j)];
  }
}

final myDuesRemoteProvider = Provider<MyDuesRemote>(
  (ref) => const ApiMyDuesRemote(),
);
