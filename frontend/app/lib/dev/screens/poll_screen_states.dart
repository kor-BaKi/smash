import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/poll_model.dart';
import '../../features/home/page/poll_create_page.dart';
import '../../features/home/page/poll_detail_page.dart';
import '../../features/home/page/poll_list_page.dart';
import '../../features/home/page/poll_result_sheet.dart';
import '../../features/home/page/poll_voters_sheet.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/poll_provider.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

/// 임원 (투표 만들기와 종료가 보인다). 조 배정 여부와 상관없다
UserInfo _admin() => galleryAdminWithGroup;
UserInfo _member() => galleryMemberWithGroup;

List<Override> _base(
  PollState poll, {
  UserInfo? user,
  List<Override> extra = const [],
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: user ?? _member())),
  ),
  pollProvider.overrideWith((ref) => FakePollNotifier(poll)),
  ...extra,
];

// ---------------------------------------------------------------- 공통 투표 값

const _longTitle = '다음 달 정기 모임의 장소와 시간을 함께 정해 봐요 모두 꼭 참여해 주세요';

PollInfo _open({
  int id = 1,
  int? voted,
  bool anonymous = false,
  String title = 'MT 날짜 정하기',
  String createdAt = '2026-12-01T10:00:00',
  String? closedAt = '2026-12-20T14:00:00',
  String? description,
  List<String> options = const ['토요일', '일요일'],
  List<int> counts = const [],
  List<List<String>> voters = const [],
}) => galleryPoll(
  id: id,
  title: title,
  voted: voted,
  anonymous: anonymous,
  createdAt: createdAt,
  closedAt: closedAt,
  description: description,
  options: options,
  voteCounts: counts,
  voters: voters,
);

PollInfo _expired({int id = 2, int? voted}) => galleryPoll(
  id: id,
  title: '회식 메뉴 정하기',
  voted: voted,
  createdAt: '2026-11-20T09:00:00',
  closedAt: '2026-11-25T18:00:00',
  options: const ['고기', '회', '치킨'],
  expired: true,
);

PollInfo _ended({int id = 3, int? voted}) => galleryPoll(
  id: id,
  title: '신입 환영회 시간',
  voted: voted,
  createdAt: '2026-11-18T09:00:00',
  closedAt: null,
  options: const ['금요일 저녁', '토요일 점심'],
  ended: true,
);

final _manyNames = <String>[
  for (final n in [
    '김하늘',
    '박바다',
    '이구름',
    '최나무',
    '정다솜',
    '한별',
    '송이',
    '윤서',
    '문채원',
    '강하람',
    '조은',
    '임도윤',
  ])
    n,
];

PollInfo _namedPoll({bool anonymous = false}) => galleryPoll(
  id: 1,
  title: '정기 모임 장소',
  voted: 0,
  anonymous: anonymous,
  closedAt: '2026-12-20T14:00:00',
  options: const ['학교 앞 체육관', '시청 근처 체육관', '아직 모르겠어요'],
  voteCounts: const [12, 4, 2],
  voters: anonymous
      ? const []
      : [
          _manyNames,
          const ['아주아주긴이름을가진부원입니다정말로길어요', '또다른아주긴이름의부원', '김'],
          const ['이름이 아주 아주 길어서 줄바꿈이 되는 부원', '하늘'],
        ],
);

PollInfo _anonymousBefore() =>
    _open(anonymous: true, title: '정기 모임 장소', counts: const [4, 2]);

// ---------------------------------------------------------------- 투표 목록

final pollListScreenEntry = ScreenEntry(
  name: '투표 목록 (S4)',
  description:
      '진행 중인 투표(투표하지 않은 것이 위에, "투표해 주세요" 표시)와 마감된 투표(마감과 종료 배지)를 구역으로 나눠 카드로 보인다. 빈 상태, 불러오는 중, 불러오기 실패, 긴 제목, 임원의 "투표 만들기"',
  path: '/polls',
  builder: (_) => Theme(data: AppTheme.dark(), child: const PollListPage()),
  states: [
    ScreenState(
      '진행 중인 투표만 (투표하지 않은 것이 위)',
      overrides: _base(
        PollState(
          polls: [
            _open(
              id: 1,
              voted: 0,
              title: '회식 장소',
              createdAt: '2026-12-03T10:00:00',
            ),
            _open(id: 2, title: 'MT 날짜 정하기', createdAt: '2026-12-01T10:00:00'),
            _open(
              id: 3,
              title: '신입 환영회 시간',
              createdAt: '2026-12-02T10:00:00',
              closedAt: null,
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '마감된 투표만 (마감과 종료)',
      overrides: _base(PollState(polls: [_expired(), _ended(voted: 0)])),
    ),
    ScreenState(
      '진행 중과 마감이 섞임',
      overrides: _base(
        PollState(
          polls: [
            _open(id: 1, title: 'MT 날짜 정하기', createdAt: '2026-12-04T10:00:00'),
            _open(
              id: 4,
              voted: 1,
              title: '회식 장소',
              createdAt: '2026-12-03T10:00:00',
            ),
            _expired(),
            _ended(voted: 0),
          ],
        ),
      ),
    ),
    ScreenState(
      '임원 (투표 만들기 버튼)',
      overrides: _base(PollState(polls: [_open(), _expired()]), user: _admin()),
    ),
    ScreenState('투표가 하나도 없음 (부원)', overrides: _base(const PollState())),
    ScreenState(
      '투표가 하나도 없음 (임원)',
      overrides: _base(const PollState(), user: _admin()),
    ),
    ScreenState('불러오는 중', overrides: _base(const PollState(isLoading: true))),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _base(const PollState(errorMessage: '투표 목록을 불러오지 못했습니다.')),
    ),
    ScreenState(
      '긴 제목과 긴 설명',
      overrides: _base(
        PollState(
          polls: [
            _open(
              title: _longTitle,
              description:
                  '장소와 시간을 정하는 투표예요. 가능한 날짜를 모두 골라 주시면 가장 많은 쪽으로 정할게요. 꼭 참여해 주세요.',
            ),
          ],
        ),
      ),
    ),
  ],
);

// ---------------------------------------------------------------- 투표 상세

final _detailPresetProvider = Provider<PollDetailPreset?>((ref) => null);

final pollDetailScreenEntry = ScreenEntry(
  name: '투표 상세 (S4)',
  description:
      '진행 중(투표 전, 투표 후와 다시 투표 단추), 다시 고르는 상태, 바꾸는 중, 바꾸기 실패(지우지 못함, 지운 뒤 새 투표 실패, 바꾸는 중 마감), 마감, 종료, 기명, 익명, 선택지 많음, 긴 선택지 이름, 처리 중, 불러오기 실패, 임원의 투표 종료 확인',
  path: '/poll',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          PollDetailPage(pollId: 1, preset: ref.watch(_detailPresetProvider)),
    ),
  ),
  states: [
    for (final (label, poll, user) in <(String, PollInfo, UserInfo?)>[
      ('진행 중, 투표 전 (하나만 고를 수 있어요)', _open(), null),
      ('진행 중, 투표 후 (비율, 득표 수, 내 선택)', _open(voted: 0), null),
      ('마감 (마감 시각이 지남)', _expired(id: 1, voted: 0), null),
      ('마감, 투표하지 않음 (결과만)', _expired(id: 1), null),
      ('종료 (임원이 종료)', _ended(id: 1, voted: 1), null),
      (
        '기명 투표, 투표 전 (투표자 보기 단추가 있음)',
        _namedPoll().let(
          (p) => galleryPoll(
            id: 1,
            title: p.title,
            voted: null,
            options: const ['학교 앞 체육관', '시청 근처 체육관'],
            voters: const [
              ['김하늘', '박바다'],
              ['이구름'],
            ],
          ),
        ),
        null,
      ),
      ('기명인데 투표한 사람이 없음 (단추 대신 안내)', _open(), null),
      ('기명 투표, 투표 후 (투표자 보기 단추)', _namedPoll(), null),
      ('익명 투표, 투표 후 (투표자 보기 단추 없음)', _namedPoll(anonymous: true), null),
      (
        '선택지 많음',
        _open(
          options: [for (var i = 1; i <= 9; i++) '선택지 $i'],
          voted: 2,
          counts: const [1, 0, 4, 2, 0, 1, 3, 0, 1],
        ),
        null,
      ),
      (
        '긴 선택지 이름',
        _open(
          title: _longTitle,
          options: const [
            '학교 앞 체육관에서 오후 일곱 시에 모여서 같이 운동해요',
            '시청 근처 체육관에서 오후 여섯 시',
            '짧게',
          ],
        ),
        null,
      ),
      ('임원 (투표 종료 단추가 맨 아래)', _open(), _admin()),
      ('임원, 기명, 투표 후 (다시 투표, 투표자 보기, 종료)', _namedPoll(), _admin()),
      ('임원, 익명, 투표 전', _anonymousBefore(), _admin()),
      ('임원, 익명, 투표 후 (다시 투표, 종료)', _namedPoll(anonymous: true), _admin()),
      ('임원, 마감된 투표 (종료 단추 없음)', _expired(id: 1, voted: 0), _admin()),
      ('부원, 익명, 투표 전', _anonymousBefore(), null),
    ])
      ScreenState(
        label,
        overrides: _base(
          PollState(selectedPoll: poll, polls: [poll]),
          user: user,
        ),
      ),
    ScreenState(
      '처리 중 (고른 선택지에 진행 표시)',
      overrides: _base(
        PollState(selectedPoll: _open(), polls: [_open()]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(pendingOptionId: 10),
          ),
        ],
      ),
    ),
    ScreenState(
      '임원: 투표 종료 확인',
      overrides: _base(
        PollState(selectedPoll: _open(), polls: [_open()]),
        user: _admin(),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(openCloseConfirm: true),
          ),
        ],
      ),
    ),
    ScreenState(
      '다시 고르는 상태 (처음에는 내 선택지가 골라져 있고 바꾸기는 꺼짐)',
      overrides: _base(
        PollState(selectedPoll: _open(voted: 0), polls: [_open(voted: 0)]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(revoting: true),
          ),
        ],
      ),
    ),
    ScreenState(
      '다시 고르는 상태, 다른 선택지를 고름 (투표 바꾸기가 켜짐)',
      overrides: _base(
        PollState(selectedPoll: _open(voted: 0), polls: [_open(voted: 0)]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(revoting: true, choiceOptionId: 11),
          ),
        ],
      ),
    ),
    ScreenState(
      '바꾸는 중 (진행 표시, 모든 단추가 잠김)',
      overrides: _base(
        PollState(selectedPoll: _open(voted: 0), polls: [_open(voted: 0)]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(
              revoting: true,
              choiceOptionId: 11,
              changing: true,
            ),
          ),
        ],
      ),
    ),
    for (final (label, poll, user) in [
      ('임원, 기명', _namedPoll(), _admin()),
      ('임원, 익명', _namedPoll(anonymous: true), _admin()),
      ('부원, 기명', _namedPoll(), _member()),
      ('부원, 익명', _namedPoll(anonymous: true), _member()),
    ])
      ScreenState(
        '다시 고르는 상태: $label (종료 단추 없음)',
        overrides: _base(
          PollState(selectedPoll: poll, polls: [poll]),
          user: user,
          extra: [
            _detailPresetProvider.overrideWithValue(
              const PollDetailPreset(revoting: true, choiceOptionId: 11),
            ),
          ],
        ),
      ),
    ScreenState(
      '바꾸기 실패 1: 내 투표를 지우지 못함 (내 투표는 그대로)',
      overrides: _base(
        PollState(selectedPoll: _open(voted: 0), polls: [_open(voted: 0)]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(
              revoting: true,
              choiceOptionId: 11,
              deleteFailedNotice: true,
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '바꾸기 실패 2: 지운 뒤 새 투표가 실패 (투표하지 않은 상태, 다시 투표 안내)',
      overrides: _base(
        PollState(selectedPoll: _open(), polls: [_open()]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(lostVoteNotice: false),
          ),
        ],
      ),
    ),
    ScreenState(
      '바꾸기 실패 3: 바꾸는 중 마감됨 (투표하지 않은 상태로 결과만)',
      overrides: _base(
        PollState(selectedPoll: _expired(id: 1), polls: [_expired(id: 1)]),
        extra: [
          _detailPresetProvider.overrideWithValue(
            const PollDetailPreset(lostVoteNotice: true),
          ),
        ],
      ),
    ),
    ScreenState('불러오는 중', overrides: _base(const PollState(isLoading: true))),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _base(const PollState(errorMessage: '투표를 불러오지 못했습니다.')),
    ),
    ScreenState(
      '직접 눌러 보기 (가짜 서버)',
      hint:
          '선택지를 눌러 투표해 보세요 (가짜 서버가 득표 수를 바꿔요). 투표한 뒤에는 "다시 투표"로 다른 선택지를 골라 바꿀 수 있어요. 임원 화면에서는 투표 종료하기도 눌러 볼 수 있어요',
      overrides: _base(
        PollState(selectedPoll: _open(), polls: [_open()]),
        user: _admin(),
      ),
    ),
  ],
);

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

// ---------------------------------------------------------------- 투표 결과 시트

final _resultOpenProvider = Provider<bool>((ref) => true);

class _ResultOpener extends ConsumerStatefulWidget {
  const _ResultOpener();

  @override
  ConsumerState<_ResultOpener> createState() => _ResultOpenerState();
}

class _ResultOpenerState extends ConsumerState<_ResultOpener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(_resultOpenProvider)) {
        showPollResultSheet(context, pollId: 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) => SmashScaffold(
    appBar: const SmashAppBar(title: '홈'),
    body: const Center(child: SmashLabel('홈 투표 카드의 "결과 보기"가 시트를 열어요')),
  );
}

final pollResultScreenEntry = ScreenEntry(
  name: '투표 결과 시트 (S4)',
  description:
      '홈 투표 카드의 "결과 보기"가 여는 시트. 기명(투표자 보기 단추), 투표자 없음, 익명(단추 없음), 진행 중, 마감, 종료, 임원의 줄인 투표 종료 단추, 불러오는 중, 불러오기 실패',
  path: '/home',
  builder: (_) => Theme(data: AppTheme.dark(), child: const _ResultOpener()),
  states: [
    for (final (label, poll, user) in <(String, PollInfo, UserInfo?)>[
      ('기명 (투표자 보기 단추)', _namedPoll(), null),
      ('기명인데 투표한 사람이 없음 (단추 대신 안내)', _open(counts: const [0, 0]), null),
      ('익명 (투표자 보기 단추 없음)', _namedPoll(anonymous: true), null),
      ('진행 중, 투표 전 (결과는 보임)', _open(counts: const [3, 1]), null),
      ('마감', _expired(id: 1, voted: 0), null),
      ('종료', _ended(id: 1, voted: 1), null),
      ('임원 (줄인 투표 종료 단추)', _open(voted: 0), _admin()),
    ])
      ScreenState(
        label,
        overrides: _base(
          PollState(selectedPoll: poll, polls: [poll]),
          user: user,
        ),
      ),
    ScreenState('불러오는 중', overrides: _base(const PollState(isLoading: true))),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _base(const PollState(errorMessage: '투표를 불러오지 못했습니다.')),
    ),
  ],
);

// ---------------------------------------------------------------- 투표 만들기

final _createPresetProvider = Provider<PollCreatePreset?>((ref) => null);

final pollCreateScreenEntry = ScreenEntry(
  name: '투표 만들기 (S4)',
  description:
      '임원이 투표를 만드는 화면: 제목, 설명, 선택지(추가와 지우기), 익명 여부, 마감 시각, 알림. 빈 입력, 입력 중, 오류 문구, 선택지 많음, 마감 시각, 서버 실패. 키보드와 글자 크기는 조건 바꾸기로 본다',
  path: '/poll/create',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          PollCreatePage(preset: ref.watch(_createPresetProvider)),
    ),
  ),
  states: [
    ScreenState('빈 입력', overrides: _base(const PollState(), user: _admin())),
    ScreenState(
      '입력 중',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(
              title: 'MT 날짜 정하기',
              description: '가능한 날짜를 골라 주세요',
              options: ['12월 20일 토요일', '12월 21일 일요일'],
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '오류 문구 (제목과 선택지가 비어 있음)',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(submitOnOpen: true, options: ['하나만', '']),
          ),
        ],
      ),
    ),
    ScreenState(
      '선택지 많음 (지울 수 있음)',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            PollCreatePreset(
              title: '회식 메뉴 정하기',
              options: [for (var i = 1; i <= 8; i++) '메뉴 $i'],
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '마감 시각을 켬 (고른 시각 표시), 익명, 알림 끔',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            PollCreatePreset(
              title: '신입 환영회 시간',
              options: const ['금요일 저녁', '토요일 점심'],
              anonymous: true,
              hasDeadline: true,
              closedAt: DateTime(2026, 12, 20, 23, 59),
              sendNotification: false,
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '마감 시간 설정을 켰는데 시각이 비어 있음 (오류: 마감 시각을 골라 주세요)',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(
              title: 'MT 날짜 정하기',
              options: ['토요일', '일요일'],
              hasDeadline: true,
              submitOnOpen: true,
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '지난 시각을 골라 서버가 거절 (오류: 마감 시각은 지금보다 늦게 정해 주세요, 입력은 그대로)',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            PollCreatePreset(
              title: 'MT 날짜 정하기',
              description: '가능한 날짜를 골라 주세요',
              options: const ['토요일', '일요일'],
              anonymous: true,
              hasDeadline: true,
              closedAt: DateTime(2026, 12, 1, 10, 0),
              closeTimeRejected: true,
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '입력 중 나가려 하면 확인 (나갈까요? 작성 중인 내용이 사라져요)',
      overrides: _base(
        const PollState(),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(
              title: 'MT 날짜 정하기',
              description: '가능한 날짜를 골라 주세요',
              options: ['12월 20일 토요일', '12월 21일 일요일'],
              askLeaveOnOpen: true,
            ),
          ),
        ],
      ),
    ),
    ScreenState(
      '등록 중 (버튼에 처리 중 표시)',
      overrides: _base(
        const PollState(isSubmitting: true),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(title: 'MT 날짜 정하기', options: ['토요일', '일요일']),
          ),
        ],
      ),
    ),
    ScreenState(
      '서버 실패 (안내)',
      overrides: _base(
        const PollState(errorMessage: '투표 생성에 실패했습니다.'),
        user: _admin(),
        extra: [
          _createPresetProvider.overrideWithValue(
            const PollCreatePreset(title: 'MT 날짜 정하기', options: ['토요일', '일요일']),
          ),
        ],
      ),
    ),
  ],
);

// ---------------------------------------------------------------- 투표자 시트

final _votersPollProvider = Provider<PollInfo>((ref) => _namedPoll());
final _votersInitialProvider = Provider<int?>((ref) => null);

class _VotersOpener extends ConsumerStatefulWidget {
  const _VotersOpener();

  @override
  ConsumerState<_VotersOpener> createState() => _VotersOpenerState();
}

class _VotersOpenerState extends ConsumerState<_VotersOpener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showPollVotersSheet(
        context,
        poll: ref.read(_votersPollProvider),
        initialOptionId: ref.read(_votersInitialProvider),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SmashScaffold(
    appBar: SmashAppBar(title: '투표 상세'),
    body: Center(child: SmashLabel('"투표자 보기"가 시트를 열어요')),
  );
}

List<String> _hundred() => [
  for (var i = 1; i <= 100; i++) '부원 ${i.toString().padLeft(3, '0')}',
];

final pollVotersScreenEntry = ScreenEntry(
  name: '투표자 시트 (S4 수정)',
  description:
      '기명 투표의 "투표자 보기" 시트: 선택지 칩(이름과 인원), 선택한 선택지의 투표자 목록(지연 생성), 내가 투표한 선택지라는 표시, 구분 이름. 칩 선택, 투표자 100명, 투표자 없는 선택지, 긴 이름, 칩 스크롤, 내가 투표한 선택지로 시작',
  path: '/poll',
  builder: (_) => Theme(data: AppTheme.dark(), child: const _VotersOpener()),
  states: [
    for (final (label, poll, initial) in <(String, PollInfo, int?)>[
      (
        '칩 선택 (처음은 첫 선택지)',
        galleryPoll(
          id: 1,
          title: '정기 모임 장소',
          options: const ['학교 앞 체육관', '시청 근처 체육관', '아직 모르겠어요'],
          voteCounts: const [5, 2, 0],
          voters: const [
            ['김하늘', '박바다', '이구름', '최나무', '정다솜'],
            ['한별', '송이'],
            [],
          ],
        ),
        null,
      ),
      (
        '내가 투표한 선택지로 시작 (그 선택지라는 표시)',
        galleryPoll(
          id: 1,
          title: '정기 모임 장소',
          voted: 1,
          options: const ['학교 앞 체육관', '시청 근처 체육관', '아직 모르겠어요'],
          voteCounts: const [3, 3, 0],
          voters: const [
            ['김하늘', '박바다', '이구름'],
            ['한별', '테스트', '송이'],
            [],
          ],
        ),
        null,
      ),
      (
        '내 이름에 "나" (이름이 같은 다른 부원에게는 없음)',
        PollInfo(
          id: 1,
          title: '정기 모임 장소',
          isAnonymous: false,
          isClosed: false,
          isExpired: false,
          createdAt: '2026-12-01T10:00:00',
          myVotedOptionId: 10,
          options: [
            PollOptionResult.fromJson(const {
              'id': 10,
              'content': '학교 앞 체육관',
              'orderIndex': 0,
              'voteCount': 3,
              'voters': ['테스트', '테스트', galleryLongName],
              'voterDetails': [
                {'name': '테스트', 'distinctName': null, 'isMe': false},
                {'name': '테스트', 'distinctName': '키 큰', 'isMe': true},
                {
                  'name': galleryLongName,
                  'distinctName': galleryLongDistinct,
                  'isMe': false,
                },
              ],
            }),
          ],
        ),
        null,
      ),
      (
        '투표자 100명 (지연 생성 목록)',
        galleryPoll(
          id: 1,
          title: '전체 모임 참석',
          options: const ['참석', '불참'],
          voteCounts: const [100, 0],
          voters: [_hundred(), const []],
        ),
        null,
      ),
      (
        '투표자가 없는 선택지',
        galleryPoll(
          id: 1,
          title: '정기 모임 장소',
          options: const ['학교 앞 체육관', '시청 근처 체육관'],
          voteCounts: const [3, 0],
          voters: const [
            ['김하늘', '박바다', '이구름'],
            [],
          ],
        ),
        11,
      ),
      ('긴 이름', _namedPoll(), null),
      (
        '$galleryDistinctLabel: 투표자',
        PollInfo(
          id: 1,
          title: '정기 모임 장소',
          isAnonymous: false,
          isClosed: false,
          isExpired: false,
          createdAt: '2026-12-01T10:00:00',
          options: [
            PollOptionResult.fromJson(const {
              'id': 10,
              'content': '학교 앞 체육관',
              'orderIndex': 0,
              'voteCount': 1,
              'voters': [galleryLongName],
              'voterDetails': [
                {'name': galleryLongName, 'distinctName': galleryLongDistinct},
              ],
            }),
          ],
        ),
        null,
      ),
      (
        '선택지가 많아 칩이 가로로 스크롤됨 (내 선택지가 끝쪽)',
        galleryPoll(
          id: 1,
          title: '회식 메뉴 정하기',
          voted: 11,
          options: [for (var i = 1; i <= 12; i++) '메뉴 후보 $i번'],
          voteCounts: List.filled(12, 1),
          voters: [
            for (var i = 1; i <= 12; i++) ['사람 $i'],
          ],
        ),
        null,
      ),
    ])
      ScreenState(
        label,
        overrides: _base(
          PollState(selectedPoll: poll, polls: [poll]),
          extra: [
            _votersPollProvider.overrideWithValue(poll),
            _votersInitialProvider.overrideWithValue(initial),
          ],
        ),
      ),
  ],
);
