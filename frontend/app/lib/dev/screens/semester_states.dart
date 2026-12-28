import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/groups/group_messages.dart';
import '../../features/groups/semester_models.dart';
import '../../features/groups/semester_page.dart';
import '../../features/groups/semester_provider.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/members/member_models.dart';
import '../../features/members/members_provider.dart';
import 'fake_auth.dart';
import 'fake_members.dart';
import 'fake_semester.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

const _groups = [
  MemberGroup(id: 1, label: '월 1-3시', dayOfWeek: 'MON', timeSlot: 'SLOT_13_15'),
  MemberGroup(id: 2, label: '화 3-5시', dayOfWeek: 'TUE', timeSlot: 'SLOT_15_17'),
  MemberGroup(id: 3, label: '수 1-3시', dayOfWeek: 'WED', timeSlot: 'SLOT_13_15'),
];

MemberSummary _m(int id, String name, {int? group}) => MemberSummary(
  id: id,
  name: name,
  studentNo: '2026${id.toString().padLeft(6, '0')}',
  status: 'ACTIVE',
  isAdmin: false,
  groupId: group,
);

MembersState _members({List<MemberGroup> groups = _groups}) => MembersState(
  phase: MembersPhase.ready,
  groups: groups,
  members: [
    _m(1, '기존 부원1', group: 1),
    _m(2, '기존 부원2', group: 1),
    _m(3, '기존 부원3', group: 1),
    _m(4, '기존 부원4', group: 2),
    _m(16, '이도윤'),
    _m(17, '최하린'),
  ],
);

DioException _http(int status, String code) => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.badResponse,
  response: Response(
    requestOptions: RequestOptions(path: '/x'),
    statusCode: status,
    data: {
      'error': {'code': code, 'message': '서버 문구'},
    },
  ),
);

DioException get _network => DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.connectionError,
);

final _preset = Provider<SemesterPreset?>((ref) => null);

SemesterState get _previewReady =>
    SemesterState(previewPhase: LoadPhase.ready, preview: samplePreview());

/// 자동 배정할 사람이 없고 배정 못 한 부원 둘만 있는 미리보기 (직접 정하기만 가능)
AssignmentPreview get _onlyUnassignedPreview => const AssignmentPreview(
  previewToken: 'token-2',
  basedOnMemberIds: [16, 17],
  assignments: [],
  unassigned: [
    PreviewUnassigned(userId: 16, name: '이도윤', reason: 'NO_AVAILABILITY'),
    PreviewUnassigned(userId: 17, name: '최하린', reason: 'NO_AVAILABILITY'),
  ],
  distribution: [
    PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
    PreviewDistribution(groupId: 2, label: '화 3-5시', count: 1),
    PreviewDistribution(groupId: 3, label: '수 1-3시', count: 0),
  ],
);

AssignmentPreview get _emptyPreview => const AssignmentPreview(
  previewToken: 'token-0',
  basedOnMemberIds: [],
  assignments: [],
  unassigned: [],
  distribution: [
    PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
    PreviewDistribution(groupId: 2, label: '화 3-5시', count: 1),
    PreviewDistribution(groupId: 3, label: '수 1-3시', count: 0),
  ],
);

List<Override> _o({
  SemesterState initial = const SemesterState(),
  FakeSemesterRemote? remote,
  SemesterPreset? preset,
  MembersState? members,
}) {
  final r = remote ?? FakeSemesterRemote(previewValue: samplePreview());
  return [
    authProvider.overrideWith(
      (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
    ),
    membersProvider.overrideWith(
      (ref) => FakeMembersNotifier(initial: members ?? _members()),
    ),
    semesterRemoteProvider.overrideWithValue(r),
    semesterProvider.overrideWith(
      (ref) => PresetSemesterNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(preset),
  ];
}

final _statusMixed = SemesterState(
  statusPhase: LoadPhase.ready,
  status: sampleStatus(),
);

final semesterScreenEntry = ScreenEntry(
  name: '새 학기 조 편성 (S10-2)',
  description:
      '한 페이지에 세 단계: 1 지난 학기 정리(서버 영향 요약을 보고 "초기화"를 입력해야 실행, 되돌릴 수 없음), 2 가능 요일 받기(설명만), 3 자동 배정(미리보기는 저장되지 않음 → 부원별 조 바꾸기 → 확정 시트의 체크). 배정 못 한 부원의 조는 미리보기에서 고르면 앱에만 담기고(취소 가능) 확정이 성공한 뒤에 한 명씩 저장된다. 확정 단추는 화면 아래에 떠 있는 바이다. 확정 뒤 완료 화면의 조 정하기는 바로 저장된다. 실기기에서는 쓰기(초기화, 확정, 조 정하기)를 누르지 말고 갤러리의 장면으로 확인한다',
  path: '/admin/semester',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => SemesterPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('처음 (미리보기 전)', overrides: _o()),
    ScreenState(
      '제출 현황: 불러오는 중',
      overrides: _o(
        initial: const SemesterState(statusPhase: LoadPhase.loading),
        remote: FakeSemesterRemote(hangStatus: true),
      ),
    ),
    ScreenState(
      '제출 현황: 미제출 2명 (제출 5명, 대상 7명)',
      overrides: _o(initial: _statusMixed),
    ),
    ScreenState(
      '제출 현황: 모든 부원이 냈어요',
      overrides: _o(
        initial: const SemesterState(
          statusPhase: LoadPhase.ready,
          status: AvailabilityStatus(
            targetCount: 7,
            submittedCount: 7,
            notSubmittedCount: 0,
            notSubmitted: [],
          ),
        ),
      ),
    ),
    ScreenState(
      '제출 현황: 대상이 없음',
      overrides: _o(
        initial: const SemesterState(
          statusPhase: LoadPhase.ready,
          status: AvailabilityStatus(
            targetCount: 0,
            submittedCount: 0,
            notSubmittedCount: 0,
            notSubmitted: [],
          ),
        ),
      ),
    ),
    ScreenState(
      '제출 현황: 불러오지 못함 (서버 미배포 404 등, 다른 기능은 그대로)',
      overrides: _o(
        initial: const SemesterState(statusPhase: LoadPhase.failed),
        remote: FakeSemesterRemote(statusError: _http(404, 'X')),
      ),
    ),
    ScreenState(
      '미제출 부원 시트 (이름을 누르면 부원 상세)',
      overrides: _o(
        initial: _statusMixed,
        preset: const SemesterPreset(openUnsubmitted: true),
      ),
    ),
    ScreenState(
      '조가 하나도 없음',
      overrides: _o(members: _members(groups: const [])),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 영향 불러오는 중',
      overrides: _o(
        remote: FakeSemesterRemote(hangSummary: true),
        preset: const SemesterPreset(openReset: true),
      ),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 영향 요약 (입력 전)',
      overrides: _o(preset: const SemesterPreset(openReset: true)),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 초기화 입력 완료 (단추 켜짐)',
      overrides: _o(
        preset: const SemesterPreset(openReset: true, resetText: '초기화'),
      ),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 지울 것이 없음',
      overrides: _o(
        remote: FakeSemesterRemote(
          summaryValue: const ResetSummary(
            releasedMemberCount: 0,
            availabilityCount: 0,
            leaderCount: 0,
            viceLeaderCount: 0,
          ),
        ),
        preset: const SemesterPreset(openReset: true),
      ),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 영향 불러오기 실패',
      overrides: _o(
        remote: FakeSemesterRemote(summaryError: _network),
        preset: const SemesterPreset(openReset: true),
      ),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 실행 실패 (서버 오류)',
      overrides: _o(
        remote: FakeSemesterRemote(resetError: _http(500, 'X')),
        preset: const SemesterPreset(
          openReset: true,
          resetText: '초기화',
          resetSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '새 학기 시작하기 시트: 실행 결과를 알 수 없음 (네트워크)',
      overrides: _o(
        remote: FakeSemesterRemote(resetError: _network),
        preset: const SemesterPreset(
          openReset: true,
          resetText: '초기화',
          resetSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '초기화 결과 (방금 정리했어요)',
      overrides: _o(
        initial: const SemesterState(
          lastReset: ResetResult(
            releasedCount: 120,
            availabilityDeletedCount: 300,
            leaderClearedCount: 8,
            viceLeaderClearedCount: 6,
          ),
        ),
      ),
    ),
    ScreenState(
      '초기화 직후: 학기 일정도 등록했나요? 안내',
      overrides: _o(
        initial: const SemesterState(
          lastReset: ResetResult(
            releasedCount: 120,
            availabilityDeletedCount: 300,
            leaderClearedCount: 8,
            viceLeaderClearedCount: 6,
          ),
        ),
        preset: const SemesterPreset(showScheduleHint: true),
      ),
    ),
    ScreenState(
      '미리보기 만드는 중',
      overrides: _o(
        initial: const SemesterState(previewPhase: LoadPhase.loading),
      ),
    ),
    ScreenState(
      '미리보기 만들기 실패',
      overrides: _o(
        initial: const SemesterState(previewPhase: LoadPhase.failed),
      ),
    ),
    ScreenState(
      '미리보기 (대상 7명, 배정 5명, 배정 못 함 2명)',
      overrides: _o(initial: _previewReady),
    ),
    ScreenState(
      '미리보기: 두 명의 조를 바꿈',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          edits: const {11: 1, 15: 1},
        ),
      ),
    ),
    ScreenState(
      '미리보기: 이름 검색 결과 없음',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(search: '없는이름'),
      ),
    ),
    ScreenState(
      '미리보기: 자동 배정할 부원이 없음',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: _emptyPreview,
        ),
      ),
    ),
    ScreenState(
      '확정하는 중 (직접 정한 부원 1명 포함, 떠 있는 바의 단추가 처리 중)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirming: true,
          direct: const [DirectAssignment(userId: 16, name: '이도윤', groupId: 3)],
        ),
      ),
    ),
    ScreenState(
      '확정 완료: 자동 배정 5명, 직접 정함 1명',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 6,
          confirmedAuto: 5,
          confirmedDirect: 1,
          leftover: [samplePreview().unassigned.last],
        ),
      ),
    ),
    ScreenState(
      '확정 완료: 직접 정한 부원 1명을 저장하지 못함 (활동 중이 아님)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
          confirmedAuto: 5,
          confirmedDirect: 0,
          leftover: samplePreview().unassigned,
          saveFailedIds: const {16},
          saveFailKind: GroupErrorKind.notActive,
        ),
      ),
    ),
    ScreenState(
      '확정 완료: 직접 정한 부원 저장 결과를 알 수 없음 (네트워크)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
          confirmedAuto: 5,
          confirmedDirect: 0,
          leftover: samplePreview().unassigned,
          saveFailedIds: const {16},
          saveFailKind: GroupErrorKind.unknownOutcome,
        ),
      ),
    ),
    ScreenState(
      '직접 정한 부원의 조 정하기 시트 (정한 조 취소 단추)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          direct: const [DirectAssignment(userId: 16, name: '이도윤', groupId: 3)],
        ),
        preset: const SemesterPreset(openManualFor: 16),
      ),
    ),
    ScreenState(
      '미리보기: 직접 정한 부원 1명 (직접 정함 영역, 요약 숫자 반영)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          direct: const [DirectAssignment(userId: 16, name: '이도윤', groupId: 3)],
        ),
      ),
    ),
    ScreenState(
      '미리보기: 배정 0명, 직접 정함만 (확정 단추 없음)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: _onlyUnassignedPreview,
          direct: const [DirectAssignment(userId: 16, name: '이도윤', groupId: 3)],
        ),
      ),
    ),
    ScreenState(
      '미리보기: 검색이 배정 못 한 부원에도 걸림 (이도윤)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(search: '이도윤'),
      ),
    ),
    ScreenState(
      '조 정하기 시트 (미리보기 중, 확정 전에도 바로 저장)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(openManualFor: 16),
      ),
    ),
    ScreenState(
      '직접 배정 오류: 활동 중이 아닌 부원 (화면 안 문구)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          manualError: GroupErrorKind.notActive,
        ),
      ),
    ),
    ScreenState(
      '직접 배정 오류: 결과를 알 수 없음 (네트워크)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          manualError: GroupErrorKind.unknownOutcome,
        ),
      ),
    ),
    ScreenState(
      '조 바꾸기 시트 (가능한 조 3개)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(openChangeFor: 11),
      ),
    ),
    ScreenState(
      '조 바꾸기 시트 (가능한 조가 하나뿐)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(openChangeFor: 13),
      ),
    ),
    ScreenState(
      '확정 확인 시트 (체크 전, 단추 꺼짐)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(openConfirm: 'confirm'),
      ),
    ),
    ScreenState(
      '확정 확인 시트 (체크 후, 단추 켜짐)',
      overrides: _o(
        initial: _previewReady,
        preset: const SemesterPreset(openConfirm: 'confirmChecked'),
      ),
    ),
    ScreenState(
      '확정 오류: 대상이 바뀜 (409)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmError: GroupErrorKind.conflict,
        ),
      ),
    ),
    ScreenState(
      '확정 오류: 배정 내용이 맞지 않음 (400)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmError: GroupErrorKind.invalid,
        ),
      ),
    ),
    ScreenState(
      '확정 오류: 부원이나 조를 찾을 수 없음 (404)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmError: GroupErrorKind.notFound,
        ),
      ),
    ),
    ScreenState(
      '확정 오류: 결과를 알 수 없음 (네트워크)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmError: GroupErrorKind.unknownOutcome,
        ),
      ),
    ),
    ScreenState(
      '확정 완료 (조가 없는 부원 2명)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
          leftover: samplePreview().unassigned,
        ),
      ),
    ),
    ScreenState(
      '확정 완료 (조가 없는 부원 없음)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
        ),
      ),
    ),
    ScreenState(
      '조 정하기 시트 (확정 뒤, 모든 조와 현재 인원)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
          leftover: samplePreview().unassigned,
        ),
        preset: const SemesterPreset(openManualFor: 16),
      ),
    ),
    ScreenState(
      '조 정하기 오류: 활동 중이 아닌 부원 (409)',
      overrides: _o(
        initial: SemesterState(
          previewPhase: LoadPhase.ready,
          preview: samplePreview(),
          confirmedCount: 5,
          leftover: samplePreview().unassigned,
        ),
        preset: const SemesterPreset(snack: GroupMessages.notActiveAssign),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 가능 요일 미제출 시트',
      overrides: _o(
        initial: const SemesterState(
          statusPhase: LoadPhase.ready,
          status: AvailabilityStatus(
            targetCount: 7,
            submittedCount: 6,
            notSubmittedCount: 1,
            notSubmitted: [
              NotSubmittedMember(
                userId: 16,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
              ),
            ],
          ),
        ),
        preset: const SemesterPreset(openUnsubmitted: true),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 미리보기의 배정',
      overrides: _o(
        initial: const SemesterState(
          previewPhase: LoadPhase.ready,
          preview: AssignmentPreview(
            previewToken: 'token-3',
            basedOnMemberIds: [15],
            assignments: [
              PreviewAssignment(
                userId: 15,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
                assignedGroupId: 3,
                availableGroupIds: [1, 3],
              ),
            ],
            unassigned: [],
            distribution: [
              PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
              PreviewDistribution(groupId: 2, label: '화 3-5시', count: 1),
              PreviewDistribution(groupId: 3, label: '수 1-3시', count: 1),
            ],
          ),
        ),
      ),
    ),
    for (final direct in [false, true])
      ScreenState(
        '$galleryDistinctLabel: ${direct ? '직접 정한 부원' : '배정하지 못한 부원'}',
        overrides: _o(
          initial: SemesterState(
            previewPhase: LoadPhase.ready,
            preview: const AssignmentPreview(
              previewToken: 'token-4',
              basedOnMemberIds: [16],
              assignments: [],
              unassigned: [
                PreviewUnassigned(
                  userId: 16,
                  name: galleryLongName,
                  distinctName: galleryLongDistinct,
                  reason: 'NO_AVAILABILITY',
                ),
              ],
              distribution: [
                PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
                PreviewDistribution(groupId: 2, label: '화 3-5시', count: 1),
                PreviewDistribution(groupId: 3, label: '수 1-3시', count: 0),
              ],
            ),
            direct: [
              if (direct)
                const DirectAssignment(
                  userId: 16,
                  name: galleryLongName,
                  distinctName: galleryLongDistinct,
                  groupId: 3,
                ),
            ],
          ),
        ),
      ),
  ],
);
