import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/semester_admin/semester_admin_messages.dart';
import '../../features/semester_admin/semester_admin_models.dart';
import '../../features/semester_admin/semester_admin_page.dart';
import '../../features/semester_admin/semester_admin_provider.dart';
import '../../features/semester_admin/semester_admin_remote.dart';
import 'fake_semester_admin.dart';
import 'screen_entry.dart';

final _preset = Provider<SemesterAdminPreset?>((ref) => null);

SemesterAdminState _ready([List<AdminSemester>? semesters]) =>
    SemesterAdminState(
      phase: SemesterAdminPhase.ready,
      semesters: semesters ?? fakeSemesters(),
      today: fakeSemesterToday,
    );

List<Override> _o({
  SemesterAdminState initial = const SemesterAdminState(),
  FakeSemesterAdminRemote? remote,
  SemesterAdminPreset? preset,
}) {
  final r = remote ?? FakeSemesterAdminRemote();
  return [
    semesterAdminRemoteProvider.overrideWithValue(r),
    semesterAdminProvider.overrideWith(
      (ref) => PresetSemesterAdminNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(preset),
  ];
}

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

AdminSemester _s(int id, DateTime a, DateTime b, SemesterStatus st) =>
    AdminSemester(id: id, start: a, end: b, status: st);

final semesterAdminScreenEntry = ScreenEntry(
  name: '학기 일정 (S12-1)',
  description:
      '학기의 시작일과 종강일을 "진행 중", "예정", "지난 학기"로 나눠 본다 (오늘은 서버의 오늘). +로 추가하고, 진행 중과 예정 학기를 눌러 수정한다. 지난 학기는 보기만 된다. 종강일은 오늘부터 고르고 시작일은 과거도 된다. 삭제는 확인 시트를 거치고, 등록된 학기가 하나뿐이면 방학에도 투표가 올라온다고 알린다. 오류는 코드별 문구를 토스트와 시트 안에 함께 보인다. 갤러리는 서버에 쓰지 않는다',
  path: '/admin/semesters',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          SemesterAdminPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('불러오는 중', overrides: _o()),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(
        initial: const SemesterAdminState(phase: SemesterAdminPhase.failed),
      ),
    ),
    ScreenState('진행 중 + 예정 + 지난 학기', overrides: _o(initial: _ready())),
    ScreenState(
      '예정만 있음 (다른 구역은 숨김)',
      overrides: _o(
        initial: _ready([
          _s(3, _d(2027, 3, 2), _d(2027, 6, 18), SemesterStatus.upcoming),
        ]),
      ),
    ),
    ScreenState('비어 있음 (등록된 학기 없음)', overrides: _o(initial: _ready(const []))),
    ScreenState(
      '추가 시트 (처음)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(openAdd: true),
      ),
    ),
    ScreenState(
      '추가 시트: 종강일이 시작일보다 앞',
      overrides: _o(
        initial: _ready(),
        preset: SemesterAdminPreset(
          openAdd: true,
          addStart: _d(2027, 9, 1),
          addEnd: _d(2027, 8, 20),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 이미 있는 학기와 겹침 (겹치는 학기를 알림)',
      overrides: _o(
        initial: _ready(),
        preset: SemesterAdminPreset(
          openAdd: true,
          addStart: _d(2027, 5, 1),
          addEnd: _d(2027, 8, 20),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 시작일이 과거 (이미 시작한 학기를 늦게 등록)',
      overrides: _o(
        initial: _ready([
          _s(1, _d(2026, 3, 2), _d(2026, 6, 19), SemesterStatus.ended),
        ]),
        preset: SemesterAdminPreset(
          openAdd: true,
          addStart: _d(2026, 9, 1),
          addEnd: _d(2026, 12, 31),
        ),
      ),
    ),
    ScreenState(
      '추가 시트: 서버가 겹침으로 거절 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: SemesterAdminPreset(
          openAdd: true,
          addStart: _d(2027, 7, 1),
          addEnd: _d(2027, 8, 20),
          // 날짜 문구를 만드는 함수는 로케일 데이터가 있어야 해서(갤러리 목록을 만드는 때에는 아직 없을 수 있다) 글자를 그대로 둔다.
          // 같은 글자인지는 test/features/semester_admin/semester_admin_models_test.dart가 확인한다
          sheetError: '이미 있는 학기(2027년 3월 2일 (화) ~ 2027년 6월 18일 (금))와 겹쳐요.',
        ),
      ),
    ),
    ScreenState(
      '수정 시트 (진행 중 학기: 이미 만든 활동은 그대로라는 안내)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(openSemesterId: 2),
      ),
    ),
    ScreenState(
      '수정 시트 (예정 학기)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(openSemesterId: 3),
      ),
    ),
    ScreenState(
      '수정 시트: 날짜 오류 400 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(
          openSemesterId: 3,
          sheetError: SemesterAdminMessages.invalid,
        ),
      ),
    ),
    ScreenState(
      '수정 시트: 저장됐는지 확인하지 못함 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(
          openSemesterId: 3,
          sheetError: SemesterAdminMessages.saveUnknown,
        ),
      ),
    ),
    ScreenState(
      '삭제 확인 시트',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(openSemesterId: 3, openDelete: true),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 마지막 학기 (방학에도 투표가 올라온다는 경고)',
      overrides: _o(
        initial: _ready([
          _s(2, _d(2026, 9, 1), _d(2026, 12, 31), SemesterStatus.ongoing),
        ]),
        preset: const SemesterAdminPreset(openSemesterId: 2, openDelete: true),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 삭제 실패 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(
          openSemesterId: 3,
          openDelete: true,
          sheetError: SemesterAdminMessages.deleteFailed,
        ),
      ),
    ),
    ScreenState(
      '삭제 확인 시트: 학기를 찾을 수 없음 404 (시트 안 문구)',
      overrides: _o(
        initial: _ready(),
        preset: const SemesterAdminPreset(
          openSemesterId: 3,
          openDelete: true,
          sheetError: SemesterAdminMessages.notFound,
        ),
      ),
    ),
  ],
);
