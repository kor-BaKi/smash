import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/groups/groups_provider.dart';
import '../../features/groups/member_roster_page.dart';
import '../../features/groups/member_roster_provider.dart';
import '../../features/groups/roster_models.dart';
import '../../features/groups/roster_page.dart';
import '../../features/groups/semester_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/members/member_models.dart';
import '../../features/members/members_provider.dart';
import 'fake_auth.dart';
import 'fake_groups.dart';
import 'fake_members.dart';
import 'fake_semester.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

MemberSummary _m(
  int id,
  String name, {
  int? group,
  bool admin = false,
  String status = 'ACTIVE',
}) => MemberSummary(
  id: id,
  name: name,
  studentNo: '2026${id.toString().padLeft(6, '0')}',
  status: status,
  isAdmin: admin,
  groupId: group,
);

/// 월~금 × 1-3시/3-5시 열 개
const _tenGroups = [
  MemberGroup(
    id: 1,
    label: '월 1-3시',
    dayOfWeek: 'MON',
    timeSlot: 'SLOT_13_15',
    leaderUserId: 2,
    viceLeaderUserId: 3,
  ),
  MemberGroup(
    id: 2,
    label: '월 3-5시',
    dayOfWeek: 'MON',
    timeSlot: 'SLOT_15_17',
    leaderUserId: 4,
  ),
  MemberGroup(id: 3, label: '화 1-3시', dayOfWeek: 'TUE', timeSlot: 'SLOT_13_15'),
  MemberGroup(id: 4, label: '화 3-5시', dayOfWeek: 'TUE', timeSlot: 'SLOT_15_17'),
  MemberGroup(
    id: 5,
    label: '수 1-3시',
    dayOfWeek: 'WED',
    timeSlot: 'SLOT_13_15',
    leaderUserId: 5,
    viceLeaderUserId: 2,
  ),
  MemberGroup(id: 6, label: '수 3-5시', dayOfWeek: 'WED', timeSlot: 'SLOT_15_17'),
  MemberGroup(id: 7, label: '목 1-3시', dayOfWeek: 'THU', timeSlot: 'SLOT_13_15'),
  MemberGroup(id: 8, label: '목 3-5시', dayOfWeek: 'THU', timeSlot: 'SLOT_15_17'),
  MemberGroup(id: 9, label: '금 1-3시', dayOfWeek: 'FRI', timeSlot: 'SLOT_13_15'),
  MemberGroup(
    id: 10,
    label: '금 3-5시',
    dayOfWeek: 'FRI',
    timeSlot: 'SLOT_15_17',
  ),
];

const _names = [
  '강하준',
  '김서연',
  '박지후',
  '오서윤',
  '이도윤',
  '최하린',
  '정우진',
  '한지민',
  '남궁민수아르테미스',
  '서지안',
  '윤하늘',
  '장도현',
];

/// 임원 5명(2~5는 조장 후보, 6은 다른 조에 속한 조장 확인용)과 조원 여러 명, 조가 없는 부원 2명
List<MemberSummary> _members({int perGroup = 4}) {
  final list = <MemberSummary>[
    _m(2, '임원 가', group: 1, admin: true),
    _m(3, '임원 나', group: 1, admin: true),
    _m(4, '임원 다', group: 2, admin: true),
    _m(5, '임원 라', group: 6, admin: true), // 수 1-3시 조장이지만 수 3-5시 소속
  ];
  var id = 20;
  for (var g = 1; g <= 10; g++) {
    for (var i = 0; i < perGroup; i++) {
      list.add(_m(id++, _names[(g + i) % _names.length], group: g));
    }
  }
  list.add(_m(900, '조 없는 부원 가'));
  list.add(_m(901, '조 없는 부원 나'));
  list.add(_m(950, '가입 전 부원', status: 'PENDING'));
  return list;
}

MembersState _ready({
  List<MemberSummary>? members,
  List<MemberGroup> groups = _tenGroups,
}) => MembersState(
  phase: MembersPhase.ready,
  members: members ?? _members(),
  groups: groups,
);

List<Override> _o(
  MembersState members, {
  SemesterState semester = const SemesterState(),
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  membersProvider.overrideWith((ref) => FakeMembersNotifier(initial: members)),
  groupActionsProvider.overrideWithValue(FakeGroupActions()),
  semesterProvider.overrideWith(
    (ref) => PresetSemesterNotifier(
      remote: FakeSemesterRemote(previewValue: samplePreview()),
      initial: semester,
    ),
  ),
];

final rosterManagedScreenEntry = ScreenEntry(
  name: '조 편성표: 조 관리용 (S10-2 후속)',
  description:
      '열 = 조, 위에서 아래로 조장, 부조장, 조원(가나다순). 머리글(조 이름과 총원)은 세로로 스크롤해도 고정되고 가로 스크롤은 머리글과 본문이 함께 움직인다. 조원 이름을 누르면 부원 상세로 간다. 조가 없는 활동 중 부원이 있으면 맨 오른쪽에 "조 없음" 열이 생긴다. 쓰기는 없다',
  path: '/admin/groups/roster',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: const GroupRosterPage(source: RosterSource.managed),
  ),
  states: [
    ScreenState('조 10개, 조원 4명씩, 조 없음 열', overrides: _o(_ready())),
    ScreenState(
      '조 3개, 조원 없는 조 포함',
      overrides: _o(
        _ready(
          groups: _tenGroups.take(3).toList(),
          members: [
            _m(2, '임원 가', group: 1, admin: true),
            _m(20, '강하준', group: 1),
          ],
        ),
      ),
    ),
    ScreenState(
      '조원이 많은 표 (조마다 25명)',
      overrides: _o(_ready(members: _members(perGroup: 25))),
    ),
    ScreenState('조가 하나도 없음', overrides: _o(_ready(groups: const []))),
    ScreenState('불러오는 중', overrides: _o(const MembersState())),
    ScreenState(
      '불러오기 실패',
      overrides: _o(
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
      '$galleryDistinctLabel: 조 관리의 표',
      overrides: _o(
        _ready(
          groups: _tenGroups.take(3).toList(),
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
          ],
        ),
      ),
    ),
  ],
);

SemesterState _preview({
  Map<int, int> edits = const {},
  List<DirectAssignment> direct = const [],
}) => SemesterState(
  previewPhase: LoadPhase.ready,
  preview: samplePreview(),
  edits: edits,
  direct: direct,
);

MembersState _previewMembers() => const MembersState(
  phase: MembersPhase.ready,
  groups: [
    MemberGroup(
      id: 1,
      label: '월 1-3시',
      dayOfWeek: 'MON',
      timeSlot: 'SLOT_13_15',
      leaderUserId: 1,
    ),
    MemberGroup(
      id: 2,
      label: '화 3-5시',
      dayOfWeek: 'TUE',
      timeSlot: 'SLOT_15_17',
    ),
    MemberGroup(
      id: 3,
      label: '수 1-3시',
      dayOfWeek: 'WED',
      timeSlot: 'SLOT_13_15',
    ),
  ],
  members: [
    MemberSummary(
      id: 1,
      name: '기존 임원',
      studentNo: '2025000001',
      status: 'ACTIVE',
      isAdmin: true,
      groupId: 1,
    ),
    MemberSummary(
      id: 2,
      name: '기존 부원2',
      studentNo: '2025000002',
      status: 'ACTIVE',
      isAdmin: false,
      groupId: 1,
    ),
    MemberSummary(
      id: 4,
      name: '기존 부원4',
      studentNo: '2025000004',
      status: 'ACTIVE',
      isAdmin: false,
      groupId: 2,
    ),
    MemberSummary(
      id: 11,
      name: '김서연',
      studentNo: '2026000011',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 12,
      name: '강하준',
      studentNo: '2026000012',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 13,
      name: '박지후',
      studentNo: '2026000013',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 14,
      name: '오서윤',
      studentNo: '2026000014',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 15,
      name: '남궁민수아르테미스',
      studentNo: '2026000015',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 16,
      name: '이도윤',
      studentNo: '2026000016',
      status: 'ACTIVE',
      isAdmin: false,
    ),
    MemberSummary(
      id: 17,
      name: '최하린',
      studentNo: '2026000017',
      status: 'ACTIVE',
      isAdmin: false,
    ),
  ],
);

final rosterPreviewScreenEntry = ScreenEntry(
  name: '조 편성표: 미리보기용 (S10-2 후속)',
  description:
      '새 학기 조 편성 미리보기의 "표로 보기". 이미 조가 있는 부원은 그대로, 배정 예정인 부원은 연한 배경(스크린리더는 "배정 예정"이라고 읽음)이다. 조 바꾸기와 직접 정한 부원이 바로 반영되고, 가능 요일을 안 낸 부원은 "조 없음" 열에 있다. 읽기 전용이라 이름을 눌러도 이동하지 않는다. 아직 저장되지 않은 표이다',
  path: '/admin/semester/roster',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: const GroupRosterPage(source: RosterSource.preview),
  ),
  states: [
    ScreenState(
      '미리보기 표 (배정 5명 예정, 배정 못 함 2명)',
      overrides: _o(_previewMembers(), semester: _preview()),
    ),
    ScreenState(
      '미리보기 표: 조를 바꾼 뒤',
      overrides: _o(
        _previewMembers(),
        semester: _preview(edits: const {11: 1, 15: 1}),
      ),
    ),
    ScreenState(
      '미리보기 표: 한 명을 직접 정한 뒤',
      overrides: _o(
        _previewMembers(),
        semester: _preview(
          direct: const [DirectAssignment(userId: 16, name: '이도윤', groupId: 3)],
        ),
      ),
    ),
  ],
);

Map<String, Object?> _rosterMember(
  String name, {
  String? distinct,
  String position = 'MEMBER',
  bool me = false,
}) => {
  'name': name,
  'distinctName': distinct,
  'position': position,
  'isMe': me,
};

/// 서버(`GET /groups/roster`)가 주는 모양의 가짜 표. [mine]은 내가 든 조의 순서(0부터), null이면 조가 없다
List<Map<String, Object?>> sampleMemberRoster({
  int groups = 10,
  int perGroup = 4,
  int? mine,
  bool meLeader = false,
}) => [
  for (var g = 0; g < groups; g++)
    {
      'groupId': _tenGroups[g].id,
      'dayOfWeek': _tenGroups[g].dayOfWeek,
      'timeSlot': _tenGroups[g].timeSlot,
      'label': _tenGroups[g].label,
      // 조장은 어느 조 소속이든 온다: 둘째 조의 조장은 다른 조 소속이라 조원에는 없다
      'leader': g == mine && meLeader
          ? {'name': '테스트', 'distinctName': null, 'isMe': true}
          : g.isEven
          ? {'name': '임원 ${g + 1}', 'distinctName': null, 'isMe': false}
          : g == 1
          ? {'name': '임원 라', 'distinctName': null, 'isMe': false}
          : null,
      'viceLeader': g == 0
          ? {'name': '임원 나', 'distinctName': null, 'isMe': false}
          : null,
      'members': [
        if (g == mine && meLeader)
          _rosterMember('테스트', position: 'LEADER', me: true)
        else if (g.isEven)
          _rosterMember('임원 ${g + 1}', position: 'LEADER'),
        if (g == 0) _rosterMember('임원 나', position: 'VICE_LEADER'),
        for (var i = 0; i < perGroup; i++)
          _rosterMember(_names[(g + i) % _names.length]),
        if (g == 1) _rosterMember('김민준', distinct: '키 큰'),
        if (g == 2) _rosterMember('김민준', distinct: '가나다라마바사아자차'),
        if (g == mine && !meLeader) _rosterMember('테스트', me: true),
      ],
    },
];

List<Override> _memberOverrides(MemberRosterState state) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: galleryMemberWithGroup)),
  ),
  memberRosterProvider.overrideWith((ref) => FakeMemberRosterNotifier(state)),
];

List<Override> _memberData({
  int groups = 10,
  int perGroup = 4,
  int? mine,
  bool meLeader = false,
}) => _memberOverrides(
  MemberRosterState(
    data: buildMemberRoster(
      sampleMemberRoster(
        groups: groups,
        perGroup: perGroup,
        mine: mine,
        meLeader: meLeader,
      ),
    ),
  ),
);

/// 불러오기는 횟수만 세고 상태를 바꾸지 않는다
class FakeMemberRosterNotifier extends MemberRosterNotifier {
  FakeMemberRosterNotifier(MemberRosterState initial) {
    state = initial;
  }

  int loads = 0;
  int refreshes = 0;

  @override
  Future<void> load() async => loads++;

  @override
  Future<bool> refresh() async {
    refreshes++;
    return true;
  }
}

final rosterMemberScreenEntry = ScreenEntry(
  name: '조 편성표: 부원용 (S15-B)',
  description:
      '내 정보의 "조 편성표". 임원용과 같은 표이고 읽기 전용이라 이름을 눌러도 아무 일이 없다. 내 조가 처음부터 보이고 머리글에 "내 조", 내 이름 아래에 "나"가 있다. 조가 없는 부원도 본다',
  path: '/home/roster',
  builder: (_) => Theme(data: AppTheme.dark(), child: const MemberRosterPage()),
  states: [
    ScreenState('내 조가 맨 앞', overrides: _memberData(mine: 0)),
    ScreenState('내 조가 가운데 (그 조가 보이게 열림)', overrides: _memberData(mine: 5)),
    ScreenState(
      '내 조가 맨 뒤, 내가 조장',
      overrides: _memberData(mine: 9, meLeader: true),
    ),
    ScreenState('조가 없는 부원', overrides: _memberData()),
    ScreenState(
      '조 1개, 조원 1명',
      overrides: _memberData(groups: 1, perGroup: 0, mine: 0),
    ),
    ScreenState(
      '조원이 많은 표 (조마다 12명)',
      overrides: _memberData(perGroup: 12, mine: 4),
    ),
    ScreenState('조가 하나도 없음', overrides: _memberData(groups: 0)),
    ScreenState(
      '불러오는 중',
      overrides: _memberOverrides(const MemberRosterState()),
    ),
    ScreenState(
      '불러오기 실패',
      overrides: _memberOverrides(
        MemberRosterState(
          error: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
  ],
);
