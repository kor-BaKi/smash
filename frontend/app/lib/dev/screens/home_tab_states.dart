import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/availability/availability_remote.dart';
import '../../features/home/model/activity_model.dart';
import '../../features/home/model/poll_model.dart';
import '../../features/home/model/transport_model.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import 'fake_activity.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import '../../features/semester_admin/semester_current.dart';
import 'fake_availability.dart';
import '../../features/dues_admin/dues_admin_remote.dart';
import '../../features/dues_member/dues_member_models.dart';
import '../../features/dues_member/dues_member_remote.dart';
import 'fake_dues_admin.dart';
import 'fake_my_dues.dart';
import 'fake_semester_admin.dart';
import 'fake_auth.dart';
import 'screen_entry.dart';

/// 조가 배정된 부원 (홈 갤러리와 테스트가 쓴다)
final galleryMemberWithGroup = UserInfo(
  id: 1,
  name: '테스트',
  role: 'MEMBER',
  studentNo: '3',
  groupId: 1,
);

/// 조가 배정된 임원
final galleryAdminWithGroup = UserInfo(
  id: 2,
  name: '임원',
  role: 'ADMIN',
  studentNo: '1',
  groupId: 1,
);

/// 오늘 활동 한 건. 서버가 주는 값과 같은 모양이다 (서버가 버튼을 정한다)
TodayActivity galleryActivity({
  int id = 1,
  String group = '월 13:30 조',
  String type = 'REGULAR',
  bool mine = true,
  List<String> buttons = const ['ATTEND', 'ABSENT'],
  String? response,
  String? travel,
  String? target,
  bool closed = false,
}) => TodayActivity(
  activityId: id,
  activityDate: '2026-11-26',
  groupId: mine ? 1 : 2 + id,
  groupLabel: group,
  activityType: type,
  isMyGroup: mine,
  availableButtons: buttons,
  myParticipation: response == null
      ? null
      : ParticipationInfo(
          participationId: id * 10,
          type: response,
          targetDate: target,
          travelType: travel,
        ),
  voteClosed: closed,
);

/// 투표 한 건 (진행 중). [voted]는 내가 고른 선택지의 번호(0부터), null이면 투표 전
PollInfo galleryPoll({
  int id = 1,
  String title = 'MT 날짜 정하기',
  int? voted,
  bool anonymous = false,
  String createdAt = '2026-11-20T10:00:00',
  String? closedAt = '2026-11-30T14:00:00',
  List<String> options = const ['토요일', '일요일'],
  String? description,
  bool expired = false,
  bool ended = false,
  List<int> voteCounts = const [],
  List<List<String>> voters = const [],
}) => PollInfo(
  id: id,
  title: title,
  description: description,
  isAnonymous: anonymous,
  isClosed: ended,
  isExpired: expired || ended,
  closedAt: closedAt,
  createdAt: createdAt,
  myVotedOptionId: voted == null ? null : id * 10 + voted,
  options: [
    for (var i = 0; i < options.length; i++)
      PollOptionResult(
        id: id * 10 + i,
        content: options[i],
        orderIndex: i,
        voteCount: i < voteCounts.length ? voteCounts[i] : (i == 0 ? 3 : 1),
        voters: i < voters.length ? voters[i] : const [],
      ),
  ],
);

List<Override> _overrides(
  UserInfo user, {
  List<TodayActivity> activities = const [],
  bool loaded = true,
  Object? loadError,
  Set<int> busy = const {},
  List<PollInfo> polls = const [],
  PollState? pollState,
  Future<void> Function(FakePollNotifier self, bool silent)? onLoadOpenPolls,
  List<TransportGroupInfo> transportGroups = const [],
  SemesterCurrentRemote? semesterRemote,
  FakeMyDuesRemote? duesRemote,
  FakeDuesAdminRemote? roundsRemote,
}) => [
  // 임원의 홈은 다음 회비 기간 카드를 위해 회차와 학기를 받는다 (기본은 알릴 것이 없음: 카드가 없다)
  duesAdminRemoteProvider.overrideWithValue(
    roundsRemote ?? FakeDuesAdminRemote(),
  ),
  semesterAdminRemoteProvider.overrideWithValue(FakeSemesterAdminRemote()),
  // 회비 카드가 현재 회차를 받는다: 서버 없이 가짜로 바꾼다 (기본은 회차 없음: 카드가 없다)
  myDuesRemoteProvider.overrideWithValue(duesRemote ?? FakeMyDuesRemote()),
  // 오늘 활동이 없을 때 방학 안내가 학기를 받는다: 서버 없이 가짜로 바꾼다 (기본은 학기 중)
  semesterCurrentRemoteProvider.overrideWithValue(
    semesterRemote ?? FakeSemesterCurrentRemote.inSemester(),
  ),
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: user)),
  ),
  // 조가 없는 부원의 안내 카드가 가능 요일을 받는다: 서버 없이 "안 냄"으로 뜨도록 가짜로 바꾼다
  availabilityRemoteProvider.overrideWithValue(FakeAvailabilityRemote()),
  activityProvider.overrideWith(
    (ref) => FakeActivityNotifier(
      activities: activities,
      loaded: loaded,
      loadError: loadError,
      busy: busy,
    ),
  ),
  pollProvider.overrideWith((ref) {
    final n = FakePollNotifier(pollState ?? PollState(polls: polls));
    n.onLoadOpen = onLoadOpenPolls;
    return n;
  }),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(transportGroups),
  ),
];

/// 서버가 주는 실제 조 이름 모양 ("수 1-3시": 요일과 시간대). 하루 활동은 많아야 둘이다
const _slot1 = '수 1-3시';
const _slot2 = '수 3-5시';

/// 홈 탭 (D4): 머리말, 조 미배정 안내, 오늘 활동 카드들(시간대 순, 모두 보임), 진행 중인 투표(최신 2개와 더 보기).
/// 서버 없이 가짜 활동과 투표로 뜬다. 이월 시트, 이동 방법 시트, 호차 영역은 "홈 시트와 호차 (S3b-2)" 항목에서 본다. 정산(택시비 정산 화면)은 S3c에서 새로 만든다.
/// 마감은 서버 값으로만 바뀐다. 취소된 활동은 서버가 오늘 목록에 주지 않으므로 상태가 없다.
final homeTabScreenEntry = ScreenEntry(
  name: '홈 탭 (D4)',
  description:
      '머리말(날짜, 인사), 조 미배정 안내, 오늘 활동 카드(시간대 순 정렬, 내 조 배지, 응답 종류별 표시, 마감 전과 후), 진행 중인 투표(0, 1, 2개와 더 보기), 임원 홈, 활동 없는 날, 불러오기 중과 실패. 마감은 서버 값으로만 바뀐다',
  path: '/home',
  builder: (_) => Theme(data: AppTheme.dark(), child: const HomePage()),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '활동 1개, 응답 전 (마감 전, 참여 / 불참)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
      ),
    ),
    ScreenState(
      '활동 2개 (내 조 1-3시 + 다른 조 3-5시, 서버는 거꾸로 줌)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            id: 2,
            group: _slot2,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
          galleryActivity(id: 1, group: _slot1),
        ],
      ),
    ),
    ScreenState(
      '활동 2개 (다른 조 1-3시 + 내 조 3-5시: 내 조가 아래)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(id: 1, group: _slot2),
          galleryActivity(
            id: 2,
            group: _slot1,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '응답함: 참여 (이동 방법 정하지 않음, 호차 배정 대기)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1, response: 'REGULAR')],
      ),
    ),
    ScreenState(
      '응답함: 참여 (같이 가요)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            response: 'REGULAR',
            travel: 'TOGETHER',
          ),
        ],
      ),
    ),
    ScreenState(
      '응답함: 참여, 호차 배정됨 (임시로 새 모양만 입힌 호차 영역)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            response: 'REGULAR',
            travel: 'TOGETHER',
          ),
        ],
        transportGroups: [
          TransportGroupInfo(
            groupId: 1,
            groupNumber: 2,
            members: [
              TransportMemberInfo(userId: 1, name: '테스트'),
              TransportMemberInfo(userId: 5, name: '김하늘'),
              TransportMemberInfo(userId: 6, name: '박서준'),
            ],
          ),
        ],
      ),
    ),
    ScreenState(
      '응답함: 불참 (이동 방법 없음)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1, response: 'ABSENT')],
      ),
    ),
    ScreenState(
      '응답함: 이월',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            response: 'CARRYOVER',
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '응답함: 이월 (앞으로 있을 날을 미리 씀)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            response: 'CARRYOVER',
            target: '2027-01-08',
            travel: 'TOGETHER',
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '응답함: 타조참 (다른 조 활동)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot2,
            mine: false,
            response: 'OTHER_GROUP',
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '자유활동 (참여 / 불참)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            type: 'FREE',
            group: _slot1,
            buttons: const ['FREE_ATTEND', 'ABSENT'],
          ),
        ],
      ),
    ),
    ScreenState(
      '자유활동 응답함 (자유활동 참여)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            type: 'FREE',
            group: _slot1,
            buttons: const ['FREE_ATTEND', 'ABSENT'],
            response: 'FREE_ATTEND',
            travel: 'TOGETHER',
          ),
        ],
      ),
    ),
    ScreenState(
      '이월해서 쓴 날 (이월 / 타조참만)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '응답 중 (버튼이 잠김)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        busy: const {1},
      ),
    ),
    ScreenState(
      '마감 후, 응답함 (다시 선택 없음)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            group: _slot1,
            response: 'REGULAR',
            travel: 'ALONE',
            closed: true,
          ),
        ],
      ),
    ),
    ScreenState(
      '마감 후, 불참으로 응답함',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(group: _slot1, response: 'ABSENT', closed: true),
        ],
      ),
    ),
    ScreenState(
      '마감 후, 응답 못 함 (응답 시간이 지났어요)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1, closed: true)],
      ),
    ),
    ScreenState(
      '조 미배정 부원 (안내 + 다른 조 활동 2개, 이월 버튼 없음)',
      overrides: _overrides(
        FakeAuthNotifier.fakeUser,
        activities: [
          galleryActivity(
            id: 1,
            group: _slot1,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
          galleryActivity(
            id: 2,
            group: _slot2,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '조 미배정 임원 (안내 + 가능 요일 제출하기)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin),
    ),
    ScreenState(
      '투표 0개 (활동만)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
      ),
    ),
    ScreenState(
      '투표 1개, 투표 전',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [galleryPoll()],
      ),
    ),
    ScreenState(
      '투표 1개, 투표함 (결과와 내 선택, 익명)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [galleryPoll(voted: 0, anonymous: true)],
      ),
    ),
    ScreenState(
      '투표 2개 (최신순)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [
          galleryPoll(
            id: 1,
            title: 'MT 날짜 정하기',
            createdAt: '2026-11-20T10:00:00',
          ),
          galleryPoll(
            id: 2,
            title: '회식 메뉴 정하기',
            createdAt: '2026-11-24T09:00:00',
            options: const ['고기', '회', '치킨'],
            voted: 1,
          ),
        ],
      ),
    ),
    ScreenState(
      '투표 3개 (최신 2개와 더 보기)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [
          galleryPoll(
            id: 1,
            title: 'MT 날짜 정하기',
            createdAt: '2026-11-20T10:00:00',
          ),
          galleryPoll(
            id: 2,
            title: '회식 메뉴 정하기',
            createdAt: '2026-11-24T09:00:00',
            options: const ['고기', '회', '치킨'],
          ),
          galleryPoll(
            id: 3,
            title: '신입 환영회 시간',
            createdAt: '2026-11-25T18:00:00',
            options: const ['금요일 저녁', '토요일 점심'],
          ),
        ],
      ),
    ),
    ScreenState(
      '활동 1개 + 투표 1개 + 회비 카드 (투표 아래)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [galleryPoll(id: 1, title: 'MT 날짜 정하기')],
        duesRemote: FakeMyDuesRemote(rounds: [fakeDuesRound()]),
      ),
    ),
    ScreenState(
      '활동 없음 + 회비 카드 2개 (1차와 기한 지남)',
      overrides: _overrides(
        galleryMemberWithGroup,
        duesRemote: FakeMyDuesRemote(
          rounds: [
            fakeDuesRound(id: 1, level: MyDuesLevel.opened, overdue: true),
            fakeDuesRound(
              id: 2,
              name: '1월 회비',
              dueDate: DateTime(2026, 12, 30),
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '활동 2개 + 투표 3개 (시간대 순 카드, 투표 최신 2개와 더 보기)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            id: 2,
            group: _slot2,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
          galleryActivity(id: 1, group: _slot1),
        ],
        polls: [
          galleryPoll(
            id: 1,
            title: 'MT 날짜 정하기',
            createdAt: '2026-11-20T10:00:00',
          ),
          galleryPoll(
            id: 2,
            title: '회식 메뉴 정하기',
            createdAt: '2026-11-24T09:00:00',
            options: const ['고기', '회', '치킨'],
            voted: 1,
          ),
          galleryPoll(
            id: 3,
            title: '신입 환영회 시간',
            createdAt: '2026-11-25T18:00:00',
            options: const ['금요일 저녁', '토요일 점심'],
          ),
        ],
      ),
    ),
    ScreenState(
      '투표 영역 불러오는 중 (활동 카드는 그대로)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        pollState: const PollState(openLoading: true),
      ),
    ),
    ScreenState(
      '투표 영역 불러오기 실패 (안내와 다시 시도, 활동 카드는 그대로)',
      hint: '다시 시도를 누르면 가짜 서버가 열린 투표를 돌려줘요',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        pollState: const PollState(openFailed: true),
        // 홈에 들어올 때 하는 첫 불러오기는 실패한 모습을 그대로 두고, "다시 시도"부터 가짜 서버가 투표를 돌려준다
        onLoadOpenPolls: (self, silent) async {
          if (self.openLoadCalls.length < 2) return;
          await Future<void>.delayed(const Duration(milliseconds: 400));
          self.setState(
            PollState(openPolls: [galleryPoll()], openLoaded: true),
          );
        },
      ),
    ),
    ScreenState(
      '투표 새로고침 실패 (보이던 투표는 그대로)',
      hint: '당겨서 새로고침해도 실패하면 보이던 투표와 활동은 그대로예요 (알림 없음)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        polls: [
          galleryPoll(),
          galleryPoll(
            id: 2,
            title: '회식 메뉴 정하기',
            createdAt: '2026-11-24T09:00:00',
          ),
        ],
        onLoadOpenPolls: (self, silent) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        },
      ),
    ),
    ScreenState(
      '임원 홈 (조 있음, 활동 2개와 투표)',
      overrides: _overrides(
        galleryAdminWithGroup,
        activities: [
          galleryActivity(
            id: 1,
            group: _slot1,
            response: 'REGULAR',
            travel: 'TOGETHER',
          ),
          galleryActivity(
            id: 2,
            group: _slot2,
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
        polls: [galleryPoll()],
      ),
    ),
    ScreenState(
      '임원 홈: 다음 회비 기간을 정하지 않음 (곧 끝남)',
      overrides: _overrides(
        galleryAdminWithGroup,
        activities: [galleryActivity(group: _slot1)],
        roundsRemote: FakeDuesAdminRemote(
          rounds: fakeDuesRounds().sublist(1),
          today: DateTime(2026, 12, 24),
        ),
      ),
    ),
    ScreenState(
      '임원 홈: 다음 회비 기간을 정하지 않음 (이미 끝남)',
      overrides: _overrides(
        galleryAdminWithGroup,
        roundsRemote: FakeDuesAdminRemote(rounds: fakeDuesRounds().sublist(2)),
      ),
    ),
    ScreenState('오늘은 활동이 없어요', overrides: _overrides(galleryMemberWithGroup)),
    ScreenState(
      '오늘은 활동이 없어요: 방학 (다음 학기 3월 2일)',
      overrides: _overrides(
        galleryMemberWithGroup,
        semesterRemote: FakeSemesterCurrentRemote.vacationWithNext(),
      ),
    ),
    ScreenState(
      '오늘은 활동이 없어요: 방학 (다음 학기 미정)',
      overrides: _overrides(
        galleryMemberWithGroup,
        semesterRemote: FakeSemesterCurrentRemote.vacationNoNext(),
      ),
    ),
    ScreenState(
      '오늘은 활동이 없어요: 학기 정보를 못 받음 (지금 문구)',
      overrides: _overrides(
        galleryMemberWithGroup,
        semesterRemote: FakeSemesterCurrentRemote(error: Exception('network')),
      ),
    ),
    ScreenState(
      '처음 불러오는 중 (오래 걸림)',
      overrides: _overrides(galleryMemberWithGroup, loaded: false),
    ),
    ScreenState(
      '처음 불러오기 실패',
      overrides: _overrides(
        galleryMemberWithGroup,
        loaded: false,
        loadError: Exception('network'),
      ),
    ),
    ScreenState(
      '새로고침 실패 (보이던 활동은 그대로)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(group: _slot1)],
        loadError: Exception('network'),
      ),
    ),
    ScreenState(
      '긴 이름과 긴 조 이름, 긴 투표 이름 (큰 글자에서 줄바꿈)',
      overrides: _overrides(
        UserInfo(
          id: 9,
          name: '아주아주긴이름을가진부원',
          role: 'MEMBER',
          studentNo: '9',
          groupId: 1,
        ),
        activities: [
          galleryActivity(
            group: '월요일 오후 1시 30분 정규활동 조',
            response: 'OTHER_GROUP',
            travel: 'TOGETHER',
          ),
        ],
        polls: [
          galleryPoll(
            title: '다음 달 정기 모임의 장소와 시간을 함께 정해 봐요',
            options: const ['학교 앞 체육관 오후 일곱 시', '시청 근처 체육관 오후 여섯 시'],
          ),
        ],
      ),
    ),
  ],
);
