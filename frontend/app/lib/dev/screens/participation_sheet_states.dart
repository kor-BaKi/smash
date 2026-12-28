import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/activity_detail_model.dart';
import '../../features/home/model/member_register_model.dart';
import '../../features/home/page/participation_sheet.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/participation_sheet_provider.dart';
import 'fake_auth.dart';
import 'fake_participation_sheet.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

/// 갤러리의 나: 임원은 id 2, 부원은 id 1 (참여자 목록에 "나"로 들어 있다)
final UserInfo _admin = galleryAdminWithGroup;
final UserInfo _member = galleryMemberWithGroup;

ParticipantInfo _p(int id, String name, [String? travel]) =>
    ParticipantInfo(userId: id, name: name, travelType: travel);

const _title = '12월 10일 목 1-3시';

ActivityDetail _detail({
  List<ParticipantInfo> regular = const [],
  List<ParticipantInfo> carryover = const [],
  List<ParticipantInfo> otherGroup = const [],
  List<ParticipantInfo> freeAttend = const [],
  List<ParticipantInfo> absent = const [],
  String date = '2026-12-10',
}) => ActivityDetail(
  activityId: 1,
  activityDate: date,
  groupLabel: '목 1-3시',
  activityType: 'REGULAR',
  isCancelled: false,
  summary: ActivitySummary(
    regular: regular.length,
    carryover: carryover.length,
    otherGroup: otherGroup.length,
    freeAttend: freeAttend.length,
    absent: absent.length,
  ),
  participants: ActivityParticipants(
    regular: regular,
    carryover: carryover,
    otherGroup: otherGroup,
    freeAttend: freeAttend,
    absent: absent,
  ),
);

/// 기본 응답: 참여 5(임원 id 2와 부원 id 1이 들어 있음), 이월 2, 타조참 1, 자유참석 1, 불참 3. 일부러 가나다 순이 아닌 순서로 둔다 (앱이 정렬한다)
final _base = _detail(
  regular: [
    _p(2, '임원', 'TOGETHER'),
    _p(5, '이구름'),
    _p(3, '김하늘', 'TOGETHER'),
    _p(1, '테스트', 'TOGETHER'),
    _p(4, '박바다', 'ALONE'),
  ],
  carryover: [_p(8, '한솔', 'TOGETHER'), _p(9, '오가람', 'TOGETHER')],
  otherGroup: [_p(10, '윤서진', 'ALONE')],
  freeAttend: [_p(7, '정다온', 'ALONE')],
  absent: [_p(13, '신지안'), _p(11, '강하준'), _p(12, '조은우')],
);

RegisteredMember _m(int id, String name, [String status = 'ACTIVE']) =>
    RegisteredMember(
      id: id,
      name: name,
      studentNo: '2026${id.toString().padLeft(4, '0')}',
      status: status,
    );

/// 조 전체: 응답한 조원 + 응답하지 않은 4명(배도윤, 남서연, 문지후, 류하린) + 승인 대기 1명(걸러짐)
final List<RegisteredMember> _members = [
  for (final p in [
    ..._base.participants.regular,
    ..._base.participants.carryover,
    ..._base.participants.otherGroup,
    ..._base.participants.freeAttend,
    ..._base.participants.absent,
  ])
    _m(p.userId, p.name),
  _m(20, '배도윤'),
  _m(21, '남서연'),
  _m(22, '문지후'),
  _m(23, '류하린'),
  _m(24, '대기중', 'PENDING'),
];

ParticipationSheetState _ready(
  ActivityDetail detail, {
  List<RegisteredMember>? members,
  SheetSideStatus membersStatus = SheetSideStatus.ready,
  bool? hasTransport,
  SheetSideStatus transportStatus = SheetSideStatus.ready,
}) => ParticipationSheetState(
  phase: SheetPhase.ready,
  detail: detail,
  members: members ?? _members,
  membersStatus: membersStatus,
  hasTransport: hasTransport,
  transportStatus: transportStatus,
);

class _Args {
  const _Args({required this.isAdmin, this.preset});

  final bool isAdmin;
  final ParticipationSheetPreset? preset;
}

final _argsProvider = Provider<_Args>((ref) => const _Args(isAdmin: true));

/// 화면이 뜬 첫 프레임에 시트를 연다 (갤러리 상태가 시트 모습을 보이려는 것이다)
class _Opener extends ConsumerStatefulWidget {
  const _Opener();

  @override
  ConsumerState<_Opener> createState() => _OpenerState();
}

class _OpenerState extends ConsumerState<_Opener> {
  @override
  void initState() {
    super.initState();
    final args = ref.read(_argsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showParticipationSheet(
        context,
        activityId: 1,
        groupId: 1,
        title: _title,
        isAdmin: args.isAdmin,
        preset: args.preset,
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('홈')));
}

List<Override> _overrides(
  ParticipationSheetState state, {
  bool isAdmin = true,
  SheetFilter? filter,
}) => [
  authProvider.overrideWith(
    (ref) =>
        FakeAuthNotifier(initial: AuthState(user: isAdmin ? _admin : _member)),
  ),
  participationSheetProvider.overrideWith(
    (ref, key) => FakeParticipationSheetNotifier(key, initial: state),
  ),
  _argsProvider.overrideWithValue(
    _Args(
      isAdmin: isAdmin,
      preset: filter == null ? null : ParticipationSheetPreset(filter: filter),
    ),
  ),
];

final participationSheetScreenEntry = ScreenEntry(
  name: '참여 현황 시트 (S8-1b)',
  description:
      '홈 활동 카드의 "참여 현황 보기"가 여는 바텀시트. 응답 종류(참여, 이월, 타조참, 자유참석, 불참, 임원에게는 미응답)가 인원 수와 함께 칩으로 보이고, 고르면 이름이 나온다. 불참 이름은 부원에게도 보인다. 미응답과 호차 배정 단추는 임원에게만 보인다',
  path: '/participation-sheet',
  builder: (_) => Theme(data: AppTheme.dark(), child: const _Opener()),
  states: [
    ScreenState(
      '임원 기본 (칸 세 개, 함께 이동, 혼자 이동, 이동 방법 미선택, 불참 묶음)',
      overrides: _overrides(_ready(_base, hasTransport: false)),
    ),
    ScreenState(
      '임원: 미응답 칸을 누름 (4명, 승인 대기는 빠짐)',
      overrides: _overrides(
        _ready(_base, hasTransport: false),
        filter: SheetFilter.noResponse,
      ),
    ),
    ScreenState(
      '임원: 불참 칸을 눌러 불참만 걸러 봄',
      overrides: _overrides(
        _ready(_base, hasTransport: false),
        filter: SheetFilter.absent,
      ),
    ),
    ScreenState(
      '임원: 참여 칸을 눌러 참여만 걸러 봄',
      overrides: _overrides(
        _ready(_base, hasTransport: false),
        filter: SheetFilter.participating,
      ),
    ),
    ScreenState(
      '부원 시점 (칸 두 개, 불참 묶음이 맨 밑, 미응답과 호차 단추 없음)',
      overrides: _overrides(_ready(_base), isAdmin: false),
    ),
    ScreenState(
      '임원: 미응답 계산 실패 (그 목록만 안내)',
      overrides: _overrides(
        _ready(
          _base,
          members: const [],
          membersStatus: SheetSideStatus.failed,
          hasTransport: false,
        ),
        filter: SheetFilter.noResponse,
      ),
    ),
    ScreenState(
      '응답 없음 (아직 아무도 응답하지 않음)',
      overrides: _overrides(
        _ready(
          _detail(),
          members: [for (var i = 1; i <= 3; i++) _m(i, '부원$i')],
        ),
        isAdmin: false,
      ),
    ),
    ScreenState(
      '16명 이상 긴 목록 (묶음 구분, 묶음 안 가나다 순, 불참이 맨 밑)',
      overrides: _overrides(
        _ready(
          _detail(
            regular: [
              _p(2, '임원', 'TOGETHER'),
              for (var i = 3; i <= 14; i++)
                _p(
                  i,
                  '부원${i.toString().padLeft(2, '0')}',
                  i.isEven ? 'TOGETHER' : 'ALONE',
                ),
            ],
            carryover: [_p(30, '가람', 'TOGETHER'), _p(31, '나리', 'TOGETHER')],
            otherGroup: [_p(32, '다온', 'ALONE')],
            freeAttend: [_p(33, '라온', 'TOGETHER')],
            absent: [_p(40, '하준'), _p(41, '고은'), _p(42, '서연')],
          ),
          hasTransport: true,
        ),
      ),
    ),
    ScreenState(
      '긴 이름',
      overrides: _overrides(
        _ready(
          _detail(
            regular: [
              _p(2, '임원', 'TOGETHER'),
              _p(3, '남궁민수아르테미스', 'TOGETHER'),
              _p(4, '독고탁구공이굴러가는소리처럼긴이름', 'ALONE'),
            ],
          ),
          hasTransport: false,
        ),
      ),
    ),
    ScreenState(
      '호차 배정이 있음 ("호차 배정 보기·수정")',
      overrides: _overrides(_ready(_base, hasTransport: true)),
    ),
    ScreenState(
      '호차 배정이 없음 ("호차 배정하기")',
      overrides: _overrides(_ready(_base, hasTransport: false)),
    ),
    ScreenState(
      '호차 정보를 못 받음 (기본 문구 "호차 배정")',
      overrides: _overrides(
        _ready(_base, transportStatus: SheetSideStatus.failed),
      ),
    ),
    ScreenState(
      '지난 활동 (서버 값 그대로)',
      overrides: _overrides(
        _ready(
          _detail(
            date: '2026-11-19',
            regular: [_p(3, '김하늘', 'TOGETHER'), _p(4, '박바다', 'ALONE')],
            absent: [_p(11, '강하준')],
          ),
          hasTransport: true,
        ),
      ),
    ),
    ScreenState(
      '불러오는 중',
      overrides: _overrides(const ParticipationSheetState()),
    ),
    ScreenState(
      '오류: 불러오지 못함',
      overrides: _overrides(
        ParticipationSheetState(
          phase: SheetPhase.failed,
          loadError: Exception('연결 실패'),
        ),
      ),
    ),
    ScreenState(
      '오류: 활동을 찾을 수 없음 (404)',
      overrides: _overrides(
        const ParticipationSheetState(phase: SheetPhase.gone),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 참여한 사람',
      overrides: _overrides(
        _ready(
          _detail(
            regular: [
              ParticipantInfo(
                userId: 30,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
                travelType: 'TOGETHER',
              ),
            ],
          ),
          hasTransport: false,
        ),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 미응답',
      overrides: _overrides(
        _ready(
          _detail(regular: [_p(2, '임원', 'TOGETHER')]),
          members: [
            RegisteredMember(
              id: 30,
              name: galleryLongName,
              distinctName: galleryLongDistinct,
              studentNo: '20260030',
              status: 'ACTIVE',
            ),
          ],
          hasTransport: false,
        ),
        filter: SheetFilter.noResponse,
      ),
    ),
    ScreenState(
      '직접 눌러 보기 (임원, 칸을 눌러 걸러 보기)',
      overrides: _overrides(_ready(_base, hasTransport: false)),
    ),
  ],
);
