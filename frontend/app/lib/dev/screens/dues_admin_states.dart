import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/dues_admin/dues_accounts_page.dart';
import '../../features/dues_admin/dues_admin_messages.dart';
import '../../features/dues_admin/dues_admin_models.dart';
import '../../features/dues_admin/dues_admin_page.dart';
import '../../features/dues_admin/dues_admin_remote.dart';
import '../../features/dues_admin/dues_round_form_page.dart';
import '../../features/dues_admin/dues_round_page.dart';
import '../../features/free_period_admin/free_period_models.dart';
import '../../features/free_period_admin/free_period_remote.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/semester_admin/semester_admin_models.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import 'fake_auth.dart';
import 'fake_dues_admin.dart';
import 'fake_free_period.dart';
import 'fake_semester_admin.dart';
import 'screen_entry.dart';

/// 한 장면에서 보일 화면 (갤러리에서만 쓴다)
final _scene = Provider<Widget>((ref) => const DuesAdminPage());

List<Override> _o({
  FakeDuesAdminRemote? remote,
  Widget? scene,
  List<AdminSemester>? semesters,
}) => [
  duesAdminRemoteProvider.overrideWithValue(remote ?? FakeDuesAdminRemote()),
  semesterAdminRemoteProvider.overrideWithValue(
    FakeSemesterAdminRemote(semesters: semesters),
  ),
  freePeriodRemoteProvider.overrideWithValue(FakeFreePeriodRemote()),
  authProvider.overrideWith(
    (ref) =>
        FakeAuthNotifier(initial: AuthState(user: FakeAuthNotifier.fakeAdmin)),
  ),
  if (scene != null) _scene.overrideWithValue(scene),
];

Widget _build(BuildContext _) => Theme(
  data: AppTheme.dark(),
  child: Consumer(builder: (context, ref, _) => ref.watch(_scene)),
);

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

final duesAdminScreenEntry = ScreenEntry(
  name: '회비 관리 (S13-B1)',
  description:
      '회차를 진행 중, 예정, 지난 회차로 나눠 본다 (오늘은 서버의 오늘). 회차를 누르면 상세가 열리고, 아래 단추로 회차를 만든다. 계좌가 없는 조가 있으면 위에 알린다. 갤러리는 서버에 쓰지 않는다',
  path: '/admin/dues',
  builder: _build,
  states: [
    ScreenState(
      '불러오는 중',
      overrides: _o(remote: FakeDuesAdminRemote(hangFetch: true)),
    ),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        remote: FakeDuesAdminRemote(fetchErrors: const [FormatException()]),
      ),
    ),
    ScreenState(
      '비어 있음',
      overrides: _o(remote: FakeDuesAdminRemote(rounds: const [])),
    ),
    ScreenState('진행 중 + 예정 + 지난 회차', overrides: _o()),
    ScreenState(
      '계좌가 없는 조 3개',
      overrides: _o(
        remote: FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 7)),
      ),
    ),
  ],
);

final duesRoundScreenEntry = ScreenEntry(
  name: '회차 보기 (S13-B1)',
  description:
      '회차의 기간, 납부 기한, 요일별 금액과 횟수, 전체 예상 회비를 본다. 시작 전 회차만 지울 수 있고, 삭제는 확인 시트를 거친다. 조별 납부 현황은 S13-B2에서 구역으로 더한다',
  path: '/admin/dues/round',
  builder: _build,
  states: [
    ScreenState(
      '불러오는 중',
      overrides: _o(
        remote: FakeDuesAdminRemote(hangFetch: true),
        scene: const DuesRoundPage(roundId: 3),
      ),
    ),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        remote: FakeDuesAdminRemote(detailErrors: const [FormatException()]),
        scene: const DuesRoundPage(roundId: 3),
      ),
    ),
    ScreenState(
      '예정 회차 (수정과 삭제)',
      overrides: _o(scene: const DuesRoundPage(roundId: 3)),
    ),
    ScreenState(
      '진행 중 회차 (삭제 없음)',
      overrides: _o(scene: const DuesRoundPage(roundId: 2)),
    ),
    ScreenState(
      '지난 회차, 조에 부원 없음',
      overrides: _o(
        remote: FakeDuesAdminRemote(members: 0),
        scene: const DuesRoundPage(roundId: 1),
      ),
    ),
    ScreenState(
      '삭제 확인 시트',
      overrides: _o(scene: const DuesRoundPage(roundId: 3, openDelete: true)),
    ),
    ScreenState(
      '삭제 확인 시트: 송금했다고 표시한 부원이 있음',
      overrides: _o(
        remote: FakeDuesAdminRemote(checked: 12),
        scene: const DuesRoundPage(roundId: 3, openDelete: true),
      ),
    ),
  ],
);

DuesRoundFormPage _form(DuesFormPreset preset, {DuesRound? original}) =>
    DuesRoundFormPage(today: fakeDuesToday, original: original, preset: preset);

DuesFormPreset _april({
  int step = 0,
  DateTime? start,
  Map<DuesDay, int> overrides = const {},
  bool cleared = false,
  bool openConfirm = false,
  DuesErrorKind? confirmError,
  DuesDay? openAmount,
  bool expand = false,
}) => DuesFormPreset(
  step: step,
  start: start ?? _d(2027, 4, 1),
  end: _d(2027, 4, 30),
  due: _d(2027, 4, 9),
  overrides: overrides,
  cleared: cleared,
  openConfirm: openConfirm,
  confirmError: confirmError,
  openAmount: openAmount,
  expand: expand,
);

final duesRoundFormScreenEntry = ScreenEntry(
  name: '회차 만들기와 수정 (S13-B1)',
  description:
      '기간 → 자유활동 확인 → 금액의 3단계다. 횟수와 계산 금액은 서버의 미리보기 값이다. 겹치거나 학기 밖이면 진행을 막고, 빠진 활동일은 알리기만 한다. 만들기는 부원에게 바로 알림이 가서 확인 시트에 적는다. 시작한 회차는 이름, 기한, 금액만 고친다',
  path: '/admin/dues/form',
  builder: _build,
  states: [
    ScreenState('1단계: 처음', overrides: _o(scene: _form(const DuesFormPreset()))),
    ScreenState(
      '1단계: 빈 칸 오류',
      overrides: _o(scene: _form(const DuesFormPreset(showErrors: true))),
    ),
    ScreenState('1단계: 다 채움', overrides: _o(scene: _form(_april()))),
    ScreenState(
      '1단계: 기간이 100일을 넘음',
      overrides: _o(
        scene: _form(
          DuesFormPreset(
            start: _d(2027, 3, 2),
            end: _d(2027, 6, 18),
            due: _d(2027, 3, 10),
          ),
        ),
      ),
    ),
    ScreenState(
      '1단계: 다른 회차와 겹침 (진행 막음)',
      overrides: _o(scene: _form(_april(start: _d(2027, 3, 29)))),
    ),
    ScreenState(
      '1단계: 빠진 활동일이 있음 (막지 않음)',
      overrides: _o(scene: _form(_april(start: _d(2027, 4, 6)))),
    ),
    ScreenState(
      '1단계: 기간이 학기 밖 (진행 막음)',
      overrides: _o(
        scene: _form(
          DuesFormPreset(
            start: _d(2027, 6, 1),
            end: _d(2027, 6, 30),
            due: _d(2027, 6, 10),
          ),
        ),
      ),
    ),
    ScreenState(
      '1단계: 등록된 학기 없음 (알리기만)',
      overrides: _o(
        remote: FakeDuesAdminRemote(semesters: const []),
        semesters: const [],
        scene: _form(_april()),
      ),
    ),
    ScreenState('2단계: 자유활동 있음', overrides: _o(scene: _form(_april(step: 1)))),
    ScreenState(
      '2단계: 자유활동 없음',
      overrides: _o(
        remote: FakeDuesAdminRemote(freePeriods: const <FreePeriod>[]),
        scene: _form(_april(step: 1)),
      ),
    ),
    ScreenState(
      '2단계: 활동일을 세는 중',
      overrides: _o(
        remote: FakeDuesAdminRemote(hangPreview: true),
        scene: _form(_april(step: 1)),
      ),
    ),
    ScreenState(
      '2단계: 활동일 계산 실패 (다시 시도)',
      overrides: _o(
        remote: FakeDuesAdminRemote(previewErrors: const [FormatException()]),
        scene: _form(_april(step: 1)),
      ),
    ),
    ScreenState('3단계: 금액', overrides: _o(scene: _form(_april(step: 2)))),
    ScreenState(
      '3단계: 날짜 펼침',
      overrides: _o(scene: _form(_april(step: 2, expand: true))),
    ),
    ScreenState(
      '3단계: 직접 고친 금액',
      overrides: _o(
        scene: _form(_april(step: 2, overrides: const {DuesDay.wed: 10000})),
      ),
    ),
    ScreenState(
      '3단계: 직접 고친 금액을 지웠다는 안내',
      overrides: _o(scene: _form(_april(step: 2, cleared: true))),
    ),
    ScreenState(
      '금액 고치기 시트',
      overrides: _o(scene: _form(_april(step: 2, openAmount: DuesDay.wed))),
    ),
    ScreenState(
      '만들기 확인 시트 (부원에게 알림)',
      overrides: _o(
        scene: _form(
          _april(
            step: 2,
            overrides: const {DuesDay.wed: 10000},
            openConfirm: true,
          ),
        ),
      ),
    ),
    ScreenState(
      '만들기 확인 시트: 만들어졌는지 모름',
      overrides: _o(
        scene: _form(
          _april(
            step: 2,
            openConfirm: true,
            confirmError: DuesErrorKind.unknownOutcome,
          ),
        ),
      ),
    ),
    ScreenState(
      '수정: 예정 회차 1단계',
      overrides: _o(
        scene: _form(const DuesFormPreset(), original: fakeDuesRounds()[0]),
      ),
    ),
    ScreenState(
      '수정: 진행 중 회차 (기간 잠금)',
      overrides: _o(
        scene: _form(
          const DuesFormPreset(overrides: {DuesDay.mon: 12000}),
          original: fakeDuesRounds()[1],
        ),
      ),
    ),
    ScreenState(
      '수정 확인 시트 (알림 없음)',
      overrides: _o(
        scene: _form(
          const DuesFormPreset(openConfirm: true),
          original: fakeDuesRounds()[1],
        ),
      ),
    ),
  ],
);

final duesAccountsScreenEntry = ScreenEntry(
  name: '조 계좌 (S13-B1)',
  description:
      '조 10개의 회비 계좌를 요일과 시간대 순서로 보고 등록한다. 내 조가 맨 위다. 은행은 목록에서 고르고, 저장 전에 은행, 계좌번호, 예금주를 한 번 더 보인다. 번호는 명백한 가짜 값이다',
  path: '/admin/dues/accounts',
  builder: _build,
  states: [
    ScreenState(
      '불러오는 중',
      overrides: _o(
        remote: FakeDuesAdminRemote(hangFetch: true),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        remote: FakeDuesAdminRemote(
          accountFetchErrors: const [FormatException()],
        ),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState(
      '조가 없음',
      overrides: _o(
        remote: FakeDuesAdminRemote(accounts: const []),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState(
      '하나도 등록하지 않음',
      overrides: _o(
        remote: FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 0)),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState(
      '일부만 등록',
      overrides: _o(
        remote: FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 4)),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState('모두 등록', overrides: _o(scene: const DuesAccountsPage())),
    ScreenState(
      '목록에 없는 은행',
      overrides: _o(
        remote: FakeDuesAdminRemote(
          accounts: fakeDuesAccounts(registered: 1, bank: '없는 은행'),
        ),
        scene: const DuesAccountsPage(),
      ),
    ),
    ScreenState(
      '편집 시트: 새로 등록',
      overrides: _o(
        remote: FakeDuesAdminRemote(accounts: fakeDuesAccounts(registered: 0)),
        scene: const DuesAccountsPage(
          preset: DuesAccountsPreset(openGroupId: 1),
        ),
      ),
    ),
    ScreenState(
      '편집 시트: 고치기',
      overrides: _o(
        scene: const DuesAccountsPage(
          preset: DuesAccountsPreset(openGroupId: 1),
        ),
      ),
    ),
    ScreenState(
      '편집 시트: 목록에 없는 은행 (다시 고르기)',
      overrides: _o(
        remote: FakeDuesAdminRemote(
          accounts: fakeDuesAccounts(registered: 1, bank: '없는 은행'),
        ),
        scene: const DuesAccountsPage(
          preset: DuesAccountsPreset(openGroupId: 1),
        ),
      ),
    ),
    ScreenState(
      '저장 전 확인',
      overrides: _o(
        scene: const DuesAccountsPage(
          preset: DuesAccountsPreset(
            openGroupId: 1,
            review: DuesAccountInput(
              bankName: fakeDuesBank,
              accountNumber: fakeDuesNumber,
              accountHolder: fakeDuesHolder,
            ),
          ),
        ),
      ),
    ),
    ScreenState(
      '저장 전 확인: 저장 실패',
      overrides: _o(
        scene: const DuesAccountsPage(
          preset: DuesAccountsPreset(
            openGroupId: 1,
            review: DuesAccountInput(
              bankName: fakeDuesBank,
              accountNumber: fakeDuesNumber,
              accountHolder: fakeDuesHolder,
            ),
            error: DuesErrorKind.failed,
          ),
        ),
      ),
    ),
  ],
);
