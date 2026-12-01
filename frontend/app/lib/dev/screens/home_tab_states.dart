import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/activity_model.dart';
import '../../features/home/model/poll_model.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import 'fake_activity.dart';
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
          travelType: travel,
        ),
  voteClosed: closed,
);

PollInfo _poll(int id) => PollInfo(
  id: id,
  title: 'MT 날짜 정하기',
  isAnonymous: false,
  isClosed: false,
  isExpired: false,
  createdAt: '2026-11-20T10:00:00',
  options: [
    PollOptionResult(
      id: id * 10,
      content: '토요일',
      orderIndex: 0,
      voteCount: 3,
      voters: const [],
    ),
    PollOptionResult(
      id: id * 10 + 1,
      content: '일요일',
      orderIndex: 1,
      voteCount: 1,
      voters: const [],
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
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: user)),
  ),
  activityProvider.overrideWith(
    (ref) => FakeActivityNotifier(
      activities: activities,
      loaded: loaded,
      loadError: loadError,
      busy: busy,
    ),
  ),
  pollProvider.overrideWith((ref) => FakePollNotifier(PollState(polls: polls))),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(),
  ),
];

/// 홈 탭 (S3b-1): 머리말, 오늘 활동 카드의 모든 상태, 조 미배정, 빈 날, 불러오기 실패.
/// 서버 없이 가짜 활동으로 뜬다. 투표 카드와 호차 영역은 아직 옛 디자인이다 (S3b-3, S3b-2에서 교체)
final homeTabScreenEntry = ScreenEntry(
  name: '홈 탭 (S3b-1)',
  description:
      '머리말(날짜, 인사), 오늘 활동 카드(응답 전, 응답함, 마감, 자유활동, 이월한 날, 응답 중), 다른 조 활동 접기, 조 미배정 안내, 활동 없는 날, 불러오기 실패. 마감은 서버 값으로만 바뀐다',
  path: '/home',
  builder: (_) => Theme(data: AppTheme.dark(), child: const HomePage()),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '응답 전 (마감 전, 참여 / 불참)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity()],
      ),
    ),
    ScreenState(
      '응답함 (참여, 이동 방법 정하지 않음, 호차 배정 대기)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(response: 'REGULAR')],
      ),
    ),
    ScreenState(
      '응답함 (참여, 같이 가요)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(response: 'REGULAR', travel: 'TOGETHER')],
      ),
    ),
    ScreenState(
      '응답함 (불참: 이동 방법 없음)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(response: 'ABSENT')],
      ),
    ),
    ScreenState(
      '마감, 응답함 (다시 선택 없음)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(response: 'REGULAR', travel: 'ALONE', closed: true),
        ],
      ),
    ),
    ScreenState(
      '마감, 응답 안 함',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity(closed: true)],
      ),
    ),
    ScreenState(
      '자유활동 (참여 / 불참)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            type: 'FREE',
            group: '월 13:30 조',
            buttons: const ['FREE_ATTEND', 'ABSENT'],
          ),
        ],
      ),
    ),
    ScreenState(
      '이월해서 쓴 날 (이월 / 타조참만)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(buttons: const ['CARRYOVER', 'OTHER_GROUP']),
        ],
      ),
    ),
    ScreenState(
      '응답 중 (버튼이 잠김)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity()],
        busy: const {1},
      ),
    ),
    ScreenState(
      '내 조 활동 + 다른 조 활동 2개 (접힘)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(),
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
          galleryActivity(
            id: 3,
            group: '수 13:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '내 조 활동 없음 + 다른 조 활동 (펼쳐서 보임)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState('오늘은 활동이 없어요', overrides: _overrides(galleryMemberWithGroup)),
    ScreenState(
      '처음 불러오는 중',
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
        activities: [galleryActivity()],
        loadError: Exception('network'),
      ),
    ),
    ScreenState(
      '조 미배정 부원 (안내 + 다른 조 활동)',
      overrides: _overrides(
        FakeAuthNotifier.fakeUser,
        activities: [
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      ),
    ),
    ScreenState(
      '조 미배정 임원 (운영 탭 안내)',
      overrides: _overrides(FakeAuthNotifier.fakeAdmin),
    ),
    ScreenState(
      '임원 홈 (조 있음)',
      overrides: _overrides(
        galleryAdminWithGroup,
        activities: [galleryActivity(response: 'REGULAR', travel: 'TOGETHER')],
      ),
    ),
    ScreenState(
      '진행 중인 투표 (옛 디자인 카드가 아래에 이어짐)',
      overrides: _overrides(
        galleryMemberWithGroup,
        activities: [galleryActivity()],
        polls: [_poll(1)],
      ),
    ),
    ScreenState(
      '긴 이름과 긴 조 이름 (큰 글자에서 줄바꿈)',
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
      ),
    ),
  ],
);
