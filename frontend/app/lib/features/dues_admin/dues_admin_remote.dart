import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../activity_admin/activity_day_model.dart';
import '../activity_admin/activity_day_provider.dart' show serverDayFromHeader;
import 'dues_admin_models.dart';

/// 회차 목록과 서버의 오늘 (응답 머리글의 시각. 앱은 자기 시계를 쓰지 않는다. 읽지 못하면 null)
class DuesRoundList {
  const DuesRoundList({required this.rounds, required this.serverToday});

  final List<DuesRound> rounds;
  final DateTime? serverToday;
}

class DuesDetailResult {
  const DuesDetailResult({required this.detail, required this.serverToday});

  final DuesRoundDetail detail;
  final DateTime? serverToday;
}

/// 임원 쪽 회비가 부르는 서버. 테스트와 갤러리는 이것을 가짜로 바꿔 끼운다.
/// 계좌 응답에는 계좌번호가 들어 있으므로 어떤 값도 로그나 예외 글자에 넣지 않는다
abstract class DuesAdminRemote {
  const DuesAdminRemote();

  /// `GET /admin/dues/rounds`
  Future<DuesRoundList> fetchRounds();

  /// `GET /admin/dues/rounds/{id}`
  Future<DuesDetailResult> fetchDetail(int id);

  /// `GET /admin/dues/rounds/preview` (저장하지 않는다)
  Future<DuesPreview> preview({
    required DateTime start,
    required DateTime end,
    required int baseFee,
    required int perSessionFee,
  });

  /// `POST /admin/dues/rounds`. **대상 부원에게 바로 푸시가 간다**
  Future<DuesRound> create(DuesRoundDraft draft);

  /// `PUT /admin/dues/rounds/{id}` (푸시는 없다)
  Future<DuesRound> update(int id, DuesRoundDraft draft);

  /// `DELETE /admin/dues/rounds/{id}` (시작 전 회차만. 납부 기록도 함께 지워진다)
  Future<void> delete(int id);

  /// `GET /admin/dues/accounts` (모든 조. 등록 전인 조도 들어 있다)
  Future<List<DuesGroupAccount>> fetchAccounts();

  /// `PUT /admin/dues/accounts/{groupId}` (등록과 수정이 같다)
  Future<void> saveAccount(int groupId, DuesAccountInput input);
}

class ApiDuesAdminRemote extends DuesAdminRemote {
  const ApiDuesAdminRemote();

  static const _rounds = '/admin/dues/rounds';
  static const _accounts = '/admin/dues/accounts';

  Object? _data(Object? body) => body is Map ? body['data'] : null;

  DuesRound _one(Object? body) {
    final round = DuesRound.tryFromJson(_data(body));
    if (round == null) throw const FormatException('dues round');
    return round;
  }

  @override
  Future<DuesRoundList> fetchRounds() async {
    final response = await ApiClient.instance.get<dynamic>(_rounds);
    final data = _data(response.data);
    if (data is! List) throw const FormatException('dues rounds');
    return DuesRoundList(
      rounds: [for (final j in data) ?DuesRound.tryFromJson(j)],
      serverToday: serverDayFromHeader(response.headers.value('date')),
    );
  }

  @override
  Future<DuesDetailResult> fetchDetail(int id) async {
    final response = await ApiClient.instance.get<dynamic>('$_rounds/$id');
    final detail = DuesRoundDetail.tryFromJson(_data(response.data));
    if (detail == null) throw const FormatException('dues detail');
    return DuesDetailResult(
      detail: detail,
      serverToday: serverDayFromHeader(response.headers.value('date')),
    );
  }

  @override
  Future<DuesPreview> preview({
    required DateTime start,
    required DateTime end,
    required int baseFee,
    required int perSessionFee,
  }) async {
    final response = await ApiClient.instance.get<dynamic>(
      '$_rounds/preview',
      queryParameters: {
        'startDate': serverDateText(start),
        'endDate': serverDateText(end),
        'baseFee': '$baseFee',
        'perSessionFee': '$perSessionFee',
      },
    );
    final preview = DuesPreview.tryFromJson(_data(response.data));
    if (preview == null) throw const FormatException('dues preview');
    return preview;
  }

  @override
  Future<DuesRound> create(DuesRoundDraft draft) async => _one(
    (await ApiClient.instance.post<dynamic>(
      _rounds,
      data: draft.toBody(),
    )).data,
  );

  @override
  Future<DuesRound> update(int id, DuesRoundDraft draft) async => _one(
    (await ApiClient.instance.put<dynamic>(
      '$_rounds/$id',
      data: draft.toBody(),
    )).data,
  );

  @override
  Future<void> delete(int id) async {
    await ApiClient.instance.delete<dynamic>('$_rounds/$id');
  }

  @override
  Future<List<DuesGroupAccount>> fetchAccounts() async {
    final response = await ApiClient.instance.get<dynamic>(_accounts);
    final data = _data(response.data);
    if (data is! List) throw const FormatException('dues accounts');
    return [for (final j in data) ?DuesGroupAccount.tryFromJson(j)];
  }

  @override
  Future<void> saveAccount(int groupId, DuesAccountInput input) async {
    await ApiClient.instance.put<dynamic>(
      '$_accounts/$groupId',
      data: input.toBody(),
    );
  }
}

final duesAdminRemoteProvider = Provider<DuesAdminRemote>(
  (ref) => const ApiDuesAdminRemote(),
);
