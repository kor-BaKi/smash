import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';

import '../../core/design/colors.dart';
import '../../core/theme/app_theme.dart';
import '../../features/activity_admin/activity_day_page.dart';
import '../../features/activity_admin/activity_day_provider.dart';
import '../../features/activity_admin/activity_photos_page.dart';
import '../../features/activity_admin/activity_photos_provider.dart';
import '../../features/activity_admin/attendance_page.dart';
import '../../features/activity_admin/attendance_provider.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/activity_admin_model.dart';
import '../../features/home/model/activity_detail_model.dart';
import '../../features/home/model/activity_photo_model.dart';
import '../../features/home/model/attendance_model.dart';
import '../../features/home/model/guarantee_period.dart';
import '../../features/home/model/availability_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/participation_sheet_provider.dart';
import 'fake_participation_sheet.dart';
import 'fake_activity_admin.dart';
import 'fake_auth.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

ActivitySummaryItem _act(
  int id,
  String label, {
  String type = 'REGULAR',
  bool cancelled = false,
  int regular = 9,
  int carryover = 1,
  int otherGroup = 1,
  int freeAttend = 0,
  int absent = 3,
  String date = '2026-12-10',
}) => ActivitySummaryItem(
  activityId: id,
  activityDate: date,
  groupLabel: label,
  activityType: type,
  isCancelled: cancelled,
  summary: ActivitySummary(
    regular: regular,
    carryover: carryover,
    otherGroup: otherGroup,
    freeAttend: freeAttend,
    absent: absent,
  ),
);

ActivityDayState _day(
  List<ActivitySummaryItem> items, {
  DayPhase phase = DayPhase.ready,
  DateTime? date,
  DateTime? today,
  Set<int> busy = const {},
  Object? error,
}) => ActivityDayState(
  phase: phase,
  selectedDate: date ?? DateTime(2026, 12, 10),
  serverToday: today ?? DateTime(2026, 12, 10),
  activities: items,
  busyIds: busy,
  loadError: error,
);

ParticipantInfo _pp(int id, String name, [String? travel]) =>
    ParticipantInfo(userId: id, name: name, travelType: travel);

/// 날짜별 활동 관리에서 연 시트가 받는 응답 (정규, 이월, 타조참, 자유참석, 불참이 모두 있고, 탈퇴한 회원도 있다)
final ActivityDetail _recordDetail = ActivityDetail(
  activityId: 1,
  activityDate: '2026-12-10',
  groupLabel: '목 1-3시',
  activityType: 'REGULAR',
  isCancelled: false,
  summary: ActivitySummary(
    regular: 3,
    carryover: 1,
    otherGroup: 1,
    freeAttend: 1,
    absent: 2,
  ),
  participants: ActivityParticipants(
    regular: [
      _pp(5, '이구름', 'TOGETHER'),
      _pp(3, '김하늘', 'TOGETHER'),
      _pp(4, '탈퇴한 회원', 'ALONE'),
    ],
    carryover: [_pp(8, '한솔', 'TOGETHER')],
    otherGroup: [_pp(10, '윤서진', 'ALONE')],
    freeAttend: [_pp(7, '정다온')],
    absent: [_pp(13, '신지안'), _pp(11, '강하준')],
  ),
);

List<Override> _recordOverrides(
  ActivityDayState s,
  ParticipationSheetState sheet, {
  ActivityDayPreset? preset,
}) => [
  ..._dayOverrides(s, preset: preset),
  participationSheetProvider.overrideWith(
    (ref, key) => FakeParticipationSheetNotifier(key, initial: sheet),
  ),
];

final _recordReady = ParticipationSheetState(
  phase: SheetPhase.ready,
  detail: _recordDetail,
);

final _dayPreset = Provider<ActivityDayPreset?>((ref) => null);

List<Override> _dayOverrides(ActivityDayState s, {ActivityDayPreset? preset}) =>
    [
      authProvider.overrideWith(
        (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
      ),
      activityDayProvider.overrideWith(
        (ref) => FakeActivityDayNotifier(initial: s),
      ),
      _dayPreset.overrideWithValue(preset),
    ];

final activityDayScreenEntry = ScreenEntry(
  name: '날짜별 활동 관리 (S9-1)',
  description:
      '임원이 한 날짜의 활동을 보고 취소와 복구, 정규와 자유 전환, 사진, 참여 현황으로 간다. 호차 배정은 운영 탭의 호차 배정 메뉴와 홈의 참여 현황 시트에서 연다. 취소와 전환은 영향을 알리는 확인 시트를 거친다. 처음에는 서버가 정한 오늘이 열린다. 서버의 오늘보다 앞선 날짜의 활동은 참여 현황과 사진만 보이고 바꿀 수 없다',
  path: '/admin/activity-day',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          ActivityDayPage(preset: ref.watch(_dayPreset)),
    ),
  ),
  states: [
    ScreenState(
      '오늘 기본 (정규 활동 둘)',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시'), _act(2, '목 3-5시', regular: 7, absent: 5)]),
      ),
    ),
    ScreenState('활동이 하나', overrides: _dayOverrides(_day([_act(1, '목 1-3시')]))),
    ScreenState(
      '활동 없는 날',
      overrides: _dayOverrides(_day([], date: DateTime(2026, 12, 9))),
    ),
    ScreenState(
      '아직 오는 날 (활동 없음)',
      overrides: _dayOverrides(_day([], date: DateTime(2026, 12, 17))),
    ),
    ScreenState(
      '취소된 활동',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시', cancelled: true), _act(2, '목 3-5시')]),
      ),
    ),
    ScreenState(
      '자유 활동',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시', type: 'FREE', regular: 0, freeAttend: 8)]),
      ),
    ),
    ScreenState(
      '처리 중 (그 활동의 단추가 잠김)',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시'), _act(2, '목 3-5시')], busy: {1}),
      ),
    ),
    ScreenState(
      '활동 취소 확인 시트',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시')]),
        preset: const ActivityDayPreset(openConfirm: 'cancel'),
      ),
    ),
    ScreenState(
      '활동 복구 확인 시트',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시', cancelled: true)]),
        preset: const ActivityDayPreset(openConfirm: 'restore'),
      ),
    ),
    ScreenState(
      '자유 활동으로 바꾸기 확인 시트',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시')]),
        preset: const ActivityDayPreset(openConfirm: 'toFree'),
      ),
    ),
    ScreenState(
      '정규 활동으로 바꾸기 확인 시트',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시', type: 'FREE', regular: 0, freeAttend: 8)]),
        preset: const ActivityDayPreset(openConfirm: 'toRegular'),
      ),
    ),
    ScreenState(
      '지난 날짜 (정규: 참여 현황과 사진만, 안내 문구)',
      overrides: _dayOverrides(
        _day([
          _act(1, '목 1-3시', date: '2026-12-03'),
        ], date: DateTime(2026, 12, 3)),
      ),
    ),
    ScreenState(
      '지난 날짜 (자유 활동)',
      overrides: _dayOverrides(
        _day([
          _act(
            1,
            '목 1-3시',
            type: 'FREE',
            regular: 0,
            freeAttend: 8,
            date: '2026-12-03',
          ),
        ], date: DateTime(2026, 12, 3)),
      ),
    ),
    ScreenState(
      '지난 날짜 (취소된 활동: 복구 없음)',
      overrides: _dayOverrides(
        _day([
          _act(1, '목 1-3시', cancelled: true, date: '2026-12-03'),
        ], date: DateTime(2026, 12, 3)),
      ),
    ),
    ScreenState(
      '오늘 날짜를 아직 모름 (바꾸기 잠김, 안내)',
      overrides: _dayOverrides(
        ActivityDayState(
          phase: DayPhase.ready,
          selectedDate: DateTime(2026, 12, 10),
          activities: [_act(1, '목 1-3시')],
        ),
      ),
    ),
    ScreenState(
      '참여 현황 시트 (날짜별 활동 관리에서 연 시트: 칸 둘, 호차 배정 없음)',
      overrides: _recordOverrides(
        _day([_act(1, '목 1-3시')]),
        _recordReady,
        preset: const ActivityDayPreset(openRecord: true),
      ),
    ),
    ScreenState(
      '참여 현황 시트 불러오기 실패',
      overrides: _recordOverrides(
        _day([_act(1, '목 1-3시')]),
        const ParticipationSheetState(phase: SheetPhase.failed),
        preset: const ActivityDayPreset(openRecord: true),
      ),
    ),
    ScreenState(
      '취소된 활동의 참여 현황 시트',
      overrides: _recordOverrides(
        _day([_act(1, '목 1-3시', cancelled: true)]),
        _recordReady,
        preset: const ActivityDayPreset(openRecord: true),
      ),
    ),
    ScreenState(
      '불러오는 중',
      overrides: _dayOverrides(const ActivityDayState(phase: DayPhase.loading)),
    ),
    ScreenState(
      '불러오기 실패',
      overrides: _dayOverrides(const ActivityDayState(phase: DayPhase.failed)),
    ),
    ScreenState(
      '바꾸기 실패 안내',
      overrides: _dayOverrides(
        _day([_act(1, '목 1-3시')]),
        preset: const ActivityDayPreset(
          snack: '바꾸지 못했어요. 서버의 활동은 그대로예요. 잠시 후 다시 시도해 주세요.',
        ),
      ),
    ),
  ],
);

// ---------------------------------------------------------------- 사진

final Map<int, Future<Uint8List>> _photoCache = {};

/// 갤러리용 가짜 사진 (주소마다 세 가지 색 중 하나). 같은 색은 한 번만 만든다
Future<Uint8List> galleryPhotoBytes(String url) {
  final seed = url.hashCode.abs() % 3;
  return _photoCache.putIfAbsent(seed, () async {
    final colors = [
      [SmashColors.brand, SmashColors.brandTint],
      [const Color(0xFF3B5BA9), const Color(0xFFC9D6F2)],
      [const Color(0xFF8A5A00), const Color(0xFFF2DDB0)],
    ][seed];
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const w = 800.0, h = 600.0;
    const rect = Rect.fromLTWH(0, 0, w, h);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, colors),
    );
    final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
}

ActivityPhotoInfo _ph(int id) => ActivityPhotoInfo(
  id: id,
  url: 'https://example.test/files/photos/$id.jpg',
  uploadedBy: '임원',
  createdAt: '2026-12-10T15:${(10 + id).toString().padLeft(2, '0')}',
);

final _photosPreset = Provider<ActivityPhotosPreset?>((ref) => null);

/// 갤러리용 가짜 저장: 실제 갤러리를 쓰지 않는다
Future<void> _saveOk(Uint8List bytes) async {}

Future<void> _saveDenied(Uint8List bytes) async => throw GalException(
  type: GalExceptionType.accessDenied,
  platformException: PlatformException(code: 'ACCESS_DENIED'),
  stackTrace: StackTrace.empty,
);

Future<void> _saveFailed(Uint8List bytes) async => throw GalException(
  type: GalExceptionType.unexpected,
  platformException: PlatformException(code: 'UNEXPECTED'),
  stackTrace: StackTrace.empty,
);

/// 끝나지 않는 저장 (저장 중 장면)
Future<void> _saveForever(Uint8List bytes) => Completer<void>().future;

/// 끝나지 않는 사진 받기 (사진 바이트 미준비 장면)
Future<Uint8List> _loadForever(String url) => Completer<Uint8List>().future;

List<Override> _photoOverrides(
  ActivityPhotosState s, {
  ActivityPhotosPreset? preset,
  PhotoSaver saver = _saveOk,
  PhotoBytesLoader loader = galleryPhotoBytes,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  activityPhotosProvider.overrideWith(
    (ref, id) => FakeActivityPhotosNotifier(id, initial: s),
  ),
  photoBytesLoaderProvider.overrideWithValue(loader),
  photoSaverProvider.overrideWithValue(saver),
  photoPickerProvider.overrideWithValue(() async => const []),
  _photosPreset.overrideWithValue(preset),
];

ActivityPhotosState _photosReady(
  int n, {
  bool uploading = false,
  int uploadingCount = 0,
}) => ActivityPhotosState(
  phase: PhotosPhase.ready,
  photos: [for (var i = 1; i <= n; i++) _ph(i)],
  uploading: uploading,
  uploadingCount: uploadingCount,
);

final activityPhotosScreenEntry = ScreenEntry(
  name: '활동 사진 (S9-1)',
  description:
      '임원 전용 기록. 격자로 보고, 누르면 크게 보며 지울 수 있다. 올리기는 여러 장을 한 번에 보낸다. 지우기는 확인 시트를 거친다',
  path: '/admin/activity-photos',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => ActivityPhotosPage(
        activityId: 1,
        activityTitle: '12월 10일 목 1-3시',
        preset: ref.watch(_photosPreset),
      ),
    ),
  ),
  states: [
    ScreenState('사진 7장', overrides: _photoOverrides(_photosReady(7))),
    ScreenState('사진 없음', overrides: _photoOverrides(_photosReady(0))),
    ScreenState(
      '올리는 중 (3장)',
      overrides: _photoOverrides(
        _photosReady(4, uploading: true, uploadingCount: 3),
      ),
    ),
    ScreenState(
      '올리기 실패 안내',
      overrides: _photoOverrides(
        _photosReady(4),
        preset: const ActivityPhotosPreset(
          snack: '사진을 올리지 못했어요. 서버의 사진 목록을 다시 확인했어요. 잠시 후 다시 올려 주세요.',
        ),
      ),
    ),
    ScreenState(
      '형식 오류 안내',
      overrides: _photoOverrides(
        _photosReady(4),
        preset: const ActivityPhotosPreset(
          snack: 'JPG, PNG, GIF, WEBP 이미지만 올릴 수 있어요. 다른 형식은 빼고 다시 골라 주세요.',
        ),
      ),
    ),
    ScreenState(
      '권한 없음 안내',
      overrides: _photoOverrides(
        _photosReady(4),
        preset: const ActivityPhotosPreset(
          snack: '사진 접근 권한이 없어요. 설정에서 사진 접근을 허용해 주세요.',
        ),
      ),
    ),
    ScreenState(
      '불러오는 중',
      overrides: _photoOverrides(const ActivityPhotosState()),
    ),
    ScreenState(
      '불러오기 실패',
      overrides: _photoOverrides(
        const ActivityPhotosState(phase: PhotosPhase.failed),
      ),
    ),
  ],
);

final activityPhotoViewerScreenEntry = ScreenEntry(
  name: '활동 사진 크게 보기 (S9-1)',
  description:
      '사진을 크게 보고, 이전/다음으로 넘기고, 기기 갤러리(SMASH 앨범)에 원본을 저장하고, 지우기 전에 확인 시트를 거친다. 저장은 사진을 다 받은 뒤에만 누를 수 있다',
  path: '/admin/activity-photo-viewer',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => ActivityPhotoViewerPage(
        activityId: 1,
        initialPhotoId: 2,
        preset: ref.watch(_photosPreset),
      ),
    ),
  ),
  states: [
    ScreenState('크게 보기', overrides: _photoOverrides(_photosReady(5))),
    ScreenState(
      '저장 중 (저장 단추 잠김, 진행 표시)',
      overrides: _photoOverrides(
        _photosReady(5),
        preset: const ActivityPhotosPreset(autoSave: true),
        saver: _saveForever,
      ),
    ),
    ScreenState(
      '저장 성공 안내',
      overrides: _photoOverrides(
        _photosReady(5),
        preset: const ActivityPhotosPreset(autoSave: true),
      ),
    ),
    ScreenState(
      '저장 권한 거부 안내',
      overrides: _photoOverrides(
        _photosReady(5),
        preset: const ActivityPhotosPreset(autoSave: true),
        saver: _saveDenied,
      ),
    ),
    ScreenState(
      '저장 실패 안내',
      overrides: _photoOverrides(
        _photosReady(5),
        preset: const ActivityPhotosPreset(autoSave: true),
        saver: _saveFailed,
      ),
    ),
    ScreenState(
      '사진 바이트 미준비 (저장 못 함, 이유 안내)',
      overrides: _photoOverrides(_photosReady(5), loader: _loadForever),
    ),
    ScreenState(
      '지우기 확인 시트',
      overrides: _photoOverrides(
        _photosReady(5),
        preset: const ActivityPhotosPreset(openDeleteConfirm: true),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 사진을 올린 사람',
      overrides: _photoOverrides(
        ActivityPhotosState(
          phase: PhotosPhase.ready,
          photos: [
            ActivityPhotoInfo(
              id: 2,
              url: 'https://example.test/files/photos/2.jpg',
              uploadedBy: galleryLongName,
              uploadedByDistinctName: galleryLongDistinct,
              createdAt: '2026-12-10T15:12',
            ),
          ],
        ),
      ),
    ),
  ],
);

// ---------------------------------------------------------------- 출석

final _groups = [
  GroupItem(id: 1, label: '화 1-3시', dayOfWeek: 'TUE', timeSlot: 'S1'),
  GroupItem(id: 2, label: '목 1-3시', dayOfWeek: 'THU', timeSlot: 'S1'),
  GroupItem(id: 3, label: '목 3-5시', dayOfWeek: 'THU', timeSlot: 'S2'),
];

/// 월~금 x 1-3시/3-5시: 한 줄에 다 들어가지 않아 옆으로 밀어 고른다
final _manyGroups = [
  for (final (i, day) in ['월', '화', '수', '목', '금'].indexed)
    for (final (j, time) in ['1-3시', '3-5시'].indexed)
      GroupItem(
        id: i * 2 + j + 1,
        label: '$day $time',
        dayOfWeek: const ['MON', 'TUE', 'WED', 'THU', 'FRI'][i],
        timeSlot: 'S${j + 1}',
      ),
];

GuaranteePeriod _attPeriod({bool ended = false}) => ended
    ? GuaranteePeriod(
        start: DateTime(2026, 11, 1),
        end: DateTime(2026, 11, 30),
        label: '11월',
        ended: true,
      )
    : GuaranteePeriod(
        start: DateTime(2026, 12, 1),
        end: DateTime(2027, 1, 15),
        label: '겨울 1차 회비',
        isRound: true,
        roundId: 1,
      );

/// 가짜 이름, 채운 횟수
const _attMembers = [('김하늘', 1), ('박바다', 2), ('강하준', 3), ('이구름', 3)];

GroupAttendance _att({
  bool ended = false,
  int guaranteed = 3,
  bool full = false,
  String label = '목 1-3시',
}) => GroupAttendance(
  groupId: 2,
  groupLabel: label,
  guaranteedCount: guaranteed,
  period: _attPeriod(ended: ended),
  members: [
    for (final (i, (name, count)) in _attMembers.indexed)
      MemberAttendance(
        userId: i + 1,
        name: name,
        fulfilled: guaranteed == 0 ? 0 : (full ? guaranteed : count),
        guaranteed: guaranteed,
        remaining: guaranteed == 0 || full ? 0 : guaranteed - count,
        isFinalShortfall: ended && !full && count < guaranteed,
      ),
  ],
);

List<Override> _attOverrides(AttendanceViewState s) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  attendanceViewProvider.overrideWith((ref) => FakeAttendanceNotifier(s)),
];

AttendanceViewState _attState({
  AttendanceTab tab = AttendanceTab.group,
  bool ended = false,
  bool moving = false,
  GroupAttendance? att,
  Section<GroupAttendance>? groupSection,
  Section<List<ShortfallMember>>? shortfall,
  Section<List<OtherGroupMember>>? other,
  List<GroupItem>? groups,
  int selected = 2,
}) => AttendanceViewState(
  phase: LoadStatus.ready,
  today: DateTime(2026, 12, 10),
  date: ended ? DateTime(2026, 11, 30) : DateTime(2026, 12, 10),
  period: _attPeriod(ended: ended),
  moving: moving,
  groups: groups ?? _groups,
  selectedGroupId: selected,
  group: groupSection ?? Section.ready(att ?? _att(ended: ended)),
  shortfall:
      shortfall ??
      Section.ready([
        for (final (i, (name, count)) in _attMembers.take(2).indexed)
          ShortfallMember(
            userId: i + 1,
            name: name,
            groupLabel: '목 1-3시',
            fulfilled: count,
            guaranteed: 3,
            remaining: 3 - count,
            isFinalShortfall: ended,
          ),
      ]),
  otherGroup:
      other ??
      Section.ready([
        OtherGroupMember(
          userId: 5,
          name: '최노을',
          count: 2,
          activities: [
            OtherGroupActivity(
              activityId: 11,
              date: '2026-12-03',
              groupLabel: '화 1-3시',
            ),
            OtherGroupActivity(
              activityId: 12,
              date: '2026-12-10',
              groupLabel: '목 3-5시',
            ),
          ],
        ),
      ]),
  tab: tab,
);

final attendanceScreenEntry = ScreenEntry(
  name: '출석 현황 (S9-1)',
  description:
      '임원이 보장 기간을 고르고 조별 충족, 남은 횟수(끝난 기간이면 미달), 타조참 기록을 본다 (읽기 전용). 남은 횟수가 많은 순, 같으면 이름순이고 학번은 보이지 않는다',
  path: '/admin/attendance-status',
  builder: (_) =>
      Theme(data: AppTheme.dark(), child: const AttendanceStatusPage()),
  states: [
    ScreenState(
      '조별: 진행 중 (미달이라고 하지 않음)',
      overrides: _attOverrides(_attState()),
    ),
    ScreenState(
      '조 고르기: 조 10개, 가운데 조',
      overrides: _attOverrides(_attState(groups: _manyGroups, selected: 7)),
    ),
    ScreenState(
      '조 고르기: 조 10개, 마지막 조',
      overrides: _attOverrides(
        _attState(
          groups: _manyGroups,
          selected: 10,
          att: _att(label: '금 3-5시'),
        ),
      ),
    ),
    ScreenState(
      '조별: 끝난 기간 (미달 표시)',
      overrides: _attOverrides(_attState(ended: true)),
    ),
    ScreenState(
      '조별: 끝난 기간, 미달 없음',
      overrides: _attOverrides(
        _attState(ended: true, att: _att(ended: true, full: true)),
      ),
    ),
    ScreenState(
      '조별: 보장 0회',
      overrides: _attOverrides(_attState(att: _att(guaranteed: 0))),
    ),
    ScreenState(
      '조별: 부원이 없는 조',
      overrides: _attOverrides(
        _attState(
          att: GroupAttendance(
            groupId: 2,
            groupLabel: '목 1-3시',
            guaranteedCount: 3,
            members: const [],
          ),
        ),
      ),
    ),
    ScreenState(
      '남은 횟수: 진행 중',
      overrides: _attOverrides(_attState(tab: AttendanceTab.shortfall)),
    ),
    ScreenState(
      '미달: 끝난 기간',
      overrides: _attOverrides(
        _attState(tab: AttendanceTab.shortfall, ended: true),
      ),
    ),
    ScreenState(
      '미달: 끝난 기간, 미달 없음',
      overrides: _attOverrides(
        _attState(
          tab: AttendanceTab.shortfall,
          ended: true,
          shortfall: const Section.ready([]),
        ),
      ),
    ),
    ScreenState(
      '타조참',
      overrides: _attOverrides(_attState(tab: AttendanceTab.otherGroup)),
    ),
    ScreenState(
      '타조참 없음',
      overrides: _attOverrides(
        _attState(
          tab: AttendanceTab.otherGroup,
          other: const Section.ready([]),
        ),
      ),
    ),
    ScreenState(
      '다른 기간을 받는 중 (보던 내용을 둔 채 흐려짐)',
      overrides: _attOverrides(_attState(moving: true)),
    ),
    ScreenState(
      '처음 불러오는 중',
      overrides: _attOverrides(const AttendanceViewState()),
    ),
    ScreenState(
      '처음 불러오기 실패',
      overrides: _attOverrides(
        const AttendanceViewState(phase: LoadStatus.failed),
      ),
    ),
    ScreenState(
      '조가 아직 없음',
      overrides: _attOverrides(
        const AttendanceViewState(phase: LoadStatus.ready),
      ),
    ),
    ScreenState(
      '조별 불러오기 실패',
      overrides: _attOverrides(
        _attState(groupSection: const Section.failed(null)),
      ),
    ),
    ScreenState(
      '미달 불러오기 실패',
      overrides: _attOverrides(
        _attState(
          tab: AttendanceTab.shortfall,
          shortfall: const Section.failed(null),
        ),
      ),
    ),
    for (final (label, tab) in [
      ('조별', AttendanceTab.group),
      ('남은 횟수', AttendanceTab.shortfall),
      ('타조참', AttendanceTab.otherGroup),
    ])
      ScreenState(
        '$galleryDistinctLabel: $label',
        overrides: _attOverrides(
          _attState(
            tab: tab,
            att: GroupAttendance(
              groupId: 2,
              groupLabel: '목 1-3시',
              guaranteedCount: 3,
              period: _attPeriod(),
              members: [
                MemberAttendance(
                  userId: 1,
                  name: galleryLongName,
                  distinctName: galleryLongDistinct,
                  fulfilled: 1,
                  guaranteed: 3,
                  remaining: 2,
                  isFinalShortfall: false,
                ),
              ],
            ),
            shortfall: Section.ready([
              ShortfallMember(
                userId: 1,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
                groupLabel: '목 1-3시',
                fulfilled: 1,
                guaranteed: 3,
                remaining: 2,
                isFinalShortfall: false,
              ),
            ]),
            other: Section.ready([
              OtherGroupMember(
                userId: 5,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
                count: 1,
                activities: [
                  OtherGroupActivity(
                    activityId: 11,
                    date: '2026-12-03',
                    groupLabel: '화 1-3시',
                  ),
                ],
              ),
            ]),
          ),
        ),
      ),
  ],
);
