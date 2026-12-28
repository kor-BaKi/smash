import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/members/member_detail_page.dart';
import '../../features/members/member_detail_provider.dart';
import '../../features/members/member_messages.dart';
import '../../features/members/member_models.dart';
import '../../features/members/members_page.dart';
import '../../features/members/members_provider.dart';
import 'fake_auth.dart';
import 'fake_members.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

const _groups = [
  MemberGroup(
    id: 1,
    label: '월요일 오후 조',
    dayOfWeek: 'MON',
    timeSlot: 'SLOT_13_15',
  ),
  MemberGroup(
    id: 2,
    label: '화요일 저녁 조',
    dayOfWeek: 'TUE',
    timeSlot: 'SLOT_15_17',
  ),
  MemberGroup(
    id: 3,
    label: '수요일 오후 조',
    dayOfWeek: 'WED',
    timeSlot: 'SLOT_13_15',
  ),
  MemberGroup(
    id: 4,
    label: '목요일 저녁 조',
    dayOfWeek: 'THU',
    timeSlot: 'SLOT_15_17',
  ),
];

MemberSummary _m(
  int id,
  String name,
  String studentNo, {
  int? groupId,
  bool admin = false,
  String status = 'ACTIVE',
  String? distinct,
  bool same = false,
}) => MemberSummary(
  id: id,
  distinctName: distinct,
  hasSameName: same,
  name: name,
  studentNo: studentNo,
  status: status,
  isAdmin: admin,
  groupId: groupId,
);

/// 활동 중 11명(임원 2명, 미배정 2명, 긴 이름 포함)과 가입 전 1명, 불합격 1명 (이 둘은 목록에 보이지 않는다)
final List<MemberSummary> _members = [
  _m(2, '임원', '2025000001', groupId: 1, admin: true),
  _m(3, '강하준', '2026102001', groupId: 1),
  _m(4, '김서연', '2026102002', groupId: 2),
  _m(5, '박지후', '2026102003', groupId: 2, admin: true),
  _m(6, '오서윤', '2026102004', groupId: 3),
  _m(7, '이도윤', '2026102005'),
  _m(8, '최하린', '2026102006', groupId: 4),
  _m(9, '남궁민수아르테미스', '2026102007', groupId: 3),
  _m(10, '정우진', '2026102008'),
  _m(11, '한지민', '2026102009', groupId: 1),
  _m(12, '윤채원', '2026102010', groupId: 4),
  _m(13, '조가영', '2026102011', status: 'PENDING'),
  _m(14, '임수아', '2026102012', status: 'REJECTED'),
];

/// 이름이 같은 부원: 한 명은 구분 이름을 정했고 두 명은 아직이다
final List<MemberSummary> _sameNames = [
  ..._members.take(6),
  _m(31, '김민준', '2026102031', groupId: 1, distinct: '키 큰', same: true),
  _m(32, '김민준', '2026102032', groupId: 2, same: true),
  _m(33, '김민준', '2026102033', same: true),
  _m(
    34,
    '남궁민수아르테미스',
    '2026102034',
    groupId: 3,
    distinct: '가나다라마바사아자차',
    same: true,
  ),
];

MembersState _ready(List<MemberSummary> members, {List<MemberGroup>? groups}) =>
    MembersState(
      phase: MembersPhase.ready,
      members: members,
      groups: groups ?? _groups,
      unknownStatusCount: members.where((m) => !m.hasKnownStatus).length,
    );

final _listPreset = Provider<MembersPreset?>((ref) => null);

List<Override> _listOverrides(MembersState s, {MembersPreset? preset}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  membersProvider.overrideWith((ref) => FakeMembersNotifier(initial: s)),
  _listPreset.overrideWithValue(preset),
];

final membersScreenEntry = ScreenEntry(
  name: '부원 관리 목록 (S10-1)',
  description:
      '활동 중인 부원을 이름순으로 보여 준다. 가입 전과 불합격 계정은 서버가 함께 주지만 가입 대기 관리의 몫이라 보이지 않는다. 이름 또는 학번 검색과 필터 칩(전체, 임원, 미배정, 조별)을 함께 쓰고, 줄을 누르면 상세로 간다. 당겨서 새로고침한다',
  path: '/admin/members',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => MembersPage(preset: ref.watch(_listPreset)),
    ),
  ),
  states: [
    ScreenState('기본 (전체 11명)', overrides: _listOverrides(_ready(_members))),
    ScreenState(
      '검색 중 ("김")',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(query: '김'),
      ),
    ),
    ScreenState(
      '검색 결과 없음',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(query: '없는이름'),
      ),
    ),
    ScreenState(
      '필터: 임원',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(filter: MemberFilter.admin()),
      ),
    ),
    ScreenState(
      '필터: 미배정',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(filter: MemberFilter.unassigned()),
      ),
    ),
    ScreenState(
      '필터: 조 하나 + 검색',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(filter: MemberFilter.group(3), query: '남'),
      ),
    ),
    ScreenState(
      '필터 결과 없음 (조원이 없는 조)',
      overrides: _listOverrides(
        _ready(
          _members,
          groups: const [
            ..._groups,
            MemberGroup(id: 9, label: '금요일 오후 조'),
          ],
        ),
        preset: const MembersPreset(filter: MemberFilter.group(9)),
      ),
    ),
    ScreenState(
      '이름이 같은 부원 (구분 이름을 정해 달라는 안내)',
      overrides: _listOverrides(_ready(_sameNames)),
    ),
    ScreenState(
      '이름이 같은 부원만 보기',
      overrides: _listOverrides(
        _ready(_sameNames),
        preset: const MembersPreset(filter: MemberFilter.sameName()),
      ),
    ),
    ScreenState('불러오는 중', overrides: _listOverrides(const MembersState())),
    ScreenState(
      '불러오기 실패',
      overrides: _listOverrides(
        MembersState(
          phase: MembersPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
    ScreenState('부원이 없음', overrides: _listOverrides(_ready(const []))),
    ScreenState(
      '가입 전과 불합격만 있음 (활동 중 0명)',
      overrides: _listOverrides(_ready([_members[11], _members[12]])),
    ),
    ScreenState(
      '알 수 없는 상태의 계정이 있음',
      overrides: _listOverrides(
        _ready([
          ..._members.take(4),
          _m(20, '새상태', '2026109999', status: 'SUSPENDED'),
        ]),
      ),
    ),
    ScreenState(
      '새로고침 실패 안내',
      overrides: _listOverrides(
        _ready(_members),
        preset: const MembersPreset(snack: '새로고침하지 못했어요. 보이는 목록은 이전에 받은 값이에요.'),
      ),
    ),
    ScreenState(
      '삭제 뒤 돌아온 안내',
      overrides: _listOverrides(
        _ready(_members.where((m) => m.id != 7).toList()),
        preset: const MembersPreset(snack: '이도윤님을 삭제했어요.'),
      ),
    ),
  ],
);

// ------------------------------------------------------------------ 상세

MemberDetail _detail({
  int id = 4,
  String name = '김서연',
  String studentNo = '2026102002',
  bool admin = false,
  String? department = '디지털보안학과',
  String? phone = '010-1234-5678',
  int? groupId = 2,
  String? groupLabel = '화요일 저녁 조',
  List<MemberNote>? notes,
  String? distinct,
  bool same = false,
}) => MemberDetail(
  id: id,
  distinctName: same ? distinct : null,
  savedDistinctName: distinct,
  hasSameName: same,
  name: name,
  studentNo: studentNo,
  isAdmin: admin,
  status: 'ACTIVE',
  department: department,
  phone: phone,
  groupId: groupId,
  groupLabel: groupLabel,
  notes:
      notes ??
      const [
        MemberNote(
          id: 1,
          content: '지난 학기 신입 환영회를 도와줬어요.',
          createdAt: '2026-11-03T18:20',
        ),
        MemberNote(
          id: 2,
          content: '목요일 활동은 수업 때문에 늦을 수 있어요.',
          createdAt: '2026-12-01T09:05',
        ),
      ],
);

MemberDetailState _ready2(MemberDetail d) =>
    MemberDetailState(phase: MemberDetailPhase.ready, detail: d);

final _detailPreset = Provider<MemberDetailPreset?>((ref) => null);

DioException _http(int status, String code) => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.badResponse,
  response: Response(
    requestOptions: RequestOptions(path: '/x'),
    statusCode: status,
    data: {
      'error': {'code': code, 'message': '서버 문구'},
    },
  ),
);

List<Override> _detailOverrides(
  MemberDetailState s, {
  MemberDetailPreset? preset,
  int? selfId,
  MemberActionResult actionResult = MemberActionResult.done,
  Object? failure,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  membersProvider.overrideWith(
    (ref) => FakeMembersNotifier(initial: _ready(_members)),
  ),
  memberDetailProvider.overrideWith(
    (ref, id) => FakeMemberDetailNotifier(
      id,
      initial: s,
      selfId: selfId,
      actionResult: actionResult,
      failure: failure,
    ),
  ),
  _detailPreset.overrideWithValue(preset),
];

final memberDetailScreenEntry = ScreenEntry(
  name: '부원 상세 (S10-1)',
  description:
      '부원 한 명의 헤더 카드(이름, 학번, 권한 알약과 권한 전환 아이콘), 기본 정보(이름, 학번, 학과, 조와 조 바꾸기 아이콘, 전화번호와 전화 걸기 아이콘), 정보 수정, 개인 메모(나에게만 보임), 부원 삭제. 내 계정은 권한 전환 아이콘이 흐리고 삭제를 앱이 막는다. 삭제는 되돌릴 수 없는 익명화라서 확인을 체크해야 단추가 켜진다',
  path: '/admin/members/detail',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          MemberDetailPage(memberId: 4, preset: ref.watch(_detailPreset)),
    ),
  ),
  states: [
    ScreenState(
      '기본 (일반 부원, 메모 2개)',
      overrides: _detailOverrides(_ready2(_detail())),
    ),
    ScreenState(
      '임원',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '박지후', id: 5)),
      ),
    ),
    ScreenState(
      '내 계정 (권한과 삭제 막힘)',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '임원', id: 2)),
        selfId: 2,
      ),
    ),
    ScreenState(
      '미배정, 연락처 없음, 메모 없음',
      overrides: _detailOverrides(
        _ready2(
          _detail(
            department: null,
            phone: '',
            groupId: null,
            groupLabel: null,
            notes: const [],
          ),
        ),
      ),
    ),
    ScreenState(
      '긴 이름, 긴 학과, 긴 조 이름',
      overrides: _detailOverrides(
        _ready2(
          _detail(
            name: '남궁민수아르테미스',
            department: '디지털보안융합소프트웨어인공지능공학부 데이터사이언스전공',
            groupLabel: '월요일 오후 조 (신입 환영 집중 지원과 장기 참여자 혼합)',
          ),
        ),
      ),
    ),
    ScreenState(
      '전화번호 표시: 숫자만 저장된 값 (하이픈으로 끊어 보임)',
      overrides: _detailOverrides(_ready2(_detail(phone: '01012345678'))),
    ),
    ScreenState(
      '전화번호 표시: 10자리와 하이픈이 섞인 옛 값',
      overrides: _detailOverrides(_ready2(_detail(phone: '010-1234567'))),
    ),
    ScreenState(
      '전화번호 표시: 규칙에 안 맞는 값 (그대로 보임)',
      overrides: _detailOverrides(_ready2(_detail(phone: '+82 10-1234-5678'))),
    ),
    ScreenState(
      '불러오는 중',
      overrides: _detailOverrides(const MemberDetailState()),
    ),
    ScreenState(
      '불러오기 실패',
      overrides: _detailOverrides(
        MemberDetailState(
          phase: MemberDetailPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
    ScreenState(
      '이미 삭제된 부원 (404)',
      overrides: _detailOverrides(
        MemberDetailState(
          phase: MemberDetailPhase.gone,
          loadError: _http(404, 'RESOURCE_NOT_FOUND'),
        ),
      ),
    ),
    ScreenState(
      '메모를 쓰는 중 (나가면 확인)',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(noteText: '다음 주 활동 전에 연락해 보기'),
      ),
    ),
    ScreenState(
      '이름이 같은 부원: 구분 이름을 아직 정하지 않음',
      overrides: _detailOverrides(_ready2(_detail(name: '김민준', same: true))),
    ),
    ScreenState(
      '이름이 같은 부원: 구분 이름을 정함 (긴 이름)',
      overrides: _detailOverrides(
        _ready2(_detail(name: '남궁민수아르테미스', same: true, distinct: '가나다라마바사아자차')),
      ),
    ),
    ScreenState(
      '정한 구분 이름이 있지만 지금은 이름이 같은 부원이 없음',
      overrides: _detailOverrides(
        _ready2(_detail(name: '김민준', distinct: '키 큰')),
      ),
    ),
    ScreenState(
      '구분 이름 시트: 처음 정하기',
      overrides: _detailOverrides(
        _ready2(_detail(name: '김민준', same: true)),
        preset: const MemberDetailPreset(openSheet: 'distinctName'),
      ),
    ),
    ScreenState(
      '구분 이름 시트: 고치기와 지우기',
      overrides: _detailOverrides(
        _ready2(_detail(name: '김민준', same: true, distinct: '키 큰')),
        preset: const MemberDetailPreset(openSheet: 'distinctName'),
      ),
    ),
    ScreenState(
      '구분 이름 시트: 10자를 넘음',
      overrides: _detailOverrides(
        _ready2(_detail(name: '김민준', same: true)),
        preset: const MemberDetailPreset(
          openSheet: 'distinctName',
          distinctName: '가나다라마바사아자차카',
          distinctNameSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '구분 이름 시트: 이미 쓰는 구분 이름 (409)',
      overrides: _detailOverrides(
        _ready2(_detail(name: '김민준', same: true)),
        preset: const MemberDetailPreset(
          openSheet: 'distinctName',
          distinctName: '키 큰',
          distinctNameSubmitOnOpen: true,
        ),
        actionResult: MemberActionResult.failed,
        failure: _http(409, 'DUPLICATE_DISTINCT_NAME'),
      ),
    ),
    ScreenState(
      '정보 수정 시트',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(openSheet: 'info'),
      ),
    ),
    ScreenState(
      '정보 수정 시트: 전화번호 형식 오류',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          openSheet: 'info',
          infoPhone: '010-abcd',
          infoSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '정보 수정 시트: 저장 실패 (입력은 그대로)',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          openSheet: 'info',
          infoDepartment: '체육교육과',
          infoSubmitOnOpen: true,
        ),
        actionResult: MemberActionResult.failed,
        failure: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      ),
    ),
    ScreenState(
      '조 고르기 시트',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(openSheet: 'group'),
      ),
    ),
    ScreenState(
      '권한 확인 시트: 임원으로 지정',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(openSheet: 'roleToAdmin'),
      ),
    ),
    ScreenState(
      '권한 확인 시트: 부원으로 바꾸기',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '박지후', id: 5)),
        preset: const MemberDetailPreset(openSheet: 'roleToMember'),
      ),
    ),
    ScreenState(
      '권한 바꾸기 오류: 마지막 임원 (400 LAST_ADMIN)',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '박지후', id: 5)),
        preset: const MemberDetailPreset(
          snack: MemberMessages.lastAdminRole,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '메모 삭제 확인',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(openSheet: 'noteDelete'),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 체크 전 (단추 꺼짐)',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(openSheet: 'delete'),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 체크 후 (단추 켜짐)',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          openSheet: 'delete',
          deleteChecked: true,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류: 마지막 임원 (400 LAST_ADMIN)',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '박지후', id: 5)),
        preset: const MemberDetailPreset(
          snack: MemberMessages.lastAdminDelete,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류: 내 계정 (400 INVALID_REQUEST)',
      overrides: _detailOverrides(
        _ready2(_detail(admin: true, name: '임원', id: 2)),
        selfId: 2,
        preset: const MemberDetailPreset(
          snack: MemberMessages.selfDelete,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류: 이미 삭제됨 (404)',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          snack: MemberMessages.deleteNotFound,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류: 성공이라는데 목록에 남음',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          snack: MemberMessages.deleteNotRemoved,
          snackError: true,
        ),
      ),
    ),
    ScreenState(
      '삭제 오류: 일반 오류',
      overrides: _detailOverrides(
        _ready2(_detail()),
        preset: const MemberDetailPreset(
          snack: '삭제하지 못했어요. 네트워크 연결을 확인하고 다시 시도해 주세요.',
          snackError: true,
        ),
      ),
    ),
  ],
);
