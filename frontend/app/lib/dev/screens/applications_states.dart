import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/applications/application_detail_page.dart';
import '../../features/applications/application_detail_provider.dart';
import '../../features/applications/application_models.dart';
import '../../features/applications/applications_page.dart';
import '../../features/applications/applications_provider.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/provider/auth_provider.dart';
import 'fake_applications.dart';
import 'fake_auth.dart';
import 'home_tab_states.dart';
import '../../features/applications/application_widgets.dart';
import '../../features/applications/form_accept_status.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

ApplicationRecord _app(
  int id,
  String name,
  String studentNo, {
  ApplicationStatus status = ApplicationStatus.pending,
  bool member = false,
  String department = '디지털보안학과',
  String? memo,
  String date = '2026-12-03',
  List<ApplicationAnswerItem> answers = const [],
  List<ApplicationMemoItem> memos = const [],
}) => ApplicationRecord(
  id: id,
  name: name,
  studentNo: studentNo,
  department: department,
  phone: '010-1234-56${id.toString().padLeft(2, '0')}',
  availabilities: 'MON:SLOT_13_15,THU:SLOT_15_17',
  status: status,
  createdAt: '${date}T15:00:00',
  memo: memo,
  alreadyMember: member,
  answers: answers,
  memos: memos,
);

const _answers = [
  ApplicationAnswerItem(
    questionId: 1,
    question: '지원 동기를 알려 주세요',
    answer: '배드민턴을 배우고 싶어서 지원했어요. 매주 꾸준히 나올 수 있어요.',
  ),
  ApplicationAnswerItem(
    questionId: 2,
    question: '배드민턴 경험이 있나요?',
    answer: '조금 쳐 봤어요',
  ),
];

const _memos = [
  ApplicationMemoItem(
    id: 1,
    adminName: '김하늘',
    content: '면접 분위기가 좋았어요. 조 배정할 때 참고해요.',
    createdAt: '2026-12-05T10:30',
  ),
  ApplicationMemoItem(
    id: 2,
    adminName: '박바다',
    content: '1-3시 조를 원해요.',
    createdAt: '2026-12-06T09:10',
  ),
];

/// 처리 대기 7명(이미 부원 2명), 합격 3명, 불합격 2명
final List<ApplicationRecord> _items = [
  _app(1, '김서연', '2026101001', memo: '면접 잘 봄'),
  _app(2, '이도윤', '2026101002', member: true),
  _app(3, '박지후', '2026101003', department: '체육교육과'),
  _app(4, '최하린', '2026101004'),
  _app(5, '정우진', '2026101005', member: true),
  _app(6, '한예준', '2026101006'),
  _app(7, '오서윤', '2026101007'),
  _app(
    8,
    '강민준',
    '2026101008',
    status: ApplicationStatus.accepted,
    member: true,
  ),
  _app(
    9,
    '윤지안',
    '2026101009',
    status: ApplicationStatus.accepted,
    member: true,
  ),
  _app(
    10,
    '송하준',
    '2026101010',
    status: ApplicationStatus.accepted,
    member: true,
  ),
  _app(11, '임수아', '2026101011', status: ApplicationStatus.rejected),
  _app(12, '배건우', '2026101012', status: ApplicationStatus.rejected),
];

ApplicationsState _ready(
  List<ApplicationRecord> items, {
  bool? formOpen = true,
  FormAvailability? formAvailability,
  FormPeriod? formPeriod,
  DateTime? formServerToday,
  FormStatus formStatus = FormStatus.ready,
  bool acceptingAll = false,
  bool needsRecheck = false,
}) => ApplicationsState(
  phase: ListPhase.ready,
  items: items,
  formOpen: formOpen,
  formAvailability: formAvailability,
  formPeriod: formPeriod,
  formServerToday: formServerToday,
  formStatus: formStatus,
  acceptingAll: acceptingAll,
  needsRecheck: needsRecheck,
);

final _listPreset = Provider<ApplicationsPreset?>((ref) => null);

List<Override> _listOverrides(
  ApplicationsState s, {
  ApplicationsPreset? preset,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  applicationsProvider.overrideWith(
    (ref) => FakeApplicationsNotifier(initial: s),
  ),
  applicationExcelFetcherProvider.overrideWithValue(
    () async => const [1, 2, 3],
  ),
  applicationExcelSaverProvider.overrideWithValue((bytes) async {}),
  _listPreset.overrideWithValue(preset),
];

final applicationsScreenEntry = ScreenEntry(
  name: '지원서 관리 (S9-2a)',
  description:
      '임원이 지원서를 처리 대기, 합격, 불합격으로 나눠 보고, 이름이나 학번으로 찾고, 열어서 처리한다. 처리 대기 수와 전체 합격 입구가 위쪽에 있고, 전체 합격은 확인 시트에서 "N명이 합격하고 M명은 이미 부원이라 건너뛴다"를 알린다. 지원 접수 열기와 마감, 엑셀 내보내기도 여기에 있다',
  path: '/admin/applications',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          ApplicationsPage(preset: ref.watch(_listPreset)),
    ),
  ),
  states: [
    ScreenState(
      '처리 대기 기본 (이미 부원 2명 포함)',
      overrides: _listOverrides(_ready(_items)),
    ),
    ScreenState(
      '상태 숫자가 세 자리 (대기 128, 합격 100, 불합격 123)',
      overrides: _listOverrides(
        _ready([
          for (var i = 1; i <= 351; i++)
            _app(
              i,
              '지원자$i',
              '${2026200000 + i}',
              status: i <= 128
                  ? ApplicationStatus.pending
                  : i <= 228
                  ? ApplicationStatus.accepted
                  : ApplicationStatus.rejected,
            ),
        ]),
      ),
    ),
    ScreenState(
      '합격 탭',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(filter: ApplicationStatus.accepted),
      ),
    ),
    ScreenState(
      '불합격 탭',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(filter: ApplicationStatus.rejected),
      ),
    ),
    ScreenState(
      '이름 검색 결과',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(query: '서'),
      ),
    ),
    ScreenState(
      '검색 결과 없음',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(query: '없는이름'),
      ),
    ),
    ScreenState('빈 목록 (지원서 없음)', overrides: _listOverrides(_ready(const []))),
    ScreenState(
      '처리 대기 없음',
      overrides: _listOverrides(
        _ready(_items.where((a) => !a.isPending).toList()),
      ),
    ),
    ScreenState(
      '처리 대기가 모두 이미 부원 (전체 합격 불가)',
      overrides: _listOverrides(
        _ready([
          _app(2, '이도윤', '2026101002', member: true),
          _app(5, '정우진', '2026101005', member: true),
        ]),
      ),
    ),
    ScreenState(
      '지원 접수 꺼짐 (INACTIVE, 기간 없음)',
      overrides: _listOverrides(_ready(_items, formOpen: false)),
    ),
    ScreenState(
      '지원 접수 꺼짐 (INACTIVE, 기간 저장됨)',
      overrides: _listOverrides(
        _ready(
          _items,
          formOpen: false,
          formAvailability: FormAvailability.inactive,
          formPeriod: FormPeriod(
            start: DateTime(2026, 12, 20),
            end: DateTime(2026, 12, 26),
          ),
        ),
      ),
    ),
    ScreenState(
      '지원 접수 예정 (NOT_STARTED, 토글 켜짐)',
      overrides: _listOverrides(
        _ready(
          _items,
          formOpen: true,
          formAvailability: FormAvailability.notStarted,
          formPeriod: FormPeriod(
            start: DateTime(2026, 12, 20),
            end: DateTime(2026, 12, 26),
          ),
        ),
      ),
    ),
    ScreenState(
      '지원 접수 종료 (ENDED, 토글 꺼진 모양)',
      overrides: _listOverrides(
        _ready(
          _items,
          formOpen: true,
          formAvailability: FormAvailability.ended,
          formPeriod: FormPeriod(
            start: DateTime(2026, 12, 1),
            end: DateTime(2026, 12, 10),
          ),
        ),
      ),
    ),
    ScreenState(
      '접수 끄기 확인 시트 (접수 중)',
      overrides: _listOverrides(
        _ready(
          _items,
          formAvailability: FormAvailability.open,
          formPeriod: FormPeriod(
            start: DateTime(2026, 12, 1),
            end: DateTime(2026, 12, 26),
          ),
        ),
        preset: const ApplicationsPreset(openForm: 'close'),
      ),
    ),
    ScreenState(
      '언제까지 더 받을까요? 시트 (접수 종료)',
      overrides: _listOverrides(
        _ready(
          _items,
          formAvailability: FormAvailability.ended,
          formPeriod: FormPeriod(
            start: DateTime(2026, 12, 1),
            end: DateTime(2026, 12, 10),
          ),
          formServerToday: DateTime(2026, 12, 16),
        ),
        preset: const ApplicationsPreset(openForm: 'reopen'),
      ),
    ),
    ScreenState(
      '지원 접수 상태를 확인하지 못함',
      overrides: _listOverrides(
        _ready(_items, formOpen: null, formStatus: FormStatus.failed),
      ),
    ),
    ScreenState('불러오는 중', overrides: _listOverrides(const ApplicationsState())),
    ScreenState(
      '불러오기 실패',
      overrides: _listOverrides(
        const ApplicationsState(phase: ListPhase.failed),
      ),
    ),
    ScreenState(
      '전체 합격 처리 중 (단추 잠김)',
      overrides: _listOverrides(_ready(_items, acceptingAll: true)),
    ),
    ScreenState(
      '전체 합격 처리됐는지 모름 (다시 실행 막힘)',
      overrides: _listOverrides(_ready(_items, needsRecheck: true)),
    ),
    ScreenState(
      '전체 합격 확인 시트 (건너뜀 있음)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(openAcceptAll: true),
      ),
    ),
    ScreenState(
      '전체 합격 확인 시트 (건너뜀 없음)',
      overrides: _listOverrides(
        _ready([
          for (final a in _items)
            if (!a.blockedByMember) a,
        ]),
        preset: const ApplicationsPreset(openAcceptAll: true),
      ),
    ),
    ScreenState(
      '전체 합격 결과 (건너뜀 있음)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          result: AcceptAllResult(
            accepted: 5,
            skipped: 2,
            skippedAlreadyMember: 2,
            skippedApplicationIds: [2, 5],
          ),
        ),
      ),
    ),
    ScreenState(
      '전체 합격 결과 (이미 부원 2명과 탈퇴한 지원자 1명 건너뜀)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          result: AcceptAllResult(
            accepted: 5,
            skipped: 3,
            skippedAlreadyMember: 2,
            skippedAnonymized: 1,
            skippedApplicationIds: [2, 5, 9],
          ),
        ),
      ),
    ),
    ScreenState(
      '전체 합격 결과 (탈퇴한 지원자 2명만 건너뜀)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          result: AcceptAllResult(
            accepted: 4,
            skipped: 2,
            skippedAlreadyMember: 0,
            skippedAnonymized: 2,
          ),
        ),
      ),
    ),
    ScreenState(
      '전체 합격 결과 (건너뜀 없음)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          result: AcceptAllResult(
            accepted: 7,
            skipped: 0,
            skippedAlreadyMember: 0,
          ),
        ),
      ),
    ),
    ScreenState(
      '전체 합격 결과 (확인할 때와 숫자가 다름)',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          result: AcceptAllResult(
            accepted: 4,
            skipped: 3,
            skippedAlreadyMember: 3,
          ),
        ),
      ),
    ),
    ScreenState(
      '전체 합격 실패 안내',
      overrides: _listOverrides(
        _ready(_items),
        preset: const ApplicationsPreset(
          snack:
              '전체 합격이 끝났는지 알 수 없었어요. 서버의 현재 목록을 다시 받았어요. 처리 대기는 7명이에요. 확인한 뒤에 다시 시도해 주세요.',
        ),
      ),
    ),
  ],
);

// ---------------------------------------------------------------- 상세

final _reviewPreset = Provider<ApplicationReviewPreset?>((ref) => null);

ApplicationDetailState _detail(
  ApplicationRecord r, {
  bool acting = false,
  DetailPhase phase = DetailPhase.ready,
}) => ApplicationDetailState(phase: phase, record: r, acting: acting);

List<Override> _reviewOverrides(
  ApplicationDetailState s, {
  ApplicationReviewPreset? preset,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  applicationDetailProvider.overrideWith(
    (ref, id) => FakeApplicationDetailNotifier(id, initial: s),
  ),
  _reviewPreset.overrideWithValue(preset),
];

final applicationReviewScreenEntry = ScreenEntry(
  name: '지원서 상세 (S9-2a)',
  description:
      '지원자 정보, 질문 답변, 임원 메모, 현재 상태에 맞는 처리 단추. 합격, 불합격, 불합격 취소는 영향을 알리는 확인 시트를 거친다. 이미 부원이면 합격이 막히고 이유가 보인다. 메모를 쓰는 중에 나가면 확인을 받는다',
  path: '/admin/application',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => ApplicationReviewPage(
        applicationId: 1,
        preset: ref.watch(_reviewPreset),
      ),
    ),
  ),
  states: [
    ScreenState(
      '처리 대기',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers, memos: _memos)),
      ),
    ),
    ScreenState(
      '처리 대기 (메모와 답변 없음)',
      overrides: _reviewOverrides(_detail(_app(1, '김서연', '2026101001'))),
    ),
    ScreenState(
      '합격',
      overrides: _reviewOverrides(
        _detail(
          _app(
            8,
            '강민준',
            '2026101008',
            status: ApplicationStatus.accepted,
            member: true,
            answers: _answers,
          ),
        ),
      ),
    ),
    ScreenState(
      '불합격',
      overrides: _reviewOverrides(
        _detail(
          _app(
            11,
            '임수아',
            '2026101011',
            status: ApplicationStatus.rejected,
            answers: _answers,
            memos: _memos,
          ),
        ),
      ),
    ),
    ScreenState(
      '이미 부원이라 합격 막힘',
      overrides: _reviewOverrides(
        _detail(_app(2, '이도윤', '2026101002', member: true, answers: _answers)),
      ),
    ),
    ScreenState(
      '메모 입력 중',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers, memos: _memos)),
        preset: const ApplicationReviewPreset(
          memoText: '면접 때 라켓을 직접 가져온다고 했어요.',
        ),
      ),
    ),
    ScreenState(
      '합격 처리 중 (단추 잠김)',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers), acting: true),
      ),
    ),
    ScreenState(
      '합격 확인 시트',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers)),
        preset: const ApplicationReviewPreset(openConfirm: 'accept'),
      ),
    ),
    ScreenState(
      '합격 오류 안내 (탈퇴한 지원자, 409 APPLICATION_ANONYMIZED)',
      overrides: _reviewOverrides(
        _detail(_app(1, '탈퇴한 지원자', 'withdraw-app-1', answers: _answers)),
        preset: const ApplicationReviewPreset(snack: anonymizedAcceptMessage),
      ),
    ),
    ScreenState(
      '불합격 확인 시트',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers)),
        preset: const ApplicationReviewPreset(openConfirm: 'reject'),
      ),
    ),
    ScreenState(
      '불합격 취소 확인 시트',
      overrides: _reviewOverrides(
        _detail(
          _app(
            11,
            '임수아',
            '2026101011',
            status: ApplicationStatus.rejected,
            answers: _answers,
          ),
        ),
        preset: const ApplicationReviewPreset(openConfirm: 'cancelReject'),
      ),
    ),
    ScreenState(
      '이미 부원이라 서버가 막음 (409 안내)',
      overrides: _reviewOverrides(
        _detail(_app(2, '이도윤', '2026101002', member: true, answers: _answers)),
        preset: const ApplicationReviewPreset(snack: '이미 부원이라 합격시킬 수 없어요.'),
      ),
    ),
    ScreenState(
      '처리 실패 안내',
      overrides: _reviewOverrides(
        _detail(_app(1, '김서연', '2026101001', answers: _answers)),
        preset: const ApplicationReviewPreset(
          snack: '합격 처리하지 못했어요. 인터넷에 연결되지 않았어요. 연결을 확인해 주세요.',
        ),
      ),
    ),
    ScreenState(
      '불러오는 중',
      overrides: _reviewOverrides(const ApplicationDetailState()),
    ),
    ScreenState(
      '불러오기 실패',
      overrides: _reviewOverrides(
        const ApplicationDetailState(phase: DetailPhase.failed),
      ),
    ),
    ScreenState(
      '지원서를 찾을 수 없음 (404)',
      overrides: _reviewOverrides(
        const ApplicationDetailState(phase: DetailPhase.gone),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 메모를 쓴 임원',
      overrides: _reviewOverrides(
        _detail(
          _app(
            1,
            '김서연',
            '2026101001',
            answers: _answers,
            memos: const [
              ApplicationMemoItem(
                id: 1,
                adminName: galleryLongName,
                adminDistinctName: galleryLongDistinct,
                content: '1-3시 조를 원해요.',
                createdAt: '2026-12-05T10:30',
              ),
            ],
          ),
        ),
      ),
    ),
  ],
);
