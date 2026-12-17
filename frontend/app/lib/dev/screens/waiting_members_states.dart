import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/waiting_members/waiting_member_models.dart';
import '../../features/waiting_members/waiting_member_widgets.dart';
import '../../features/waiting_members/waiting_members_page.dart';
import '../../features/waiting_members/waiting_members_provider.dart';
import 'fake_auth.dart';
import 'fake_waiting_members.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

WaitingMember _m(
  int id,
  String name,
  String studentNo, [
  WaitingStatus s = WaitingStatus.beforeSignup,
]) => WaitingMember(id: id, name: name, studentNo: studentNo, status: s);

/// 가입 전 6명, 불합격 2명 (이름 가나다 순)
final List<WaitingMember> _items = [
  _m(1, '강하준', '2026102001'),
  _m(2, '김서연', '2026102002'),
  _m(3, '박지후', '2026102003'),
  _m(4, '오서윤', '2026102004'),
  _m(5, '이도윤', '2026102005'),
  _m(6, '최하린', '2026102006'),
  _m(7, '임수아', '2026102007', WaitingStatus.rejected),
  _m(8, '정우진', '2026102008', WaitingStatus.rejected),
];

WaitingMembersState _ready(
  List<WaitingMember> items, {
  Set<int> busy = const {},
  bool registering = false,
}) => WaitingMembersState(
  phase: WaitingPhase.ready,
  items: items,
  busyIds: busy,
  registering: registering,
);

final _preset = Provider<WaitingMembersPreset?>((ref) => null);

WaitingRegisterOutcome _outcome(WaitingRegisterKind k, [Object? error]) =>
    WaitingRegisterOutcome(k, error: error);

DioException _http(int status, String message) => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.badResponse,
  response: Response(
    requestOptions: RequestOptions(path: '/x'),
    statusCode: status,
    data: {
      'error': {'code': 'X', 'message': message},
    },
  ),
);

List<Override> _overrides(
  WaitingMembersState s, {
  WaitingMembersPreset? preset,
  Future<WaitingRegisterOutcome> Function(WaitingRegisterInput)? onRegister,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  waitingMembersProvider.overrideWith(
    (ref) => FakeWaitingMembersNotifier(initial: s, onRegister: onRegister),
  ),
  _preset.overrideWithValue(preset),
];

const _typed = WaitingRegisterInput(
  name: '한서준',
  studentNo: '2026102099',
  department: '체육교육과',
  phone: '010-1234-5678',
);

final waitingMembersScreenEntry = ScreenEntry(
  name: '가입 대기 관리 (S9-2b)',
  description:
      '아직 가입하지 않은 합격자와 직접 등록한 사람을 보고 처리한다. 임원이 승인하는 단계는 없고, 이 사람들이 가입코드와 학번으로 가입하면 자동으로 부원이 된다. 줄마다 불합격 처리(가입이 막힘), 불합격 취소, 삭제(되돌릴 수 없음)를 확인 시트를 거쳐 한다. 한 명 직접 등록은 보조 단추이다',
  path: '/admin/waiting-members',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          WaitingMembersPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('가입 전 기본 (6명)', overrides: _overrides(_ready(_items))),
    ScreenState(
      '불합격 탭 (2명)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(filter: WaitingStatus.rejected),
      ),
    ),
    ScreenState(
      '빈 목록 (가입을 기다리는 사람 없음)',
      overrides: _overrides(_ready(const [])),
    ),
    ScreenState(
      '가입 전 탭이 비어 있음 (불합격만 있음)',
      overrides: _overrides(_ready([_items[6]])),
    ),
    ScreenState(
      '불합격 탭이 비어 있음',
      overrides: _overrides(
        _ready([
          for (final m in _items)
            if (m.status == WaitingStatus.beforeSignup) m,
        ]),
        preset: const WaitingMembersPreset(filter: WaitingStatus.rejected),
      ),
    ),
    ScreenState('불러오는 중', overrides: _overrides(const WaitingMembersState())),
    ScreenState(
      '불러오기 실패',
      overrides: _overrides(
        const WaitingMembersState(phase: WaitingPhase.failed),
      ),
    ),
    ScreenState(
      '한 사람 처리 중 (메뉴 잠김)',
      overrides: _overrides(_ready(_items, busy: {2})),
    ),
    ScreenState(
      '직접 등록 중 (단추 잠김)',
      overrides: _overrides(_ready(_items, registering: true)),
    ),
    ScreenState(
      '처리 메뉴 (가입 전: 불합격 처리, 삭제)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(openMenuFor: 2),
      ),
    ),
    ScreenState(
      '처리 메뉴 (불합격: 불합격 취소, 삭제)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          filter: WaitingStatus.rejected,
          openMenuFor: 7,
        ),
      ),
    ),
    ScreenState(
      '불합격 처리 확인 시트',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(openConfirm: 'reject'),
      ),
    ),
    ScreenState(
      '불합격 취소 확인 시트',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          filter: WaitingStatus.rejected,
          openConfirm: 'restore',
        ),
      ),
    ),
    ScreenState(
      '삭제 확인 시트',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(openConfirm: 'delete'),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (빈 입력)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(openRegister: true),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (입력 중)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: _typed,
        ),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (이름과 학번을 안 씀)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: WaitingRegisterInput(
            name: '',
            studentNo: '',
            phone: '010-1',
          ),
          registerSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (전화번호 형식 오류)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: WaitingRegisterInput(
            name: '한서준',
            studentNo: '2026102099',
            phone: '010 1234 5678',
          ),
          registerSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (이미 등록된 학번, 409)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: _typed,
          registerSubmitOnOpen: true,
        ),
        onRegister: (_) async =>
            _outcome(WaitingRegisterKind.alreadyRegistered),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (등록하지 못함, 인터넷 연결 없음)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: _typed,
          registerSubmitOnOpen: true,
        ),
        onRegister: (_) async => _outcome(
          WaitingRegisterKind.failedRechecked,
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (등록됐는지 확인하지 못함)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: _typed,
          registerSubmitOnOpen: true,
        ),
        onRegister: (_) async => _outcome(WaitingRegisterKind.failedUnverified),
      ),
    ),
    ScreenState(
      '직접 등록 시트 (서버가 입력을 거절, 400)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          openRegister: true,
          registerPrefill: _typed,
          registerSubmitOnOpen: true,
        ),
        onRegister: (_) async => _outcome(
          WaitingRegisterKind.invalidInput,
          _http(400, '이름을 입력해주세요.'),
        ),
      ),
    ),
    ScreenState(
      '상태가 바뀌어 있었음 안내',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          snack: '그 사이에 상태가 바뀌었어요. 가입했거나 이미 처리됐을 수 있어요. 목록을 다시 받았어요.',
        ),
      ),
    ),
    ScreenState(
      '삭제 오류 안내 (이미 가입한 부원, 409 MEMBER_NOT_PENDING)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          snack: WaitingDeleteMessages.notPending,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류 안내 (이미 삭제된 계정, 409 ALREADY_DELETED)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          snack: WaitingDeleteMessages.alreadyDeleted,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류 안내 (존재하지 않는 지원자, 404)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          snack: WaitingDeleteMessages.notFound,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류 안내 (성공이라는데 목록에 그대로 있음)',
      overrides: _overrides(
        _ready(_items),
        preset: const WaitingMembersPreset(
          snack: WaitingDeleteMessages.notRemoved,
        ),
      ),
    ),
  ],
);
