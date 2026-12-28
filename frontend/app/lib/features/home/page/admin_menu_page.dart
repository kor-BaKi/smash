import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/tokens.dart';
import '../../application_form/application_form_manage_page.dart';
import '../../dues_admin/dues_admin_page.dart';
import '../../free_period_admin/free_period_page.dart';
import '../../semester_admin/semester_admin_page.dart';
import '../../invite_code_admin/invite_code_page.dart';
import '../../schedule_admin/schedule_admin_page.dart';
import '../../groups/groups_page.dart';
import '../../groups/semester_page.dart';
import '../../members/members_page.dart';
import '../../activity_admin/activity_day_page.dart';
import '../../applications/applications_page.dart';
import '../../activity_admin/attendance_page.dart';
import '../../transport/assign_page.dart';
import 'poll_list_page.dart';

/// 운영 메뉴의 항목 하나. 누르면 [builder]가 만드는 (아직 옛 디자인인) 화면이 위에 쌓인다.
class AdminMenuItem {
  const AdminMenuItem({
    required this.icon,
    required this.label,
    required this.builder,
    this.description,
  });

  final IconData icon;
  final String label;
  final WidgetBuilder builder;

  /// 항목 아래에 보이는 한 줄 설명. 연결된 화면이 실제로 하는 일만 적는다 (운영 메뉴의 실제 항목은 모두 갖는다)
  final String? description;
}

class AdminMenuSection {
  const AdminMenuSection({required this.title, required this.items});

  final String title;
  final List<AdminMenuItem> items;
}

/// 운영 메뉴: 쓰는 때에 따라 3구역, 항목 14개 (예전 왼쪽 위 메뉴의 기능 10개가 하나도 빠지지 않고, "호차 배정", "새 학기 조 편성", "학기 일정", "투표 관리"가 더해졌다).
///
/// - **평소 관리**: 매주 또는 수시로 여는 것 (회비 확인, 출석, 그날 활동, 호차, 자유활동 기간, 부원과 조, 투표)
/// - **부원 모집**: 모집 철에 여는 것 (지원서, 지원서 양식, 가입코드)
/// - **학기 준비**: 학기가 바뀔 때 한 번 하는 것 (학기 일정, 정규활동 요일, 새 학기 조 편성). 위에서 아래가 하는 순서다
///
/// 항목 이름은 연결된 화면의 이름을 따르되 "정규활동 일정"만 "정규활동 요일"로 바꿨다(화면 안의 제목은 운영 화면을 옮기는 S8에서 함께 바꾼다).
/// 설명은 각 화면이 실제로 하는 일을 코드에서 확인해서 적었다 (`admin_menu_page_test`의 설명 목록과 화면 기능 근거 주석 참고).
final List<AdminMenuSection> adminMenuSections = [
  AdminMenuSection(
    title: '평소 관리',
    items: [
      AdminMenuItem(
        icon: Icons.wallet_outlined,
        label: '회비 관리',
        // dues_admin_page(새 화면): 회차 목록, 회차 만들기와 수정과 삭제, 조 계좌
        description: '회비 회차와 조 계좌를 관리해요',
        builder: (_) => const DuesAdminPage(),
      ),
      AdminMenuItem(
        icon: Icons.fact_check_outlined,
        label: '출석 현황',
        // attendance_page(새 화면): 기간 고르기 + 조별 현황 / 미달 / 타조참
        description: '조별 출석과 미달자를 봐요',
        builder: (_) => const AttendanceStatusPage(),
      ),
      AdminMenuItem(
        icon: Icons.event_note_outlined,
        label: '날짜별 활동 관리',
        // activity_day_page(새 화면): 날짜 옮기기, 활동 취소/복구, 정규활동 <-> 자유활동 전환(확인 시트), 사진(ActivityPhotosPage), 호차 배정 입구
        description: '활동을 바꾸고 사진을 올려요',
        builder: (_) => const ActivityDayPage(),
      ),
      AdminMenuItem(
        icon: Icons.local_taxi_outlined,
        label: '호차 배정',
        // transport_assign_page(새 화면): 오늘 활동의 호차를 사람을 눌러 넣고 빼서 정하고, 저장하거나 전체 초기화
        description: '활동 당일 호차를 나눠요',
        builder: (_) => const TransportAssignPage(),
      ),
      AdminMenuItem(
        icon: Icons.sports_tennis_outlined,
        label: '자유활동 기간 설정',
        // free_period_page(새 화면, free_period_admin): 진행 중/예정/지난 기간 목록, 기간 추가와 수정과 삭제
        description: '자유활동 기간을 추가하고 고치고 지워요',
        builder: (_) => const FreePeriodAdminPage(),
      ),
      AdminMenuItem(
        icon: Icons.manage_accounts_outlined,
        label: '부원 관리',
        // members_page(새 화면, S10-1): 활동 중인 부원 목록(이름·학번 검색, 임원/미배정/조별 필터) → 상세(복사와 전화 걸기, 정보 수정, 조 바꾸기, 권한 바꾸기, 개인 메모, 부원 삭제)
        description: '부원을 찾아 정보와 조, 권한을 관리해요',
        builder: (_) => const MembersPage(),
      ),
      AdminMenuItem(
        icon: Icons.groups_outlined,
        label: '조 관리',
        // groups_page(새 화면, S10-2): 조 목록(조장, 부조장, 인원) → 조 상세(조장/부조장 지정·해제, 조원 목록, 조에서 빼기), 조 만들기
        description: '조를 만들고 조장과 조원을 관리해요',
        builder: (_) => const GroupsPage(),
      ),
      AdminMenuItem(
        icon: Icons.how_to_vote_outlined,
        label: '투표 관리',
        // poll_list_page: 진행 중/마감된 투표 목록, 임원의 투표 만들기, 투표 상세의 투표 종료
        description: '투표를 만들고 결과를 봐요',
        builder: (_) => const PollListPage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '부원 모집',
    items: [
      AdminMenuItem(
        icon: Icons.assignment_outlined,
        label: '지원서 관리',
        // applications_page(새 화면): 처리 대기 / 합격 / 불합격 전환, 이름 또는 학번 검색, 전체 합격(확인 시트), 엑셀 내보내기, 지원 접수 열기와 마감
        description: '지원서를 보고 합격을 정해요',
        builder: (_) => const ApplicationsPage(),
      ),
      AdminMenuItem(
        icon: Icons.edit_note_outlined,
        label: '지원서 양식 관리',
        // application_form_manage_page(새 화면): 지금 양식 상태와 지원 접수 스위치, 지원 주소 복사와 QR, 질문 추가/지우기/위아래 옮기기, 지원 기간 안내, 새 양식 만들기(이전 질문 복사)
        description: '지원서 질문과 기간을 정해요',
        builder: (_) => const ApplicationFormManagePage(),
      ),
      AdminMenuItem(
        icon: Icons.key_outlined,
        label: '가입코드 관리',
        // invite_code_admin(새 화면): 가입코드 가림/보기와 복사, 사용 중/꺼짐 상태와 스위치, 처음 만들기와 확인 시트를 거친 다시 만들기
        description: '가입코드를 발급하고 켜고 꺼요',
        builder: (_) => const InviteCodeAdminPage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '학기 준비',
    items: [
      AdminMenuItem(
        icon: Icons.school_outlined,
        label: '학기 일정',
        // semester_admin_page(새 화면): 진행 중/예정/지난 학기 목록, 학기 추가와 수정과 삭제(지난 학기는 보기만). 서버가 이 기간에만 활동 투표를 올린다
        description: '학기 시작일과 종강일을 정해요. 이 기간에만 활동 투표가 올라와요',
        builder: (_) => const SemesterAdminPage(),
      ),
      AdminMenuItem(
        icon: Icons.date_range_outlined,
        label: '정규활동 요일',
        // schedule_admin_page(새 화면): 월~금 x 1-3시/3-5시 칸마다 켜짐/꺼짐, 조가 없는 칸 표시, 끄기 확인 시트, 하단 저장 바
        description: '활동이 생기는 요일을 켜고 꺼요',
        builder: (_) => const ScheduleAdminPage(),
      ),
      AdminMenuItem(
        icon: Icons.restart_alt,
        label: '새 학기 조 편성',
        // semester_page(새 화면, S10-2): 1 지난 학기 정리(영향 요약과 "초기화" 입력 확인) / 2 가능 요일 받기 안내 / 3 자동 배정(미리보기, 부원별 조 바꾸기, 확정, 확정 뒤 직접 정하기)
        description: '새 학기를 시작하고 조를 자동으로 나눠요',
        builder: (_) => const SemesterPage(),
      ),
    ],
  ),
];

/// 운영진의 "운영" 탭 화면. 운영 항목 14개를 쓰는 때에 따른 3구역의 타일로 보여 준다 (큰 제목 "운영"은 내용과 함께 스크롤되고, 올라가면 작은 상단 바로 바뀐다).
///
/// - 묶음마다 구역 제목과 그 아래 타일들이다. 구조(묶음, 기능, 순서, 이동 경로)는 [adminMenuSections]가 정한다
/// - **배치**: 폭이 충분하고 글자가 크지 않으면 2열 격자다. 한 묶음의 마지막 줄에 타일이 하나만 남으면 그 타일은
///   한 줄을 다 쓰는 가로 타일이 되어서(반쪽 타일이 혼자 남지 않는다), 기능이 하나뿐인 묶음도 가로 타일이다.
///   글자 확대가 1.3배 이상이거나 칸 폭이 좁으면([twoColumnMinTileWidth]) 모두 1열 가로 타일이다
/// - 타일을 누르면 지금처럼 옛 화면이 위에 쌓인다 (그 화면들은 운영 화면을 옮기는 S8에서 교체한다)
class AdminMenuPage extends StatelessWidget {
  const AdminMenuPage({super.key, this.customSections});

  /// 테스트와 갤러리에서 항목을 바꿔 끼울 때만 넘긴다 (없으면 [adminMenuSections])
  final List<AdminMenuSection>? customSections;

  List<AdminMenuSection> get sections => customSections ?? adminMenuSections;

  /// 2열로 놓을 때 한 칸의 최소 폭. 이보다 좁으면 1열이다 (폭 320에서는 1열, 360 이상에서는 2열)
  static const double twoColumnMinTileWidth = 150;

  /// 글자 확대가 이 배율 이상이면 폭과 상관없이 1열이다
  static const double singleColumnTextScale = 1.3;

  /// 타일 사이 간격
  static const double tileGap = SmashSpacing.sm;

  @override
  Widget build(BuildContext context) {
    // 떠 있는 탭 막대가 마지막 항목을 가리지 않게 막대 높이를 더한다
    final barInset = MediaQuery.paddingOf(context).bottom;

    return Theme(
      data: SmashTheme.light(),
      child: SmashLargeTitlePage.scrolling(
        title: '운영',
        builder: (context, header) => ListView(
          // 아래 여백(24)은 묶음마다 붙는 간격이 마지막 묶음에서도 남는 것이다. 탭 막대 높이만 더한다
          padding: EdgeInsets.only(bottom: barInset),
          children: [
            header,
            // 큰 제목과 첫 구역 제목 사이를 조금 벌려 위계를 보인다
            const SizedBox(height: SmashSpacing.sm),
            for (final section in sections) ...[
              SmashSectionHeader(title: section.title),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SmashSpacing.md,
                  0,
                  SmashSpacing.md,
                  SmashSpacing.lg,
                ),
                child: _SectionTiles(items: section.items),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 한 묶음의 타일들 (배치 규칙은 [AdminMenuPage] 문서)
class _SectionTiles extends StatelessWidget {
  const _SectionTiles({required this.items});

  final List<AdminMenuItem> items;

  SmashMenuTile _tile(
    BuildContext context,
    AdminMenuItem item,
    SmashMenuTileLayout layout,
  ) => SmashMenuTile(
    key: ValueKey(item.label),
    icon: item.icon,
    title: item.label,
    description: item.description,
    layout: layout,
    onTap: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: item.builder)),
  );

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = (constraints.maxWidth - AdminMenuPage.tileGap) / 2;
        final twoColumns =
            scale < AdminMenuPage.singleColumnTextScale &&
            cell >= AdminMenuPage.twoColumnMinTileWidth;
        final rows = <Widget>[];
        var i = 0;
        while (i < items.length) {
          if (twoColumns && i + 1 < items.length) {
            rows.add(
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _tile(
                        context,
                        items[i],
                        SmashMenuTileLayout.compact,
                      ),
                    ),
                    const SizedBox(width: AdminMenuPage.tileGap),
                    Expanded(
                      child: _tile(
                        context,
                        items[i + 1],
                        SmashMenuTileLayout.compact,
                      ),
                    ),
                  ],
                ),
              ),
            );
            i += 2;
          } else {
            // 1열이거나, 2열의 마지막 줄에 하나만 남은 타일: 한 줄을 다 쓰는 가로 타일
            rows.add(_tile(context, items[i], SmashMenuTileLayout.wide));
            i += 1;
          }
        }
        return Column(
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) const SizedBox(height: AdminMenuPage.tileGap),
              rows[r],
            ],
          ],
        );
      },
    );
  }
}
