/// 새 디자인(SmashTheme, 컴포넌트)으로 옮긴 화면 파일. 화면을 옮길 때마다(S단계) 여기에 더한다.
/// 소스 스캔 지킴이(날 Text 금지, 옛 색 금지, 문구 규칙)가 이 목록을 함께 쓴다.
const migratedScreens = <String>[
  'lib/features/auth/page/login_page.dart', // S1a
  'lib/features/auth/page/signup_page.dart', // S1b
  'lib/features/home/page/home_page.dart', // S2b 홈 셸 (S5: 일정 탭만 살려 두고 숨긴다)
  'lib/features/home/page/home_tab_view.dart', // S3b-1 홈 탭 내용
  'lib/features/home/page/carryover_sheet.dart', // S3b-2 이월 시트
  'lib/features/home/page/travel_sheet.dart', // S3b-2 이동 방법 시트
  'lib/features/home/page/home_transport_group.dart', // S3b-2 활동 카드 안의 호차 영역
  'lib/features/home/page/home_need_group_notice.dart', // S3b-1 조 미배정 안내 카드
  'lib/features/home/widget/home_activity_card.dart', // S3b-1 활동 카드
  'lib/features/home/widget/home_poll_card.dart', // D4 홈 투표 카드와 "진행 중인 투표" 구역 (최신 2개와 더 보기)
  'lib/features/home/activity_failure.dart', // S3b-1 활동 응답 실패 문구
  'lib/features/home/page/admin_menu_page.dart', // S2b 운영 탭
  'lib/features/home/page/profile_page.dart', // S6 내 정보 탭 (요약 카드, 알림 설정, 계정, 탈퇴)
  'lib/features/home/page/profile_sheets.dart', // S6 비밀번호 변경과 탈퇴 시트
  'lib/features/home/page/poll_list_page.dart', // S4 투표 목록
  'lib/features/home/page/poll_detail_page.dart', // S4 투표 상세
  'lib/features/home/page/poll_create_page.dart', // S4 투표 만들기
  'lib/features/home/page/poll_result_sheet.dart', // S4 투표 결과 시트
  'lib/features/home/page/poll_voters_sheet.dart', // S4 수정 투표자 시트
  'lib/features/home/page/poll_widgets.dart', // S4 투표 화면이 같이 쓰는 배지와 문구
  'lib/features/home/page/schedule_tab.dart', // S3a-1 일정 탭의 달력 | 투표 전환 (S5: 둘 다 새 화면)
  'lib/features/home/page/schedule_calendar_view.dart', // S5 일정 탭의 달력
  'lib/features/home/page/schedule_event_sheet.dart', // S5 행사 추가 시트 (S2c: 입력 중 보호)
  'lib/features/settlement/settlement_page.dart', // S3c 택시 정산 화면
  'lib/features/settlement/settlement_create_form.dart', // S3c 정산 등록과 확인 시트
  'lib/features/settlement/settlement_views.dart', // S3c 결제자 화면과 탑승자 화면
  'lib/features/settlement/settlement_widgets.dart', // S3c 정산 화면이 같이 쓰는 부품
  'lib/features/settlement/settlement_math.dart', // S3c 금액 계산, 검증 문구
  'lib/features/settlement/settlement_toss.dart', // S3c 토스 송금 주소와 열기 실패 안내
  'lib/features/transport/assign_page.dart', // S8-1 호차 배정
  'lib/features/home/page/participation_sheet.dart', // S8-1b 참여 현황 시트
  'lib/features/home/model/participation_sheet_model.dart', // S8-1b 응답 종류 이름과 이동 방법 말
  'lib/features/transport/assign_widgets.dart', // S8-1 호차 배정
  'lib/features/transport/assign_sheets.dart', // S8-1 호차 배정
  'lib/features/transport/assign_model.dart', // S8-1 호차 배정
  'lib/features/transport/assign_provider.dart', // S8-1 호차 배정
  'lib/features/push/push_state.dart', // S2c 알림 이동의 안내 문구
  'lib/features/home/schedule_calendar_text.dart', // S5 달력의 문구와 표시 모양
  'lib/features/activity_admin/activity_day_page.dart', // S9-1 날짜별 활동 관리
  'lib/features/activity_admin/activity_day_model.dart', // S9-1 날짜 계산과 표시
  'lib/features/activity_admin/activity_day_provider.dart', // S9-1 날짜별 활동 관리 상태
  'lib/features/activity_admin/activity_confirm_sheet.dart', // S9-1 취소, 전환, 삭제 확인 시트
  'lib/features/activity_admin/activity_photos_page.dart', // S9-1 활동 사진과 크게 보기
  'lib/features/activity_admin/activity_photos_provider.dart', // S9-1 활동 사진 상태
  'lib/features/activity_admin/attendance_page.dart', // S9-1 출석 현황
  'lib/features/activity_admin/attendance_provider.dart', // S9-1 출석 현황 상태
  'lib/features/applications/applications_page.dart', // S9-2a 지원서 목록
  'lib/features/applications/application_detail_page.dart', // S9-2a 지원서 상세
  'lib/features/applications/application_widgets.dart', // S9-2a 상태 알약과 확인 시트 문구
  'lib/features/applications/application_models.dart', // S9-2a 지원서 모델
  'lib/features/applications/applications_provider.dart', // S9-2a 지원서 목록 상태
  'lib/features/applications/application_detail_provider.dart', // S9-2a 지원서 상세 상태
  'lib/features/waiting_members/waiting_members_page.dart', // S9-2b 가입 대기 관리
  'lib/features/waiting_members/waiting_register_sheet.dart', // S9-2b 한 명 직접 등록 시트
  'lib/features/waiting_members/waiting_member_widgets.dart', // S9-2b 상태 알약과 확인 시트 문구
  'lib/features/waiting_members/waiting_member_models.dart', // S9-2b 가입 대기 모델
  'lib/features/waiting_members/waiting_members_provider.dart', // S9-2b 가입 대기 상태
  'lib/features/members/members_page.dart', // S10-1 부원 목록
  'lib/features/members/member_detail_page.dart', // S10-1 부원 상세
  'lib/features/members/member_sheets.dart', // S10-1 정보 수정, 조 고르기, 삭제 확인 시트
  'lib/features/members/member_widgets.dart', // S10-1 임원과 조 알약, 확인 시트 문구
  'lib/features/members/member_models.dart', // S10-1 부원 모델과 필터
  'lib/features/members/members_provider.dart', // S10-1 부원 목록 상태
  'lib/features/members/member_detail_provider.dart', // S10-1 부원 상세 상태와 처리
  'lib/features/members/member_messages.dart', // S10-1 오류 코드별 안내 문구
  'lib/features/groups/groups_page.dart', // S10-2 조 관리 목록
  'lib/features/groups/group_detail_page.dart', // S10-2 조 상세
  'lib/features/groups/group_sheets.dart', // S10-2 조 만들기, 조장 고르기 시트와 확인 문구
  'lib/features/groups/group_models.dart', // S10-2 조 요약 계산
  'lib/features/groups/groups_provider.dart', // S10-2 조 관리 쓰기
  'lib/features/groups/group_messages.dart', // S10-2 오류 코드별 안내 문구
  'lib/features/groups/semester_page.dart', // S10-2 새 학기 조 편성
  'lib/features/groups/semester_sheets.dart', // S10-2 초기화, 확정, 조 고르기 시트
  'lib/features/availability/availability_page.dart', // S10-3 가능 요일 제출 화면
  'lib/features/availability/availability_messages.dart', // S10-3 가능 요일 문구와 오류 종류
  'lib/features/availability/availability_provider.dart', // S10-3 가능 요일 화면과 홈 카드의 상태
  'lib/features/availability/availability_remote.dart', // S10-3 가능 요일 서버 호출
  'lib/features/groups/roster_page.dart', // S10-2 후속 조 편성표 화면
  'lib/features/groups/roster_models.dart', // S10-2 후속 조 편성표 계산
  'lib/features/groups/semester_models.dart', // S10-2 초기화 요약과 미리보기 모델
  'lib/features/groups/semester_provider.dart', // S10-2 새 학기 조 편성 상태와 서버 호출
  'lib/features/applications/form_accept_status.dart', // S9-3 접수 상태 세 가지와 안내 문구
  'lib/features/application_form/application_form_manage_page.dart', // S9-3 지원서 양식 관리
  'lib/features/application_form/form_sheets.dart', // S9-3 질문 추가, 기간, 새 양식 시트
  'lib/features/application_form/form_widgets.dart', // S9-3 상태 알약과 주소 시트
  'lib/features/application_form/form_models.dart', // S9-3 양식 모델
  'lib/features/application_form/form_provider.dart', // S9-3 양식 상태
  'lib/features/schedule_admin/schedule_admin_page.dart', // S11a 정규활동 요일 화면
  'lib/features/schedule_admin/schedule_sheets.dart', // S11a 끄기 확인 시트
  'lib/features/schedule_admin/schedule_models.dart', // S11a 칸 모델과 표기
  'lib/features/schedule_admin/schedule_messages.dart', // S11a 문구와 오류 종류
  'lib/features/schedule_admin/schedule_provider.dart', // S11a 상태와 저장
  'lib/features/schedule_admin/schedule_remote.dart', // S11a 서버 호출
  'lib/features/free_period_admin/free_period_page.dart', // S11a 자유활동 기간 화면
  'lib/features/free_period_admin/free_period_sheets.dart', // S11a 기간 추가, 수정, 지난 기간, 삭제 확인 시트
  'lib/features/free_period_admin/free_period_models.dart', // S11a 기간 분류, 겹침, 사전 검사
  'lib/features/free_period_admin/free_period_messages.dart', // S11a 문구와 오류 종류
  'lib/features/free_period_admin/free_period_provider.dart', // S11a 상태와 쓰기
  'lib/features/free_period_admin/free_period_remote.dart', // S11a 서버 호출
  'lib/features/invite_code_admin/invite_code_page.dart', // S11b 가입코드 화면
  'lib/features/invite_code_admin/invite_code_sheets.dart', // S11b 다시 만들기 확인 시트
  'lib/features/invite_code_admin/invite_code_models.dart', // S11b 코드 모델, 끊어 보기, 읽기
  'lib/features/invite_code_admin/invite_code_messages.dart', // S11b 문구와 오류 종류
  'lib/features/invite_code_admin/invite_code_provider.dart', // S11b 상태와 쓰기
  'lib/features/invite_code_admin/invite_code_remote.dart', // S11b 서버 호출
  'lib/features/semester_admin/semester_admin_page.dart', // S12-1 학기 일정 화면
  'lib/features/semester_admin/semester_admin_sheets.dart', // S12-1 학기 추가, 수정, 삭제 확인 시트
  'lib/features/semester_admin/semester_admin_models.dart', // S12-1 학기 분류, 겹침, 사전 검사
  'lib/features/semester_admin/semester_admin_messages.dart', // S12-1 문구와 오류 종류, 홈 방학 문구
  'lib/features/semester_admin/semester_admin_provider.dart', // S12-1 상태와 쓰기
  'lib/features/semester_admin/semester_admin_remote.dart', // S12-1 서버 호출
  'lib/features/dues_member/dues_member_card.dart', // S13-A 홈 회비 카드
  'lib/features/dues_member/dues_member_section.dart', // S13-A 홈 회비 구역
  'lib/features/dues_member/dues_member_sheets.dart', // S13-A 송금했어요 확인 시트
  'lib/features/dues_member/dues_history_page.dart', // S13-A 내 정보 회비 내역
  'lib/features/dues_member/dues_member_messages.dart', // S13-A 문구와 오류 종류
  'lib/features/dues_member/dues_member_models.dart', // S13-A 서버 모델
  'lib/features/dues_member/dues_member_provider.dart', // S13-A 상태와 쓰기
  'lib/features/dues_member/dues_member_remote.dart', // S13-A 서버 호출
  'lib/core/format/bank_names.dart', // S13-A 은행 이름 목록과 토스 값 변환
  'lib/features/semester_admin/semester_current.dart', // S12-1 홈 방학 안내가 받는 학기 정보
  'lib/features/dues_admin/dues_admin_page.dart', // S13-B1 회비 관리 첫 화면
  'lib/features/dues_admin/dues_round_page.dart', // S13-B1 회차 상세
  'lib/features/dues_admin/dues_round_form_page.dart', // S13-B1 회차 만들기와 수정
  'lib/features/dues_admin/dues_round_form.dart', // S13-B1 만들기 입력값과 미리보기
  'lib/features/dues_admin/dues_accounts_page.dart', // S13-B1 조 계좌 화면
  'lib/features/dues_admin/dues_account_sheet.dart', // S13-B1 조 계좌 입력 시트
  'lib/features/dues_admin/dues_admin_widgets.dart', // S13-B1 공통 조각과 확인 시트
  'lib/features/dues_admin/dues_admin_messages.dart', // S13-B1 문구와 오류 종류
  'lib/features/dues_admin/dues_admin_models.dart', // S13-B1 서버 모델과 입력 규칙
  'lib/features/dues_admin/dues_admin_provider.dart', // S13-B1 상태와 쓰기
  'lib/features/dues_admin/dues_admin_remote.dart', // S13-B1 서버 호출
  'lib/features/dues_admin/dues_check_page.dart', // S13-B2 납부 확인
  'lib/features/dues_admin/dues_check_provider.dart', // S13-B2 체크와 독촉 상태
  'lib/features/dues_admin/dues_next_round_card.dart', // S13-B2 임원 홈의 다음 회비 기간 카드
  'lib/features/home/schedule_calendar_text.dart', // S14 일정 요약 문구
  'lib/features/home/model/guarantee_period.dart', // S14 보장 기간과 부르는 말
];
