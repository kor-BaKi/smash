import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/dues_admin/dues_admin_remote.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import '../../features/dues_member/dues_member_remote.dart';
import 'fake_dues_admin.dart';
import 'fake_semester_admin.dart';
import 'fake_my_dues.dart';
import '../../features/home/activity_failure.dart';
import '../../features/home/model/activity_model.dart';
import '../../features/home/model/carryover_candidate_model.dart';
import '../../features/home/model/guarantee_period.dart';
import '../../features/home/model/transport_model.dart';
import '../../features/home/page/carryover_sheet.dart';
import '../../features/home/page/home_page.dart';
import '../../features/home/page/travel_sheet.dart';
import '../../features/home/provider/activity_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import '../../features/auth/model/auth_model.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

/// 화면이 뜬 뒤 첫 프레임에 시트를 여는 동작 (갤러리 상태가 시트 모습을 보이려는 것이다)
typedef _Launch = void Function(BuildContext context);

final _launchProvider = Provider<_Launch?>((ref) => null);

class _Opener extends ConsumerStatefulWidget {
  const _Opener({required this.child});

  final Widget child;

  @override
  ConsumerState<_Opener> createState() => _OpenerState();
}

class _OpenerState extends ConsumerState<_Opener> {
  @override
  void initState() {
    super.initState();
    final launch = ref.read(_launchProvider);
    if (launch == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) launch(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _slot = '수 1-3시';

CarryoverCandidate _future(int id, String date) =>
    CarryoverCandidate(targetActivityId: id, date: date, status: 'FUTURE');
CarryoverCandidate _past(int id, String date) =>
    CarryoverCandidate(targetActivityId: id, date: date, status: 'PAST_ABSENT');

/// 아직 활동이 만들어지지 않은 예정 날짜 (활동 id가 없다)
CarryoverCandidate _planned(String date) =>
    CarryoverCandidate(date: date, status: 'FUTURE');

final _plannedCandidates = [
  _future(9, '2026-11-30'),
  _planned('2026-12-07'),
  _planned('2026-12-10'),
  _past(8, '2026-11-19'),
];
final _oneCandidate = [_past(7, '2026-11-19')];
final _manyCandidates = [
  _future(9, '2026-11-30'),
  _past(7, '2026-11-12'),
  _past(8, '2026-11-19'),
];
final _futureOnly = [_future(9, '2026-11-30'), _future(10, '2026-12-03')];
final _longList = [
  _future(11, '2026-11-26'),
  _future(12, '2026-11-30'),
  _past(7, '2026-11-02'),
  _past(8, '2026-11-05'),
  _past(9, '2026-11-12'),
  _past(10, '2026-11-19'),
];

/// 이월 시트 상태에서 카드에 보이는 응답 전 활동 (이월 버튼이 있는 내 조 활동)
TodayActivity _carryoverActivity() =>
    galleryActivity(group: _slot, buttons: const ['CARRYOVER', 'OTHER_GROUP']);

/// 회차가 없는 달 (11월 전체)
final _november = GuaranteePeriod(
  start: DateTime(2026, 11, 1),
  end: DateTime(2026, 11, 30),
  label: '11월',
);

/// 달을 넘기는 회차
final _round = GuaranteePeriod(
  start: DateTime(2026, 11, 9),
  end: DateTime(2026, 12, 11),
  label: '2차 회비',
  isRound: true,
  roundId: 2,
);

List<Override> _overrides({
  List<TodayActivity>? activities,
  List<CarryoverCandidate> candidates = const [],
  bool candidatesLoading = false,
  bool candidatesFailed = false,
  List<TransportGroupInfo> groups = const [],
  bool transportLoading = false,
  String? transportError,
  _Launch? launch,
  FakeActivityNotifier Function(FakeActivityNotifier)? tweak,
  GuaranteePeriod? period,
  UserInfo? user,
}) => [
  // 임원의 홈이 다음 회비 기간 카드를 위해 받는 회차: 서버 없이 가짜(회차 없음)로 바꾼다
  duesAdminRemoteProvider.overrideWithValue(
    FakeDuesAdminRemote(rounds: const []),
  ),
  semesterAdminRemoteProvider.overrideWithValue(FakeSemesterAdminRemote()),
  // 홈의 회비 카드가 받는 요청: 서버 없이 가짜(회차 없음)로 바꾼다
  myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(
      initial: AuthState(user: user ?? galleryMemberWithGroup),
    ),
  ),
  activityProvider.overrideWith((ref) {
    final n = FakeActivityNotifier(
      activities: activities ?? [_carryoverActivity()],
      candidates: candidates,
      candidatesLoading: candidatesLoading,
      candidatesFailed: candidatesFailed,
    )..period = period ?? _november;
    return tweak == null ? n : tweak(n);
  }),
  pollProvider.overrideWith((ref) => FakePollNotifier()),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier.withState(
      groups: groups,
      loading: transportLoading,
      error: transportError,
    ),
  ),
  if (launch != null) _launchProvider.overrideWithValue(launch),
];

_Launch _carryover({CarryoverSheetPreset? preset}) =>
    (context) => showCarryoverSheet(
      context,
      activityId: 1,
      activityDate: '2026-11-26',
      groupLabel: _slot,
      preset: preset,
    );

_Launch _travel({TravelSheetPreset? preset}) =>
    (context) => showTravelTypeSheet(context, activityId: 1, preset: preset);

TodayActivity _responded({String? travel, String response = 'REGULAR'}) =>
    galleryActivity(group: _slot, response: response, travel: travel);

TransportGroupInfo _group(int number, List<String> names) => TransportGroupInfo(
  groupId: number,
  groupNumber: number,
  members: [
    for (var i = 0; i < names.length; i++)
      TransportMemberInfo(
        // 첫 사람이 나(갤러리 부원의 id는 1)이다
        userId: i == 0 ? 1 : 100 + i,
        name: names[i],
      ),
  ],
);

/// 이월 시트, 이동 방법 시트, 호차 영역 (S3b-2). 서버 없이 가짜 데이터로 뜨고, 시트는 상태가 뜨자마자 열려 있다.
/// 글자 크기와 폭은 갤러리의 조건 바꾸기로 본다 (큰 글자와 좁은 폭, 긴 날짜 목록).
final homeSheetsScreenEntry = ScreenEntry(
  name: '홈 시트와 호차 (S3b-2)',
  description:
      '이월 시트(후보 불러오는 중, 후보 하나, 두 묶음, 한 묶음, 없음, 불러오기 실패, 선택됨, 확정 중, 확정 실패), 이동 방법 시트(선택 전, 선택됨, 요청 중, 실패), 활동 카드 안의 호차 영역(대기, 배정됨, 불러오는 중, 불러오기 실패)',
  path: '/home',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: _Opener(child: const HomePage()),
  ),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '이월 시트: 후보 불러오는 중',
      overrides: _overrides(
        candidatesLoading: true,
        launch: _carryover(),
        tweak: (n) => n..onLoadCandidates = (self, id) async {},
      ),
    ),
    ScreenState(
      '이월 시트: 후보 하나',
      overrides: _overrides(candidates: _oneCandidate, launch: _carryover()),
    ),
    ScreenState(
      '이월 시트: 두 묶음 (앞으로 있을 활동과 참여하지 못한 활동)',
      overrides: _overrides(candidates: _manyCandidates, launch: _carryover()),
    ),
    ScreenState(
      '이월 시트: 앞으로 있을 활동만 (다른 묶음 제목은 숨김)',
      overrides: _overrides(candidates: _futureOnly, launch: _carryover()),
    ),
    ScreenState(
      '이월 시트: 회차 안 (활동 기간의 날짜 범위로 설명)',
      overrides: _overrides(
        candidates: _futureOnly,
        launch: _carryover(),
        period: _round,
      ),
    ),
    ScreenState('이월 시트: 후보 없음', overrides: _overrides(launch: _carryover())),
    ScreenState(
      '이월 시트: 회차 안에서 후보 없음',
      overrides: _overrides(launch: _carryover(), period: _round),
    ),
    ScreenState(
      '이월 시트: 활동 기간이 바뀌어 거절됨 (이유 안내)',
      overrides: _overrides(
        candidates: _futureOnly,
        launch: _carryover(
          preset: const CarryoverSheetPreset(error: carryoverPeriodChanged),
        ),
        period: _round,
      ),
    ),
    ScreenState(
      '이월 시트: 불러오기 실패 (다시 시도)',
      overrides: _overrides(candidatesFailed: true, launch: _carryover()),
    ),
    ScreenState(
      '이월 시트: 후보 선택됨 (이월하기가 눌러짐)',
      overrides: _overrides(
        candidates: _manyCandidates,
        launch: _carryover(
          preset: const CarryoverSheetPreset(selected: '2026-11-19'),
        ),
      ),
    ),
    ScreenState(
      '이월 시트: 예정 날짜를 고름 (미리 쓰는 날이라는 안내)',
      overrides: _overrides(
        candidates: _plannedCandidates,
        launch: _carryover(
          preset: const CarryoverSheetPreset(selected: '2026-12-10'),
        ),
        period: _round,
      ),
    ),
    ScreenState(
      '이월 시트: 예정 날짜 확정 실패 (안내 둘이 함께 보임)',
      overrides: _overrides(
        candidates: _plannedCandidates,
        launch: _carryover(
          preset: const CarryoverSheetPreset(
            selected: '2026-12-10',
            error: '이월할 수 없는 날짜예요. 다시 골라 주세요.',
          ),
        ),
        period: _round,
      ),
    ),
    ScreenState(
      '이월 시트: 확정 중 (버튼과 선택 줄 잠김)',
      overrides: _overrides(
        candidates: _manyCandidates,
        launch: _carryover(
          preset: const CarryoverSheetPreset(
            selected: '2026-11-19',
            submitting: true,
          ),
        ),
      ),
    ),
    ScreenState(
      '이월 시트: 확정 실패 (시트 안에 안내)',
      overrides: _overrides(
        candidates: _manyCandidates,
        launch: _carryover(
          preset: const CarryoverSheetPreset(
            selected: '2026-11-19',
            error: '이월할 수 없는 날짜예요. 다시 골라 주세요.',
          ),
        ),
      ),
    ),
    ScreenState(
      '이월 시트: 후보가 많음 (큰 글자와 좁은 폭은 조건 바꾸기로)',
      overrides: _overrides(
        candidates: _longList,
        launch: _carryover(
          preset: const CarryoverSheetPreset(selected: '2026-11-19'),
        ),
      ),
    ),
    ScreenState(
      '이동 방법 시트: 선택 전',
      overrides: _overrides(activities: [_responded()], launch: _travel()),
    ),
    ScreenState(
      '이동 방법 시트: 이미 정함 (같이 가요)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        launch: _travel(),
      ),
    ),
    ScreenState(
      '이동 방법 시트: 요청 중 (눌린 버튼에 처리 중 표시)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        launch: _travel(preset: const TravelSheetPreset(pending: 'ALONE')),
      ),
    ),
    ScreenState(
      '이동 방법 시트: 실패 (시트 안에 안내)',
      overrides: _overrides(
        activities: [_responded()],
        launch: _travel(
          preset: const TravelSheetPreset(error: '먼저 참여를 응답해 주세요.'),
        ),
      ),
    ),
    ScreenState(
      '호차: 배정 대기 (시계 아이콘)',
      overrides: _overrides(activities: [_responded(travel: 'TOGETHER')]),
    ),
    ScreenState(
      '호차: 배정됨 (여러 명, 택시비 정산 버튼)',
      hint: '"택시비 정산"은 아직 옛 화면으로 이어져요 (S3c에서 새로 만들어요)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        groups: [
          _group(2, ['테스트', '김하늘', '박바다', '이구름']),
        ],
      ),
    ),
    ScreenState(
      '호차: 배정됨 (구성원 1명)',
      overrides: _overrides(
        activities: [_responded(travel: 'ALONE')],
        groups: [
          _group(1, ['테스트']),
        ],
      ),
    ),
    ScreenState(
      '호차: 배정됨 (긴 이름은 잘리지 않고 줄바꿈)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        groups: [
          _group(12, ['아주아주긴이름을가진부원입니다정말로길어요', '또다른아주긴이름의부원입니다정말로길어요', '김']),
        ],
      ),
    ),
    ScreenState(
      '호차: 이름이 같은 사람 (구분 이름이 붙음)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        groups: [
          TransportGroupInfo(
            groupId: 3,
            groupNumber: 3,
            members: [
              TransportMemberInfo(userId: 1, name: '테스트'),
              TransportMemberInfo(userId: 5, name: '김민준', distinctName: '키 큰'),
              TransportMemberInfo(
                userId: 6,
                name: '남궁민수아르테미스',
                distinctName: '가나다라마바사아자차',
              ),
            ],
          ),
        ],
      ),
    ),
    ScreenState(
      '호차: 불러오는 중',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        transportLoading: true,
      ),
    ),
    ScreenState(
      '호차: 불러오기 실패 (다시 시도)',
      overrides: _overrides(
        activities: [_responded(travel: 'TOGETHER')],
        transportError: '그룹 정보를 불러오지 못했습니다.',
      ),
    ),
    ScreenState(
      '직접 눌러 보기 (가짜 서버: 이월과 이동 방법)',
      hint:
          '이월을 눌러 후보를 고르고 이월하기를 눌러 보세요. 이어서 이동 방법 시트가 떠요. 이월할 날짜 7은 가짜 서버가 늘 실패시켜요',
      overrides: _overrides(
        candidates: _manyCandidates,
        tweak: (n) => n
          ..onParticipate = (self, id, type, target) async {
            await Future<void>.delayed(const Duration(milliseconds: 700));
            if (target == 7) {
              return const ActivityFailure(
                code: 'INVALID_CARRYOVER_TARGET',
                message: '이월할 수 없는 날짜예요. 다시 골라 주세요.',
              );
            }
            self.setActivities([_responded(response: type)]);
            return null;
          }
          ..onTravel = (self, id, value) async {
            await Future<void>.delayed(const Duration(milliseconds: 500));
            self.setActivities([
              _responded(response: 'CARRYOVER', travel: value),
            ]);
            return null;
          },
      ),
    ),
  ],
);
