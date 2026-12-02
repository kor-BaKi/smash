import 'package:flutter/material.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/smash_theme.dart';
import '../../../core/design/tokens.dart';
import 'activity_admin_page.dart';
import 'application_form_page.dart';
import 'application_list_page.dart';
import 'attendance_page.dart';
import 'dues_page.dart';
import 'free_period_page.dart';
import 'group_management_page.dart';
import 'invite_code_page.dart';
import 'member_management_page.dart';
import 'schedule_page.dart';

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

/// 운영 메뉴: 업무 5묶음, 기능 10개 (예전 왼쪽 위 메뉴의 기능이 하나도 빠지지 않는다).
/// 항목 이름은 연결된 화면의 이름을 따르되 "정규활동 일정"만 "정규활동 요일"로 바꿨다(화면 안의 제목은 운영 화면을 옮기는 S8에서 함께 바꾼다).
/// 설명은 각 화면이 실제로 하는 일을 코드에서 확인해서 적었다 (`admin_menu_page_test`의 설명 목록과 화면 기능 근거 주석 참고).
final List<AdminMenuSection> adminMenuSections = [
  AdminMenuSection(
    title: '활동과 사진',
    items: [
      AdminMenuItem(
        icon: Icons.event_note_outlined,
        label: '날짜별 활동 관리',
        // activity_admin_page: 날짜 고르기, 활동 취소/복구, 정규활동 <-> 자유활동 전환, 사진 올리기(ActivityPhotoPage)
        description: '날짜를 골라 활동을 바꾸고 사진을 올려요',
        builder: (_) => const ActivityAdminPage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '출석',
    items: [
      AdminMenuItem(
        icon: Icons.fact_check_outlined,
        label: '출석 현황',
        // attendance_page: 달 고르기 + 탭 조별 현황 / 미달자 / 타조참
        description: '조별 출석과 미달자, 타조참을 달마다 확인해요',
        builder: (_) => const AttendancePage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '부원과 조',
    items: [
      AdminMenuItem(
        icon: Icons.person_outline,
        label: '부원 관리',
        // member_management_page: 탭 부원 목록(조 변경, 상세) / 조 편성 / 자동 배정(AssignmentPage)
        description: '부원의 조를 바꾸고 자동으로 배정해요',
        builder: (_) => const MemberManagementPage(),
      ),
      AdminMenuItem(
        icon: Icons.groups_outlined,
        label: '조 편성 관리',
        // group_management_page: 조 생성, 조장/부조장 지정, 조원 목록, 새 학기 초기화
        description: '조를 만들고 조장과 부조장을 정해요',
        builder: (_) => const GroupManagementPage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '모집',
    items: [
      AdminMenuItem(
        icon: Icons.assignment_outlined,
        label: '지원서 관리',
        // application_list_page: 탭 미처리 / 합격 / 불합격, 이름 또는 학번 검색, 전체 합격 처리, 엑셀 내보내기
        description: '받은 지원서를 보고 합격과 불합격을 정해요',
        builder: (_) => const ApplicationListPage(),
      ),
      AdminMenuItem(
        icon: Icons.edit_document,
        label: '지원 폼 관리',
        // application_form_page: 새 학기 폼 만들기(이전 질문 복사), 질문 추가/삭제, 지원 기간 설정
        description: '지원서 질문과 지원 기간을 정해요',
        builder: (_) => const ApplicationFormPage(),
      ),
      AdminMenuItem(
        icon: Icons.key_outlined,
        label: '가입코드 관리',
        // invite_code_page: 현재 가입코드 보기와 복사, 가입코드 발급/재발급, 코드 활성화 스위치("끄면 신규 가입이 막혀요")
        description: '가입코드를 발급하고 켜고 꺼요',
        builder: (_) => const InviteCodePage(),
      ),
    ],
  ),
  AdminMenuSection(
    title: '학기와 재정',
    items: [
      AdminMenuItem(
        icon: Icons.calendar_month_outlined,
        label: '정규활동 요일',
        // schedule_page: 요일과 시간대마다 스위치, "활성화된 요일에만 매일 자동으로 활동이 생성됩니다."
        description: '활동이 생기는 요일과 시간을 켜고 꺼요',
        builder: (_) => const SchedulePage(),
      ),
      AdminMenuItem(
        icon: Icons.sports_tennis_outlined,
        label: '자유활동 기간 설정',
        // free_period_page: 자유활동 기간 추가와 삭제
        description: '자유활동 기간을 추가하고 지워요',
        builder: (_) => const FreePeriodPage(),
      ),
      AdminMenuItem(
        icon: Icons.wallet_outlined,
        label: '회비 관리',
        // dues_page: 조별(미배정 포함) 탭, 납부 완료 수, 부원별 납부 체크, 전체 초기화
        description: '조별로 회비 납부를 확인해요',
        builder: (_) => const DuesPage(),
      ),
    ],
  ),
];

/// 운영진의 "운영" 탭 화면. 운영 기능 10개를 업무 5묶음으로 보여 준다 (큰 제목 "운영"은 내용과 함께 스크롤되고, 올라가면 작은 상단 바로 바뀐다).
///
/// 항목을 누르면 지금처럼 옛 화면이 위에 쌓인다 (그 화면들은 운영 화면을 옮기는 S8에서 교체한다).
class AdminMenuPage extends StatelessWidget {
  const AdminMenuPage({super.key, this.customSections});

  /// 테스트와 갤러리에서 항목을 바꿔 끼울 때만 넘긴다 (없으면 [adminMenuSections])
  final List<AdminMenuSection>? customSections;

  List<AdminMenuSection> get sections => customSections ?? adminMenuSections;

  @override
  Widget build(BuildContext context) {
    // 떠 있는 탭 막대가 마지막 항목을 가리지 않게 막대 높이를 더한다
    final barInset = MediaQuery.paddingOf(context).bottom;

    return Theme(
      data: SmashTheme.light(),
      child: SmashLargeTitlePage.scrolling(
        title: '운영',
        builder: (context, header) => ListView(
          padding: EdgeInsets.only(bottom: SmashSpacing.lg + barInset),
          children: [
            header,
            for (final section in sections) ...[
              const SizedBox(height: SmashSpacing.sm),
              SmashSectionHeader(
                title: section.title,
                style: SmashSectionHeaderStyle.label,
              ),
              for (final item in section.items)
                SmashListRow(
                  title: item.label,
                  subtitle: item.description,
                  leading: ExcludeSemantics(
                    child: Icon(
                      item.icon,
                      color: SmashColors.textSecondary,
                      size: 24,
                    ),
                  ),
                  trailing: const ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right,
                      color: SmashColors.textSecondary,
                    ),
                  ),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: item.builder)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
