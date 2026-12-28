import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/transport/assign_model.dart';
import '../../features/transport/assign_page.dart';
import '../../features/transport/assign_provider.dart';
import 'fake_auth.dart';
import 'fake_transport_assign.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

/// 갤러리의 임원 (나): id 2
final UserInfo _me = galleryAdminWithGroup;

const _names = [
  '임원', // 2 (나)
  '김하늘',
  '박바다',
  '이구름',
  '최노을',
  '정다온',
  '한솔',
  '오가람',
  '윤서진',
  '강하준',
  '조은우',
  '신지안',
  '배도윤',
  '남서연',
  '문지후',
  '류하린',
];

AssignPerson _p(int index) => AssignPerson(
  userId: 2 + index,
  name: _names[index],
  studentNo: '20260${(101 + index).toString().padLeft(3, '0')}',
);

/// 함께 이동하는 16명 (임원 본인 포함)
final List<AssignPerson> _sixteen = [for (var i = 0; i < 16; i++) _p(i)];

/// 이름이 같은 네 명: 두 명만 구분 이름을 정했다
const _sameNames = [
  AssignPerson(
    userId: 41,
    name: '김민준',
    distinctName: '키 큰',
    studentNo: '20260141',
  ),
  AssignPerson(userId: 42, name: '김민준', studentNo: '20260142'),
  AssignPerson(
    userId: 43,
    name: '김민준',
    distinctName: '가나다라마바사아자차',
    studentNo: '20260143',
  ),
  AssignPerson(userId: 44, name: '김민준', studentNo: '20260144'),
];

final AssignPool _pool16 = AssignPool(candidates: _sixteen);

final List<AssignActivity> _oneActivity = const [
  AssignActivity(
    activityId: 1,
    label: '목 1-3시',
    dateText: '12월 10일',
    isMine: true,
    isToday: true,
  ),
];

AssignDraft _groups(List<List<int>> byIndex) => AssignDraft([
  for (final g in byIndex) [for (final i in g) 2 + i],
]);

Map<int, AssignPerson> _known(List<AssignPerson> extra) => {
  for (final p in [..._sixteen, ...extra]) p.userId: p,
};

AssignState _ready({
  AssignPool? pool,
  AssignDraft? draft,
  AssignDraft? server,
  int active = 0,
  bool saving = false,
  bool conflict = false,
  bool serverChanged = false,
  List<AssignPerson> extraKnown = const [],
  List<AssignActivity>? activities,
}) {
  final d = draft ?? const AssignDraft([[]]);
  return AssignState(
    phase: AssignPhase.ready,
    activities: activities ?? _oneActivity,
    activityId: 1,
    pool: pool ?? _pool16,
    known: _known(extraKnown),
    server: server ?? AssignDraft.empty,
    draft: d,
    activeGroup: active,
    saving: saving,
    conflict: conflict,
    conflictMessage: conflict
        ? '정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.'
        : null,
    serverChanged: serverChanged,
  );
}

final _presetProvider = Provider<TransportAssignPreset?>((ref) => null);

List<Override> _overrides(
  AssignState state, {
  TransportAssignPreset? preset,
  Future<AssignSaveResult> Function(FakeTransportAssignNotifier)? onSave,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _me)),
  ),
  transportAssignProvider.overrideWith(
    (ref) => FakeTransportAssignNotifier(initial: state, onSave: onSave),
  ),
  _presetProvider.overrideWithValue(preset),
];

/// 일부만 배정한 모습: 1호차 4명(가득), 2호차 2명, 3호차 비어 있음. 남은 사람 10명
final _partial = _ready(
  draft: _groups([
    [0, 1, 2, 3],
    [4, 5],
    [],
  ]),
  active: 1,
);

/// 서버에 이미 있는 배정 (12명, 3호차)
final _existing = _groups([
  [0, 1, 2, 3],
  [4, 5, 6, 7],
  [8, 9, 10, 11],
]);

final transportAssignScreenEntry = ScreenEntry(
  name: '호차 배정 (S8-1)',
  description:
      '임원이 활동 하나의 호차를 정한다. 넣을 호차를 고르고 사람을 눌러 넣고 빼는 탭 방식이다. 후보는 함께 이동으로 응답한 사람만이고, 호차당 최대 4명, 한 사람 한 호차, 빈 호차 없음을 앱이 막는다. 저장은 항상 전체를 보내며, 저장 전에 요약 확인을 거친다',
  path: '/admin/transport-assign',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          TransportAssignPage(preset: ref.watch(_presetProvider)),
    ),
  ),
  states: [
    // ---------------------------------------------------- 배정하기
    ScreenState(
      '후보 16명 기본 (임원 본인은 "나", 호차 하나)',
      overrides: _overrides(_ready()),
    ),
    ScreenState(
      '일부 배정 중 (1호차 가득, 2호차 2명, 3호차 비어 있음)',
      overrides: _overrides(_partial),
    ),
    ScreenState(
      '모든 호차가 가득 참 (4개 호차, 남은 사람 없음)',
      overrides: _overrides(
        _ready(
          draft: _groups([
            [0, 1, 2, 3],
            [4, 5, 6, 7],
            [8, 9, 10, 11],
            [12, 13, 14, 15],
          ]),
          active: 3,
        ),
      ),
    ),
    ScreenState(
      '호차 4명 초과 시도 안내 (가득 찬 1호차에 넣으려 함)',
      overrides: _overrides(
        _ready(
          draft: _groups([
            [0, 1, 2, 3],
            [],
          ]),
          active: 0,
        ),
        preset: const TransportAssignPreset(
          snack: '1호차는 이미 4명이에요. 다른 호차를 골라 주세요.',
        ),
      ),
    ),
    ScreenState(
      '오늘 활동이 둘 (활동 고르기)',
      overrides: _overrides(
        _ready(
          draft: _groups([
            [0, 1],
          ]),
          activities: const [
            AssignActivity(
              activityId: 1,
              label: '목 1-3시',
              dateText: '12월 10일',
              isMine: true,
              isToday: true,
            ),
            AssignActivity(
              activityId: 2,
              label: '목 3-5시',
              dateText: '12월 10일',
              isToday: true,
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '오늘이 아닌 활동 (알림 안내 없음)',
      overrides: _overrides(
        _ready(
          draft: _groups([
            [0, 1],
          ]),
          activities: const [AssignActivity(activityId: 1, label: '금 1-3시')],
        ),
        preset: const TransportAssignPreset(openConfirm: true),
      ),
    ),
    ScreenState(
      '이름이 같은 사람 (구분 이름, 정하지 않았으면 학번 끝 4자리)',
      overrides: _overrides(
        _ready(
          pool: AssignPool(
            candidates: [_sixteen[0], ..._sameNames.take(3)],
            undecided: [_sameNames[3]],
          ),
          draft: AssignDraft([
            [2, _sameNames[0].userId],
          ]),
          extraKnown: _sameNames,
        ),
      ),
    ),
    // ---------------------------------------------------- 저장하기
    ScreenState(
      '배정 안 된 사람이 남은 저장 확인 (기존 배정이 바뀜)',
      overrides: _overrides(
        _ready(
          server: _existing,
          draft: _groups([
            [0, 1, 2, 3],
            [4, 5, 6, 7],
            [8, 9, 10],
          ]),
        ),
        preset: const TransportAssignPreset(openConfirm: true),
      ),
    ),
    ScreenState(
      '저장 중 (입력과 버튼이 잠김)',
      overrides: _overrides(
        _ready(
          server: _existing,
          draft: _groups([
            [0, 1, 2, 3],
            [4, 5, 6, 7],
            [8, 9, 10, 12],
          ]),
          saving: true,
        ),
      ),
    ),
    ScreenState(
      '저장 실패 (서버의 배정은 그대로, 내 배정은 남음)',
      overrides: _overrides(
        _ready(server: _existing, draft: _partial.draft),
        preset: const TransportAssignPreset(
          snack: '저장하지 못했어요. 서버의 배정은 그대로예요. 다시 저장해 주세요.',
        ),
      ),
    ),
    ScreenState(
      '정산이 있어서 막힘 (409): 안내 영역과 안내창, 내 배정은 남음',
      overrides: _overrides(
        _ready(server: _existing, draft: _partial.draft, conflict: true),
        preset: const TransportAssignPreset(openConflict: true),
      ),
    ),
    // ---------------------------------------------------- 기존 배정과 응답이 바뀐 사람
    ScreenState(
      '응답이 바뀐 사람과 탈퇴한 회원이 호차에 있음',
      overrides: _overrides(
        _ready(
          pool: AssignPool(candidates: _sixteen.take(14).toList()),
          server: _groups([
            [0, 1, 2, 3],
            [4, 5, 14, 15],
          ]),
          draft: _groups([
            [0, 1, 2, 3],
            [4, 5, 14, 15],
          ]),
          extraKnown: const [
            AssignPerson(userId: 16, name: '문지후', studentNo: '20260115'),
            AssignPerson(userId: 17, name: AssignPerson.withdrawnName),
          ],
        ),
      ),
    ),
    ScreenState(
      '서버의 배정이 다른 곳에서 바뀜 (내 변경은 그대로)',
      overrides: _overrides(
        _ready(server: _existing, draft: _partial.draft, serverChanged: true),
      ),
    ),
    // ---------------------------------------------------- 후보 구성
    ScreenState(
      '이동 방법을 아직 고르지 않은 사람과 혼자 이동하는 사람',
      overrides: _overrides(
        _ready(
          pool: AssignPool(
            candidates: _sixteen.take(10).toList(),
            undecided: [_sixteen[10], _sixteen[11]],
            alone: [_sixteen[12], _sixteen[13], _sixteen[14]],
          ),
        ),
      ),
    ),
    ScreenState(
      '후보가 없음 (함께 이동하는 사람이 없음)',
      overrides: _overrides(
        _ready(
          pool: AssignPool(
            undecided: [_sixteen[10]],
            alone: [_sixteen[12], _sixteen[13]],
          ),
        ),
      ),
    ),
    // ---------------------------------------------------- 초기화
    ScreenState(
      '전체 초기화 확인 (되돌릴 수 없음)',
      overrides: _overrides(
        _ready(server: _existing, draft: _existing),
        preset: const TransportAssignPreset(openReset: true),
      ),
    ),
    ScreenState(
      '기존 배정이 있고 바뀐 것이 없음 (초기화 단추가 보임)',
      overrides: _overrides(_ready(server: _existing, draft: _existing)),
    ),
    // ---------------------------------------------------- 오류와 불러오기
    ScreenState(
      '오늘 활동 없음',
      overrides: _overrides(const AssignState(phase: AssignPhase.noActivity)),
    ),
    ScreenState('불러오는 중', overrides: _overrides(const AssignState())),
    ScreenState(
      '오류: 불러오지 못함',
      overrides: _overrides(
        AssignState(phase: AssignPhase.failed, loadError: Exception('연결 실패')),
      ),
    ),
    ScreenState(
      '오류: 활동을 찾을 수 없음 (404)',
      overrides: _overrides(const AssignState(phase: AssignPhase.gone)),
    ),
    ScreenState('직접 눌러 보기 (후보 16명, 서버 없이 동작)', overrides: _overrides(_ready())),
  ],
);
