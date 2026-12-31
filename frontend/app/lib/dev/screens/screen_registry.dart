import 'bottom_bar_compare_states.dart';
import 'home_sheets_states.dart';
import 'home_shell_states.dart';
import 'home_tab_states.dart';
import 'login_screen_states.dart';
import 'startup_screen_states.dart';
import 'participation_sheet_states.dart';
import 'poll_screen_states.dart';
import 'profile_tab_states.dart';
import 'push_banner_states.dart';
import 'schedule_calendar_states.dart';
import 'screen_entry.dart';
import 'settlement_states.dart';
import 'signup_screen_states.dart';
import 'activity_admin_states.dart';
import 'applications_states.dart';
import 'waiting_members_states.dart';
import 'application_form_states.dart';
import 'transport_assign_states.dart';
import 'members_states.dart';
import 'groups_states.dart';
import 'availability_states.dart';
import 'roster_states.dart';
import 'my_dues_states.dart';
import 'semester_admin_states.dart';
import 'semester_states.dart';
import 'schedule_rules_states.dart';
import 'dues_admin_states.dart';
import 'free_period_states.dart';
import 'invite_code_states.dart';

/// 화면 상태 갤러리에 올라간 화면 목록.
/// 화면을 옮길 때마다 `ScreenEntry`를 만들어 여기에 한 줄을 더한다.
final List<ScreenEntry> screenGalleryEntries = [
  startupScreenEntry,
  loginScreenEntry,
  signupScreenEntry,
  homeShellScreenEntry,
  scheduleCalendarScreenEntry,
  settlementScreenEntry,
  transportAssignScreenEntry,
  activityDayScreenEntry,
  activityPhotosScreenEntry,
  activityPhotoViewerScreenEntry,
  attendanceScreenEntry,
  applicationsScreenEntry,
  applicationReviewScreenEntry,
  waitingMembersScreenEntry,
  membersScreenEntry,
  memberDetailScreenEntry,
  groupsScreenEntry,
  groupDetailScreenEntry,
  semesterScreenEntry,
  rosterManagedScreenEntry,
  availabilityScreenEntry,
  needGroupNoticeScreenEntry,
  rosterPreviewScreenEntry,
  rosterMemberScreenEntry,
  scheduleAdminScreenEntry,
  freePeriodScreenEntry,
  semesterAdminScreenEntry,
  duesAdminScreenEntry,
  duesRoundScreenEntry,
  duesRoundFormScreenEntry,
  duesAccountsScreenEntry,
  duesCheckScreenEntry,
  myDuesCardScreenEntry,
  myDuesHistoryScreenEntry,
  inviteCodeScreenEntry,
  applicationFormScreenEntry,
  homeTabScreenEntry,
  homeSheetsScreenEntry,
  participationSheetScreenEntry,
  adminTabScreenEntry,
  profileTabScreenEntry,
  pollListScreenEntry,
  pollDetailScreenEntry,
  pollResultScreenEntry,
  pollVotersScreenEntry,
  pollCreateScreenEntry,
  bottomBarCompareScreenEntry,
  ...pushBannerScreenEntries,
];
