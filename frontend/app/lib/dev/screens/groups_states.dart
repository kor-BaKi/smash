import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/groups/group_detail_page.dart';
import '../../features/groups/group_messages.dart';
import '../../features/groups/group_models.dart';
import '../../features/groups/groups_page.dart';
import '../../features/groups/groups_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/members/member_models.dart';
import '../../features/members/members_provider.dart';
import 'fake_auth.dart';
import 'fake_groups.dart';
import 'fake_members.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

MemberSummary _m(
  int id,
  String name,
  String no, {
  int? group,
  bool admin = false,
}) => MemberSummary(
  id: id,
  name: name,
  studentNo: no,
  status: 'ACTIVE',
  isAdmin: admin,
  groupId: group,
);

/// 임원 3명(조장, 부조장 후보), 조원 여러 명, 조가 없는 부원 2명
final List<MemberSummary> _members = [
  _m(2, '임원', '2025000001', group: 1, admin: true),
  _m(3, '강하준', '2026102001', group: 1),
  _m(4, '김서연', '2026102002', group: 1),
  _m(5, '박지후', '2026102003', group: 2, admin: true),
  _m(6, '오서윤', '2026102004', group: 2),
  _m(7, '이도윤', '2026102005'),
  _m(8, '최하린', '2026102006', group: 3),
  _m(9, '남궁민수아르테미스', '2026102007', group: 3),
  _m(10, '정우진', '2026102008'),
  _m(11, '한지민', '2026102009', group: 1, admin: true),
];

const _groups = [
  MemberGroup(
    id: 1,
    label: '월 1-3시',
    dayOfWeek: 'MON',
    timeSlot: 'SLOT_13_15',
    leaderUserId: 2,
    viceLeaderUserId: 11,
  ),
  MemberGroup(
    id: 2,
    label: '화 3-5시',
    dayOfWeek: 'TUE',
    timeSlot: 'SLOT_15_17',
    leaderUserId: 5,
  ),
  MemberGroup(id: 3, label: '수 1-3시', dayOfWeek: 'WED', timeSlot: 'SLOT_13_15'),
  MemberGroup(id: 4, label: '목 3-5시', dayOfWeek: 'THU', timeSlot: 'SLOT_15_17'),
];

MembersState _ready({
  List<MemberSummary>? members,
  List<MemberGroup>? groups,
}) => MembersState(
  phase: MembersPhase.ready,
  members: members ?? _members,
  groups: groups ?? _groups,
);

final _listPreset = Provider<GroupsPreset?>((ref) => null);
final _detailPreset = Provider<GroupDetailPreset?>((ref) => null);

List<Override> _overrides(
  MembersState s, {
  GroupsPreset? listPreset,
  GroupDetailPreset? detailPreset,
  GroupActionResult result = const GroupActionResult.ok(),
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  membersProvider.overrideWith((ref) => FakeMembersNotifier(initial: s)),
  groupActionsProvider.overrideWithValue(FakeGroupActions(result: result)),
  _listPreset.overrideWithValue(listPreset),
  _detailPreset.overrideWithValue(detailPreset),
];

final groupsScreenEntry = ScreenEntry(
  name: '조 관리 (S10-2)',
  description:
      '조 목록: 위에 요약("전체 N명")과 조 카드(조 이름, 인원, 조장, 부조장). 인원은 부원 목록과 같은 숫자이다. 조 만들기는 요일×시간대를 고르는 시트이고 한 번 만든 조는 지울 수 없다. 조를 누르면 조 상세로 간다',
  path: '/admin/groups',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => GroupsPage(preset: ref.watch(_listPreset)),
    ),
  ),
  states: [
    ScreenState('기본 (조 4개)', overrides: _overrides(_ready())),
    ScreenState('조가 하나도 없음', overrides: _overrides(_ready(groups: const []))),
    ScreenState('불러오는 중', overrides: _overrides(const MembersState())),
    ScreenState(
      '불러오기 실패',
      overrides: _overrides(
        MembersState(
          phase: MembersPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
    ScreenState(
      '조가 있는 부원이 없음 (조장과 부조장도 없음)',
      overrides: _overrides(
        _ready(
          members: [
            for (final m in _members)
              _m(m.id, m.name, m.studentNo, admin: m.isAdmin),
          ],
          groups: const [
            MemberGroup(
              id: 1,
              label: '월 1-3시',
              dayOfWeek: 'MON',
              timeSlot: 'SLOT_13_15',
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '조 만들기 시트 (일부 만들어짐)',
      overrides: _overrides(
        _ready(),
        listPreset: const GroupsPreset(openCreate: true),
      ),
    ),
    ScreenState(
      '조 만들기 시트 (두 개 고름)',
      overrides: _overrides(
        _ready(),
        listPreset: const GroupsPreset(
          openCreate: true,
          createSelected: [
            GroupSlot('FRI', 'SLOT_13_15'),
            GroupSlot('FRI', 'SLOT_15_17'),
          ],
        ),
      ),
    ),
    ScreenState(
      '조 만들기 시트 (모두 만들어져 있음)',
      overrides: _overrides(
        _ready(
          groups: [
            for (final s in GroupChoices.all)
              MemberGroup(
                id: GroupChoices.all.indexOf(s) + 1,
                label: GroupChoices.labelOf(s),
                dayOfWeek: s.dayOfWeek,
                timeSlot: s.timeSlot,
              ),
          ],
        ),
        listPreset: const GroupsPreset(openCreate: true),
      ),
    ),
    ScreenState(
      '조 만들기 시트 (저장 실패)',
      overrides: _overrides(
        _ready(),
        listPreset: const GroupsPreset(
          openCreate: true,
          createSelected: [GroupSlot('FRI', 'SLOT_13_15')],
          createSubmitOnOpen: true,
        ),
        result: const GroupActionResult.failed(GroupErrorKind.failed),
      ),
    ),
    ScreenState(
      '새로고침 실패 안내',
      overrides: _overrides(
        _ready(),
        listPreset: const GroupsPreset(
          snack: '새로고침하지 못했어요. 보이는 목록은 이전에 받은 값이에요.',
        ),
      ),
    ),
  ],
);

DetailOverrides _d(
  MembersState s, {
  GroupDetailPreset? preset,
  GroupActionResult result = const GroupActionResult.ok(),
}) => _overrides(s, detailPreset: preset, result: result);

typedef DetailOverrides = List<Override>;

final groupDetailScreenEntry = ScreenEntry(
  name: '조 상세 (S10-2)',
  description:
      '조 이름과 인원, 조장과 부조장(지정, 바꾸기, 해제 아이콘), 조원 목록(조에서 빼기 아이콘, 탭하면 부원 상세). 조장과 부조장은 활동 중인 임원만 맡는다. 해제와 조에서 빼기는 확인 시트를 거친다',
  path: '/admin/groups/detail',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          GroupDetailPage(groupId: 1, preset: ref.watch(_detailPreset)),
    ),
  ),
  states: [
    ScreenState('기본 (조장과 부조장 있음, 조원 4명)', overrides: _d(_ready())),
    ScreenState(
      '조장과 부조장 미지정, 조원 없음',
      overrides: _d(
        _ready(
          members: [
            for (final m in _members)
              _m(m.id, m.name, m.studentNo, admin: m.isAdmin),
          ],
          groups: const [
            MemberGroup(
              id: 1,
              label: '월 1-3시',
              dayOfWeek: 'MON',
              timeSlot: 'SLOT_13_15',
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '긴 이름과 긴 조 이름',
      overrides: _d(
        _ready(
          members: [
            _m(2, '남궁민수아르테미스', '2026102007', group: 1, admin: true),
            _m(3, '김서연', '2026102002', group: 1),
          ],
          groups: const [
            MemberGroup(
              id: 1,
              label: '월 1-3시 (신입 환영 집중 지원과 장기 참여자 혼합 조)',
              dayOfWeek: 'MON',
              timeSlot: 'SLOT_13_15',
              leaderUserId: 2,
            ),
          ],
        ),
      ),
    ),
    ScreenState('불러오는 중', overrides: _d(const MembersState())),
    ScreenState(
      '조장 지정 시트 (부조장은 목록에서 빠짐)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'leader'),
      ),
    ),
    ScreenState(
      '부조장 지정 시트 (조장은 목록에서 빠짐)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'vice'),
      ),
    ),
    ScreenState(
      '조장 지정 시트 (한 명 고름)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'leader', pickedId: 5),
      ),
    ),
    ScreenState(
      '조장 지정 시트 (임원이 없음)',
      overrides: _d(
        _ready(
          members: [
            for (final m in _members)
              _m(m.id, m.name, m.studentNo, group: m.groupId),
          ],
        ),
        preset: const GroupDetailPreset(openSheet: 'leader'),
      ),
    ),
    ScreenState(
      '조장 지정 시트 (저장 실패: 임원이 아니거나 같은 사람)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          openSheet: 'leader',
          pickedId: 5,
          submitOnOpen: true,
          moveOnOpen: false,
        ),
        result: const GroupActionResult.failed(GroupErrorKind.invalid),
      ),
    ),
    ScreenState(
      '조장 지정: 다른 조 소속인 임원 (옮길지 고르기)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          openSheet: 'leader',
          pickedId: 5,
          submitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '부조장 지정: 조가 없는 임원, 긴 이름 (옮길지 고르기)',
      overrides: _d(
        _ready(
          members: [
            ..._members,
            const MemberSummary(
              id: 20,
              name: galleryLongName,
              distinctName: galleryLongDistinct,
              studentNo: '2026102020',
              status: 'ACTIVE',
              isAdmin: true,
            ),
          ],
        ),
        preset: const GroupDetailPreset(
          openSheet: 'vice',
          pickedId: 20,
          submitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '조장 지정: 지정만 되고 옮기지 못함',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          openSheet: 'leader',
          pickedId: 5,
          submitOnOpen: true,
          moveOnOpen: true,
        ),
        result: const GroupActionResult.partly(
          GroupErrorKind.failed,
          LeaderMoveDone.assigned,
        ),
      ),
    ),
    ScreenState(
      '조장 지정: 옮기기만 되고 지정하지 못함',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          openSheet: 'leader',
          pickedId: 5,
          submitOnOpen: true,
          moveOnOpen: true,
        ),
        result: const GroupActionResult.partly(
          GroupErrorKind.failed,
          LeaderMoveDone.moved,
        ),
      ),
    ),
    ScreenState(
      '조장 해제 확인',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'clearLeader'),
      ),
    ),
    ScreenState(
      '조에서 빼기 확인 (일반 조원)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'release'),
      ),
    ),
    ScreenState(
      '조에서 빼기 확인 (조장인 조원)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(openSheet: 'releaseLeader'),
      ),
    ),
    ScreenState(
      '오류: 활동 중이 아닌 부원 (409)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          snack: GroupMessages.notActiveLeader,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '오류: 부원이나 조를 찾을 수 없음 (404)',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          snack: GroupMessages.notFound,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '오류: 저장하지 못함',
      overrides: _d(
        _ready(),
        preset: const GroupDetailPreset(
          snack: GroupMessages.saveFailed,
          snackError: true,
        ),
      ),
    ),
    for (final sheet in [false, true])
      ScreenState(
        '$galleryDistinctLabel: ${sheet ? '부조장 지정 시트의 임원' : '조장과 조원'}',
        overrides: _d(
          _ready(
            members: const [
              MemberSummary(
                id: 2,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
                studentNo: '2025000001',
                status: 'ACTIVE',
                isAdmin: true,
                groupId: 1,
              ),
              MemberSummary(
                id: 3,
                name: '김민준',
                distinctName: '키 큰',
                studentNo: '2026102001',
                status: 'ACTIVE',
                isAdmin: false,
                groupId: 1,
              ),
            ],
            groups: const [
              MemberGroup(
                id: 1,
                label: '월 1-3시',
                dayOfWeek: 'MON',
                timeSlot: 'SLOT_13_15',
                leaderUserId: 3,
              ),
            ],
          ),
          preset: sheet ? const GroupDetailPreset(openSheet: 'vice') : null,
        ),
      ),
  ],
);
