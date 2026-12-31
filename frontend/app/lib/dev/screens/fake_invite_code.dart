import 'dart:async';

import '../../features/invite_code_admin/invite_code_models.dart';
import '../../features/invite_code_admin/invite_code_provider.dart';
import '../../features/invite_code_admin/invite_code_remote.dart';

/// 갤러리와 테스트가 쓰는 가입코드 (영문 대문자와 숫자 8글자)
const fakeInviteCodeValue = 'K7P2M9QX';

/// 다시 만들 때 가짜 서버가 차례로 내놓는 새 코드
const fakeNewInviteCodes = ['R4T8W3ZB', 'H6N5C2DL', 'Y9F1J7VG'];

InviteCode fakeInviteCode({
  bool active = true,
  String code = fakeInviteCodeValue,
}) => InviteCode(id: 1, code: code, isActive: active);

/// 갤러리와 테스트가 쓰는 가짜 서버. 서버를 건드리지 않고 호출을 기록한다.
/// - 오류 목록([fetchErrors], [createErrors], [toggleErrors])은 앞에서부터 한 번씩 그 호출을 그 오류로 실패시킨다
/// - [applyOnError]이면 쓰기가 실패(예: 연결 끊김)해도 서버에는 반영된 것으로 본다 (결과를 알 수 없는 오류 장면)
/// - [hangFetch], [hangWrite]이면 그 호출이 끝나지 않는다
class FakeInviteCodeRemote extends InviteCodeRemote {
  FakeInviteCodeRemote({
    List<InviteCode>? codes,
    List<Object> fetchErrors = const [],
    List<Object> createErrors = const [],
    List<Object> toggleErrors = const [],
    this.applyOnError = false,
    this.hangFetch = false,
    this.hangWrite = false,
  }) : codes = codes ?? [fakeInviteCode()],
       fetchErrors = [...fetchErrors],
       createErrors = [...createErrors],
       toggleErrors = [...toggleErrors];

  List<InviteCode> codes;
  final List<Object> fetchErrors;
  final List<Object> createErrors;
  final List<Object> toggleErrors;
  bool applyOnError;
  bool hangFetch;
  bool hangWrite;

  final List<String> calls = [];
  int _made = 0;

  InviteCode _next() {
    final value = fakeNewInviteCodes[_made % fakeNewInviteCodes.length];
    _made++;
    return InviteCode(
      id: codes.isEmpty ? 1 : codes.first.id,
      code: value,
      isActive: true,
    );
  }

  @override
  Future<List<InviteCode>> fetch() async {
    calls.add('fetch');
    if (hangFetch) return Completer<List<InviteCode>>().future;
    if (fetchErrors.isNotEmpty) throw fetchErrors.removeAt(0);
    return [...codes];
  }

  @override
  Future<InviteCode> create() async {
    calls.add('create');
    if (hangWrite) return Completer<InviteCode>().future;
    if (createErrors.isNotEmpty) {
      final e = createErrors.removeAt(0);
      if (applyOnError) codes = [_next()];
      throw e;
    }
    final made = _next();
    codes = [made];
    return made;
  }

  @override
  Future<void> setActive(int id, bool isActive) async {
    calls.add('setActive $id $isActive');
    if (hangWrite) return Completer<void>().future;
    if (toggleErrors.isNotEmpty) {
      final e = toggleErrors.removeAt(0);
      if (applyOnError) {
        codes = [
          for (final c in codes) c.id == id ? c.withActive(isActive) : c,
        ];
      }
      throw e;
    }
    codes = [for (final c in codes) c.id == id ? c.withActive(isActive) : c];
  }
}

/// 갤러리가 시작 상태를 정해 두려는 가입코드 화면 (불러오기는 하지 않는다. 쓰기는 [FakeInviteCodeRemote]를 거친다)
class PresetInviteCodeNotifier extends InviteCodeNotifier {
  PresetInviteCodeNotifier({
    required InviteCodeRemote remote,
    required InviteCodeState initial,
  }) : super(remote) {
    state = initial;
  }

  @override
  Future<void> load() async {}
}
