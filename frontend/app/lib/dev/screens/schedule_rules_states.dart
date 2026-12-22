import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/schedule_admin/schedule_admin_page.dart';
import '../../features/schedule_admin/schedule_messages.dart';
import '../../features/schedule_admin/schedule_provider.dart';
import '../../features/schedule_admin/schedule_remote.dart';
import 'fake_schedule_rules.dart';
import 'screen_entry.dart';

final _preset = Provider<SchedulePreset?>((ref) => null);

ScheduleState _ready({
  Set<String> noGroup = const {},
  Set<String> off = const {},
  Set<String> missing = const {},
  Map<String, bool> current = const {},
  bool saving = false,
  ScheduleErrorKind? error,
}) => ScheduleState(
  phase: SchedulePhase.ready,
  slots: fakeScheduleSlots(noGroup: noGroup, off: off, missing: missing),
  current: current,
  saving: saving,
  error: error,
);

List<Override> _o({
  ScheduleState initial = const ScheduleState(),
  FakeScheduleRemote? remote,
  SchedulePreset? preset,
}) {
  final r = remote ?? FakeScheduleRemote();
  return [
    scheduleRemoteProvider.overrideWithValue(r),
    scheduleAdminProvider.overrideWith(
      (ref) => PresetScheduleNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(preset),
  ];
}

/// 끄는 칸(월 1-3시, 화 3-5시)과 켜는 칸(수 1-3시)이 섞인 변경
const _mixedChange = {
  'MON/SLOT_13_15': false,
  'TUE/SLOT_15_17': false,
  'WED/SLOT_13_15': true,
};

final scheduleAdminScreenEntry = ScreenEntry(
  name: '정규활동 요일 (S11a)',
  description:
      '월~금 × 1-3시/3-5시 칸마다 매일 자정 자동 생성을 켜고 끈다. 칸에 "켜짐/꺼짐" 글자와 표시가 함께 있고, 조가 없는 칸은 "조가 아직 없어요"가 보인다(꺼져 있으면 켤 수 없고, 켜져 있으면 끌 수 있으며 경고). 서버 값과 다르면 하단 저장 바가 켜진다. 끄는 칸이 있으면 저장 전에 확인 시트. 오류는 코드별 문구를 토스트와 화면 안에 함께 보인다. 실기기에서 저장을 누르면 실제 활동 생성에 영향이 있으니 갤러리의 장면으로 확인한다',
  path: '/admin/schedule',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          ScheduleAdminPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('불러오는 중', overrides: _o()),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(initial: const ScheduleState(phase: SchedulePhase.failed)),
    ),
    ScreenState(
      '서버가 칸을 하나도 주지 않음',
      overrides: _o(initial: const ScheduleState(phase: SchedulePhase.ready)),
    ),
    ScreenState('열 칸 모두 켜짐 (저장 바 꺼짐)', overrides: _o(initial: _ready())),
    ScreenState(
      '서버가 칸 몇 개를 주지 않음 (수 3-5시, 금 1-3시: 아직 설정되지 않았어요)',
      overrides: _o(
        initial: _ready(missing: {'WED/SLOT_15_17', 'FRI/SLOT_13_15'}),
      ),
    ),
    ScreenState(
      '조가 없는 칸 (꺼진 칸: 목 3-5시, 켜진 칸: 월 3-5시와 금 3-5시 경고)',
      overrides: _o(
        initial: _ready(
          noGroup: {'THU/SLOT_15_17', 'MON/SLOT_15_17', 'FRI/SLOT_15_17'},
          off: {'THU/SLOT_15_17'},
        ),
      ),
    ),
    ScreenState(
      '일부는 꺼져 있음 (화 1-3시, 목 1-3시)',
      overrides: _o(initial: _ready(off: {'TUE/SLOT_13_15', 'THU/SLOT_13_15'})),
    ),
    ScreenState(
      '변경 있음: 두 칸 끄고 한 칸 켬 (저장하기, 3칸 바꿨어요)',
      overrides: _o(
        initial: _ready(off: {'WED/SLOT_13_15'}, current: _mixedChange),
      ),
    ),
    ScreenState(
      '켜기만 하는 변경 (확인 없이 저장)',
      overrides: _o(
        initial: _ready(
          off: {'WED/SLOT_13_15'},
          current: {'WED/SLOT_13_15': true},
        ),
      ),
    ),
    ScreenState(
      '끄기 확인 시트 (끄는 두 칸)',
      overrides: _o(
        initial: _ready(off: {'WED/SLOT_13_15'}, current: _mixedChange),
        preset: const SchedulePreset(openSave: true),
      ),
    ),
    ScreenState(
      '끄기 확인 시트: 저장 실패 (시트 안 문구)',
      overrides: _o(
        initial: _ready(off: {'WED/SLOT_13_15'}, current: _mixedChange),
        remote: FakeScheduleRemote(saveErrors: [Exception('fail')]),
        preset: const SchedulePreset(openSave: true),
      ),
      hint: '시트의 "끄고 저장하기"를 누르면 가짜 서버가 실패해서 시트 안에 문구가 보인다 (서버에는 쓰지 않는다)',
    ),
    ScreenState(
      '저장 중',
      overrides: _o(
        initial: _ready(
          off: {'WED/SLOT_13_15'},
          current: {'WED/SLOT_13_15': true},
          saving: true,
        ),
        remote: FakeScheduleRemote(hangSave: true),
      ),
    ),
    ScreenState(
      '오류: 400 요청이 올바르지 않음',
      overrides: _o(
        initial: _ready(
          off: {'WED/SLOT_13_15'},
          current: {'WED/SLOT_13_15': true},
          error: ScheduleErrorKind.invalid,
        ),
        preset: const SchedulePreset(snack: ScheduleMessages.invalid),
      ),
    ),
    ScreenState(
      '오류: 서버 오류',
      overrides: _o(
        initial: _ready(
          off: {'WED/SLOT_13_15'},
          current: {'WED/SLOT_13_15': true},
          error: ScheduleErrorKind.failed,
        ),
        preset: const SchedulePreset(snack: ScheduleMessages.failed),
      ),
    ),
    ScreenState(
      '오류: 저장됐는지 확인하지 못함 (네트워크)',
      overrides: _o(
        initial: _ready(
          off: {'WED/SLOT_13_15'},
          current: {'WED/SLOT_13_15': true},
          error: ScheduleErrorKind.unknownOutcome,
        ),
        preset: const SchedulePreset(snack: ScheduleMessages.unknownOutcome),
      ),
    ),
  ],
);
