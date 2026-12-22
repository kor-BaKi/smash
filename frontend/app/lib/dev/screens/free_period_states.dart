import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/free_period_admin/free_period_messages.dart';
import '../../features/free_period_admin/free_period_models.dart';
import '../../features/free_period_admin/free_period_page.dart';
import '../../features/free_period_admin/free_period_provider.dart';
import '../../features/free_period_admin/free_period_remote.dart';
import 'fake_free_period.dart';
import 'screen_entry.dart';

final _preset = Provider<FreePeriodPreset?>((ref) => null);

FreePeriodState _ready([List<FreePeriod>? periods]) => FreePeriodState(
  phase: FreePeriodPhase.ready,
  periods: periods ?? fakeFreePeriods(),
  today: fakeFreePeriodToday,
);

List<Override> _o({
  FreePeriodState initial = const FreePeriodState(),
  FakeFreePeriodRemote? remote,
  FreePeriodPreset? preset,
}) {
  final r = remote ?? FakeFreePeriodRemote();
  return [
    freePeriodRemoteProvider.overrideWithValue(r),
    freePeriodAdminProvider.overrideWith(
      (ref) => PresetFreePeriodNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(preset),
  ];
}

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

final freePeriodScreenEntry = ScreenEntry(
  name: '자유활동 기간 설정 (S11a)',
  description:
      '자유활동으로 만들 날짜 범위를 "진행 중", "예정", "지난 기간"으로 나눠 본다 (오늘은 서버의 오늘). +로 추가하고, 진행 중과 예정 기간을 눌러 수정하고, 지난 기간은 읽기 전용 시트에서 지울 수만 있다. 삭제는 시트에서 확인한다. 시트 안에서 종료일이 시작일보다 앞, 지난 날짜, 겹침을 미리 알린다. 오류는 코드별 문구를 토스트와 시트 안에 함께 보인다. 갤러리는 서버에 쓰지 않는다',
  path: '/admin/free-period',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          FreePeriodAdminPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('불러오는 중', overrides: _o()),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        initial: const FreePeriodState(phase: FreePeriodPhase.failed),
      ),
    ),
    ScreenState(
      '세 구역 (진행 중 1, 예정 2, 지난 기간 2)',
      overrides: _o(initial: _ready()),
    ),
    ScreenState(
      '예정만 있음 (다른 구역은 숨김)',
      overrides: _o(
        initial: _ready([
          FreePeriod(id: 2, start: _d(2027, 1, 4), end: _d(2027, 1, 10)),
        ]),
      ),
    ),
    ScreenState(
      '날짜 경계: 종료일이 오늘, 시작일이 내일, 종료일이 어제',
      overrides: _o(
        initial: _ready([
          FreePeriod(id: 1, start: _d(2026, 12, 15), end: _d(2026, 12, 22)),
          FreePeriod(id: 2, start: _d(2026, 12, 23), end: _d(2026, 12, 23)),
          FreePeriod(id: 3, start: _d(2026, 12, 10), end: _d(2026, 12, 21)),
        ]),
      ),
    ),
    ScreenState('빈 상태 (설정된 기간 없음)', overrides: _o(initial: _ready(const []))),
    ScreenState(
      '추가 시트 (처음)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(openAdd: true),
      ),
    ),
    ScreenState(
      '추가 시트: 종료일이 시작일보다 앞',
      overrides: _o(
        initial: _ready(),
        preset: FreePeriodPreset(
          openAdd: true,
          addStart: _d(2026, 12, 30),
          addEnd: _d(2026, 12, 28),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 이미 있는 기간과 겹침 (하루만 맞닿아도 겹침)',
      overrides: _o(
        initial: _ready(),
        preset: FreePeriodPreset(
          openAdd: true,
          addStart: _d(2026, 12, 27),
          addEnd: _d(2026, 12, 31),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 정상 입력 (추가하기 켜짐)',
      overrides: _o(
        initial: _ready(),
        preset: FreePeriodPreset(
          openAdd: true,
          addStart: _d(2026, 12, 28),
          addEnd: _d(2026, 12, 31),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 서버가 겹침으로 거절 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: FreePeriodPreset(
          openAdd: true,
          addStart: _d(2026, 12, 28),
          addEnd: _d(2026, 12, 31),
          sheetError: FreePeriodMessages.overlap,
        ),
      ),
    ),
    ScreenState(
      '수정 시트 (진행 중 기간)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(openPeriodId: 1),
      ),
    ),
    ScreenState(
      '수정 시트 (예정 기간)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(openPeriodId: 2),
      ),
    ),
    ScreenState(
      '수정 시트: 날짜 오류 400 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(
          openPeriodId: 2,
          sheetError: FreePeriodMessages.invalid,
        ),
      ),
    ),
    ScreenState(
      '수정 시트: 저장됐는지 확인하지 못함 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(
          openPeriodId: 2,
          sheetError: FreePeriodMessages.saveUnknown,
        ),
      ),
    ),
    ScreenState(
      '지난 기간 시트 (수정 불가, 삭제만)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(openPeriodId: 5),
      ),
    ),
    ScreenState(
      '삭제 확인 시트',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(openPeriodId: 2, openDelete: true),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 삭제 실패 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(
          openPeriodId: 2,
          openDelete: true,
          sheetError: FreePeriodMessages.deleteFailed,
        ),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 기간을 찾을 수 없음 404 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const FreePeriodPreset(
          openPeriodId: 2,
          openDelete: true,
          sheetError: FreePeriodMessages.notFound,
        ),
      ),
    ),
  ],
);
