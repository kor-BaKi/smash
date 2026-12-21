import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/tokens.dart';
import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/availability/availability_messages.dart';
import '../../features/availability/availability_page.dart';
import '../../features/availability/availability_provider.dart';
import '../../features/availability/availability_remote.dart';
import '../../features/home/page/home_need_group_notice.dart';
import '../../features/home/provider/auth_provider.dart';
import 'fake_auth.dart';
import 'fake_availability.dart';
import 'screen_entry.dart';

final UserInfo _member = UserInfo(
  id: 1,
  name: '테스트',
  role: 'MEMBER',
  studentNo: '3',
);
final UserInfo _admin = UserInfo(
  id: 2,
  name: '임원',
  role: 'ADMIN',
  studentNo: '1',
);

final _preset = Provider<AvailabilityPreset?>((ref) => null);

AvailabilityFormState _ready({
  Set<int> server = const {},
  Set<int>? selected,
  Set<int> skip = const {},
  bool submitting = false,
  AvailabilityErrorKind? error,
  bool assigned = false,
}) => AvailabilityFormState(
  phase: FormPhase.ready,
  groups: availabilityGroups(skip: skip),
  serverIds: server,
  selected: selected ?? server,
  submitting: submitting,
  error: error,
  assigned: assigned,
);

List<Override> _o({
  AvailabilityFormState initial = const AvailabilityFormState(),
  FakeAvailabilityRemote? remote,
  UserInfo? user,
  AvailabilityPreset? preset,
}) {
  final r = remote ?? FakeAvailabilityRemote();
  return [
    authProvider.overrideWith(
      (ref) => FakeAuthNotifier(initial: AuthState(user: user ?? _member)),
    ),
    availabilityRemoteProvider.overrideWithValue(r),
    availabilityFormProvider.overrideWith(
      (ref) => PresetAvailabilityFormNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(
      preset ?? const AvailabilityPreset(skipEntryRefresh: true),
    ),
  ];
}

final availabilityScreenEntry = ScreenEntry(
  name: '가능 요일 제출 (S10-3)',
  description:
      '월~금 × 1-3시/3-5시 격자에서 참여할 수 있는 조를 모두 고른다 (만들어진 조만). 1개 이상 골라야 제출하고, 처음이면 "제출하기", 이미 냈으면 "저장하기"(서버 값과 같으면 꺼짐). 조가 이미 정해졌으면 선택판 대신 안내가 보인다. 오류는 코드별 문구를 토스트와 화면 안에 함께 보인다. 실기기에서는 제출을 누르지 말고 갤러리의 장면으로 확인한다',
  path: '/availability',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          AvailabilityPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('불러오는 중', overrides: _o()),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        initial: const AvailabilityFormState(phase: FormPhase.failed),
      ),
    ),
    ScreenState(
      '조가 하나도 없음',
      overrides: _o(
        initial: const AvailabilityFormState(phase: FormPhase.ready),
      ),
    ),
    ScreenState('처음 (아무것도 안 고름, 제출 단추 꺼짐)', overrides: _o(initial: _ready())),
    ScreenState(
      '3개 선택 (제출하기)',
      overrides: _o(initial: _ready(selected: {1, 4, 7})),
    ),
    ScreenState(
      '일부 조가 만들어지지 않음 (월 3-5시, 수 1-3시, 금 3-5시)',
      overrides: _o(
        initial: _ready(skip: {2, 5, 10}, selected: {1, 3}),
      ),
    ),
    ScreenState(
      '이미 낸 적 있음 (저장하기, 변경 없어서 꺼짐)',
      overrides: _o(initial: _ready(server: {1, 3, 6})),
    ),
    ScreenState(
      '이미 낸 적 있음 + 선택을 바꿈 (저장하기)',
      overrides: _o(
        initial: _ready(server: {1, 3, 6}, selected: {1, 3, 6, 8}),
      ),
    ),
    ScreenState(
      '제출 중',
      overrides: _o(
        initial: _ready(selected: {1, 4}, submitting: true),
        remote: FakeAvailabilityRemote(hangSubmit: true),
      ),
    ),
    ScreenState(
      '이미 조가 정해졌어요 (조가 있는 부원)',
      overrides: _o(
        initial: _ready(),
        user: UserInfo(
          id: 1,
          name: '테스트',
          role: 'MEMBER',
          studentNo: '3',
          groupId: 2,
        ),
      ),
    ),
    ScreenState(
      '오류: 409 이미 조가 정해짐',
      overrides: _o(
        initial: _ready(
          selected: {1, 4},
          error: AvailabilityErrorKind.alreadyAssigned,
          assigned: true,
        ),
      ),
    ),
    ScreenState(
      '오류: 403 활동 중이 아닌 계정',
      overrides: _o(
        initial: _ready(
          selected: {1, 4},
          error: AvailabilityErrorKind.notActive,
        ),
        preset: const AvailabilityPreset(
          skipEntryRefresh: true,
          snack: AvailabilityMessages.notActive,
        ),
      ),
    ),
    ScreenState(
      '오류: 404 조를 찾을 수 없음',
      overrides: _o(
        initial: _ready(
          selected: {1, 4},
          error: AvailabilityErrorKind.notFound,
        ),
      ),
    ),
    ScreenState(
      '오류: 서버 오류',
      overrides: _o(
        initial: _ready(selected: {1, 4}, error: AvailabilityErrorKind.failed),
      ),
    ),
    ScreenState(
      '오류: 제출됐는지 확인하지 못함 (네트워크)',
      overrides: _o(
        initial: _ready(
          selected: {1, 4},
          error: AvailabilityErrorKind.unknownOutcome,
        ),
      ),
    ),
    ScreenState(
      '임원도 같은 화면 (3개 선택)',
      overrides: _o(
        initial: _ready(selected: {1, 4, 7}),
        user: _admin,
      ),
    ),
  ],
);

// ------------------------------------------------------------------ 홈 안내 카드

List<Override> _card(AvailabilitySummary summary, {UserInfo? user}) {
  final r = FakeAvailabilityRemote();
  return [
    authProvider.overrideWith(
      (ref) => FakeAuthNotifier(initial: AuthState(user: user ?? _member)),
    ),
    availabilityRemoteProvider.overrideWithValue(r),
    availabilitySummaryProvider.overrideWith(
      (ref) => PresetAvailabilitySummaryNotifier(remote: r, initial: summary),
    ),
  ];
}

final needGroupNoticeScreenEntry = ScreenEntry(
  name: '홈 안내 카드: 조가 없을 때 (S10-3)',
  description:
      '조가 아직 없는 부원과 임원에게 홈 맨 위에 보이는 카드. 가능 요일을 냈는지에 따라 확인 중, 안 냄, 냄, 확인 실패 네 가지이다. 임원도 같은 카드로 낸다. 확인 실패에서도 안 냈다고 단정하지 않고 "냈는지 확인하지 못했어요."와 다시 시도를 보인다',
  path: '/home/need-group',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Theme(
      data: SmashTheme.light(),
      child: SmashScaffold(
        appBar: SmashAppBar(title: '홈'),
        body: ListView(
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: const [NeedGroupNotice()],
        ),
      ),
    ),
  ),
  states: [
    ScreenState('확인 중', overrides: _card(const AvailabilitySummary())),
    ScreenState(
      '안 냄 (부원)',
      overrides: _card(
        const AvailabilitySummary(phase: SummaryPhase.ready, count: 0),
      ),
    ),
    ScreenState(
      '냄 (부원, 3개 조)',
      overrides: _card(
        const AvailabilitySummary(phase: SummaryPhase.ready, count: 3),
      ),
    ),
    ScreenState(
      '확인 실패 (부원)',
      overrides: _card(const AvailabilitySummary(phase: SummaryPhase.failed)),
    ),
    ScreenState(
      '안 냄 (임원)',
      overrides: _card(
        const AvailabilitySummary(phase: SummaryPhase.ready, count: 0),
        user: _admin,
      ),
    ),
    ScreenState(
      '냄 (임원, 5개 조)',
      overrides: _card(
        const AvailabilitySummary(phase: SummaryPhase.ready, count: 5),
        user: _admin,
      ),
    ),
  ],
);
