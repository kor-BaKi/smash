import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/model/auth_model.dart';
import '../../auth/password_change.dart';
import '../../auth/withdraw_result.dart';
import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/error/error_messages.dart';
import '../../dues_member/dues_history_page.dart';
import '../../dues_member/dues_member_messages.dart';
import '../../groups/member_roster_page.dart';
import '../../members/member_models.dart';
import '../../privacy/privacy_policy.dart';
import '../provider/auth_provider.dart';
import '../provider/profile_data_source.dart';
import 'profile_sheets.dart';

/// "내 정보" 탭의 내용 (S6, S6b): 내 요약 카드, 조 편성표, 알림 설정, 계정(비밀번호 변경, 로그아웃), 앱 정보(개인정보 처리방침, 오픈소스 라이선스), 탈퇴, 앱 버전.
///
/// 큰 제목 "내 정보"는 내용과 함께 스크롤되고,
/// 탭의 첫 화면이라 뒤로 가기 화살표가 없다.
///
/// - **요약 카드**: 이름, 학번, 역할, 내 조 이름. 없는 값은 줄을 만들지 않는다.
///   조 이름은 조 목록(`GET /groups`)에서 내 조 번호로 찾는다. 받는 중이거나 받지 못하면 "조 배정됨"이다
/// - **당겨서 새로고침**: 내 정보(조 번호)와 조 목록을 다시 받는다. 알림 설정은 받지 못했을 때만 다시 받는다
/// - **알림 설정**: 켜고 끄면 바로 서버에 저장한다. 저장하지 못하면 알림이 뜨고 스위치가 원래대로 돌아간다
/// - **비밀번호 변경, 로그아웃, 탈퇴**: 확인 절차를 거친다. 로그아웃은 확인 대화상자가 있고,
///   탈퇴는 비밀번호를 다시 확인하며 맨 아래 별도 구역에 있다
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  NotificationSettings _settings = const NotificationSettings();
  bool _loadingSettings = true;
  bool _loadFailed = false;
  String _version = '';
  List<MemberGroup> _groups = const [];
  int _groupsSeq = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      _loadVersion();
      _loadSettings();
      _loadGroups();
    });
  }

  /// 조 목록을 받는다 (조가 없는 사람은 부르지 않는다). 받지 못하면 보이던 것을 그대로 둔다
  Future<void> _loadGroups() async {
    if (ref.read(authProvider).user?.groupId == null) return;
    final seq = ++_groupsSeq;
    try {
      final groups = await ref.read(profileDataSourceProvider).loadGroups();
      if (mounted && seq == _groupsSeq) setState(() => _groups = groups);
    } catch (_) {
      // 이름을 모르면 "조 배정됨"으로 보인다
    }
  }

  Future<void> _refresh() async {
    await ref.read(authProvider.notifier).refreshUser();
    if (!mounted) return;
    await Future.wait([_loadGroups(), if (_loadFailed) _loadSettings()]);
  }

  /// 내 조 이름. 모르면 null
  String? _groupLabel(int? groupId) {
    final label = _groups.where((g) => g.id == groupId).firstOrNull?.label;
    return label == null || label.isEmpty ? null : label;
  }

  Future<void> _loadVersion() async {
    try {
      final version = await ref
          .read(profileDataSourceProvider)
          .loadAppVersion();
      if (mounted) setState(() => _version = version);
    } catch (_) {
      // 버전을 못 읽으면 버전 줄이 없다
    }
  }

  Future<void> _loadSettings() async {
    setState(() {
      _loadingSettings = true;
      _loadFailed = false;
    });
    try {
      final settings = await ref
          .read(profileDataSourceProvider)
          .loadNotificationSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _loadingSettings = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingSettings = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _changeSetting(
    NotificationSettings next,
    NotificationSettings previous,
  ) async {
    setState(() => _settings = next);
    try {
      await ref.read(profileDataSourceProvider).saveNotificationSettings(next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _settings = previous);
      showSmashSnackBar(
        context,
        ErrorMessages.concurrentOr(e, '알림 설정을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
        tone: SmashSnackTone.error,
      );
    }
  }

  Future<void> _changePassword() async {
    // 처리하는 동안 알림을 눌러 다른 화면으로 가면 시트도 이 화면도 사라진다. 그래도 결과는 알린다
    final auth = ref.read(authProvider.notifier);
    final navigator = Navigator.of(context);
    void show(PasswordChangeResult result) {
      if (!navigator.mounted) return;
      final failure = result.message;
      showSmashSnackBar(
        navigator.context,
        failure ?? '비밀번호를 변경했어요.',
        tone: failure == null ? SmashSnackTone.success : SmashSnackTone.error,
      );
    }

    var open = true;
    final changed = await showChangePasswordSheet(
      context,
      onSubmit: (input) async {
        final result = await auth.changePassword(
          currentPassword: input.current,
          newPassword: input.next,
        );
        if (!open) show(result);
        return result;
      },
    );
    open = false;
    if (changed) show(PasswordChangeResult.done);
  }

  Future<void> _logout() async {
    final confirmed = await showSmashConfirm(
      context: context,
      title: '로그아웃',
      message: '로그아웃 할까요?',
      confirmLabel: '로그아웃',
    );
    if (confirmed && mounted) {
      ref.read(authProvider.notifier).logout();
    }
  }

  void _openRoster() {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const MemberRosterPage()));
  }

  void _openDuesHistory() {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const DuesHistoryPage()));
  }

  /// Flutter의 라이선스 화면을 연다 (등록된 글꼴 SUITE의 라이선스 전문도 여기에 보인다).
  /// 앱 이름과 버전을 넣어 라이선스 화면을 연다.
  /// 라이선스 화면은 화면 위에 쌓이므로 닫으면 내 정보 탭이 그대로 남는다
  void _openLicenses() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LicensePage(
          applicationName: 'SMASH',
          applicationVersion: _version.isEmpty ? null : _version,
        ),
      ),
    );
  }

  Future<void> _withdraw() async {
    final auth = ref.read(authProvider.notifier);
    final navigator = Navigator.of(context);
    var open = true;
    final withdrawn = await showWithdrawSheet(
      context,
      onSubmit: (password) async {
        final result = await auth.withdraw(password);
        // 처리하는 동안 알림을 눌러 시트가 사라졌어도 마무리하거나 이유를 알린다
        if (!open && result == WithdrawResult.done) {
          await auth.clearSessionAfterWithdrawal();
        } else if (!open && navigator.mounted) {
          showSmashSnackBar(
            navigator.context,
            result.message!,
            tone: SmashSnackTone.error,
          );
        }
        return result;
      },
    );
    open = false;
    // 시트가 닫힌 뒤에 로그인 정보를 정리해야 화면 전환과 충돌하지 않는다
    if (withdrawn) await auth.clearSessionAfterWithdrawal();
  }

  Widget _divider() => const Padding(
    padding: EdgeInsets.only(left: SmashSpacing.md),
    child: Divider(height: 1, thickness: 1, color: SmashColors.line),
  );

  Widget _card(List<Widget> children) => SmashPanel(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _switchRow(
    String label,
    String description,
    bool value,
    ValueChanged<bool> onChanged,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: SmashSpacing.md),
    child: SmashSwitchRow(
      label: label,
      description: description,
      value: value,
      onChanged: onChanged,
    ),
  );

  Widget _navRow({
    required IconData icon,
    required String title,
    required VoidCallback? onTap,
    bool divider = true,
  }) => SmashListRow(
    title: title,
    leading: ExcludeSemantics(
      child: Icon(icon, size: 24, color: SmashColors.textSecondary),
    ),
    trailing: const ExcludeSemantics(
      child: Icon(Icons.chevron_right, color: SmashColors.textSecondary),
    ),
    onTap: onTap,
    showDivider: divider,
  );

  Widget _notificationCard() {
    if (_loadingSettings) {
      return Semantics(
        label: '알림 설정을 불러오고 있어요',
        child: const ExcludeSemantics(
          child: SmashSkeletonPulse(
            child: SmashPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SmashSkeleton(width: 120, height: 20),
                  SizedBox(height: SmashSpacing.sm),
                  SmashSkeleton(height: 16),
                  SizedBox(height: SmashSpacing.md),
                  SmashSkeleton(width: 120, height: 20),
                  SizedBox(height: SmashSpacing.sm),
                  SmashSkeleton(height: 16),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
            child: SmashInlineNotice(
              tone: SmashNoticeTone.warning,
              message: '알림 설정을 불러오지 못했어요. 지금 보이는 값은 실제와 다를 수 있어요.',
              actionLabel: '다시 시도',
              onAction: _loadSettings,
            ),
          ),
        _card([
          _switchRow(
            '투표 알림',
            '새 투표가 등록될 때',
            _settings.poll,
            (v) => _changeSetting(_settings.copyWith(poll: v), _settings),
          ),
          _divider(),
          _switchRow(
            '정산·회비 알림',
            '택시비 정산 요청과 회비 알림이 올 때',
            _settings.settlement,
            (v) => _changeSetting(_settings.copyWith(settlement: v), _settings),
          ),
          _divider(),
          _switchRow(
            '활동 알림',
            '오늘 활동 마감이 가까울 때와 내 호차가 정해지거나 바뀔 때',
            _settings.activity,
            (v) => _changeSetting(_settings.copyWith(activity: v), _settings),
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider.select((s) => s.user));
    // 로그아웃은 몇 초 걸릴 수 있다: 그동안 다시 누르거나 탈퇴를 시작하지 못하게 한다
    final loggingOut = ref.watch(authProvider.select((s) => s.loggingOut));
    // 떠 있는 탭 막대가 마지막 내용을 가리지 않게 막대 높이를 더한다
    final barInset = MediaQuery.paddingOf(context).bottom;
    const side = EdgeInsets.fromLTRB(
      SmashSpacing.md,
      0,
      SmashSpacing.md,
      SmashSpacing.lg,
    );

    return SmashLargeTitlePage.scrolling(
      title: '내 정보',
      builder: (context, header) => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: barInset),
          children: [
            header,
            const SizedBox(height: SmashSpacing.sm),
            if (user != null)
              Padding(
                padding: side,
                child: _SummaryCard(
                  user: user,
                  groupLabel: _groupLabel(user.groupId),
                ),
              ),
            Padding(
              padding: side,
              child: _card([
                _navRow(
                  icon: Icons.table_chart_outlined,
                  title: MemberRosterPage.title,
                  onTap: _openRoster,
                  divider: false,
                ),
              ]),
            ),
            const SmashSectionHeader(title: '알림 설정'),
            Padding(padding: side, child: _notificationCard()),
            const SmashSectionHeader(title: '회비'),
            Padding(
              padding: side,
              child: _card([
                _navRow(
                  icon: Icons.receipt_long_outlined,
                  title: DuesMemberMessages.historyTitle,
                  onTap: _openDuesHistory,
                  divider: false,
                ),
              ]),
            ),
            const SmashSectionHeader(title: '계정'),
            Padding(
              padding: side,
              child: _card([
                _navRow(
                  icon: Icons.lock_outline,
                  title: '비밀번호 변경',
                  onTap: _changePassword,
                ),
                _navRow(
                  icon: Icons.logout,
                  title: loggingOut ? '로그아웃하는 중이에요' : '로그아웃',
                  onTap: loggingOut ? null : _logout,
                  divider: false,
                ),
              ]),
            ),
            const SmashSectionHeader(title: '앱 정보'),
            Padding(
              padding: side,
              child: _card([
                _navRow(
                  icon: Icons.privacy_tip_outlined,
                  title: PrivacyMessages.title,
                  onTap: () => openPrivacyPolicy(context, ref),
                ),
                _navRow(
                  icon: Icons.description_outlined,
                  title: '오픈소스 라이선스',
                  onTap: _openLicenses,
                  divider: false,
                ),
              ]),
            ),
            const SmashSectionHeader(title: '탈퇴'),
            Padding(
              padding: side,
              child: SmashPanel(
                onTap: loggingOut ? null : _withdraw,
                child: Row(
                  children: [
                    const ExcludeSemantics(
                      child: Icon(
                        Icons.person_remove_outlined,
                        size: 24,
                        color: SmashColors.danger,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SmashLabel(
                            '탈퇴하기',
                            style: SmashText.bodyStrong.copyWith(
                              color: SmashColors.danger,
                            ),
                          ),
                          const SmashLabel(
                            '계정과 알림 설정이 삭제돼요',
                            style: SmashText.caption,
                          ),
                        ],
                      ),
                    ),
                    const ExcludeSemantics(
                      child: Icon(
                        Icons.chevron_right,
                        color: SmashColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_version.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: SmashSpacing.lg),
                child: Center(
                  child: SmashLabel('버전 $_version', style: SmashText.caption),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 내 요약 카드: 이름, 학번, 역할(임원일 때만), 내 조. 없는 값은 줄을 만들지 않는다
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.user, required this.groupLabel});

  final UserInfo user;
  final String? groupLabel;

  @override
  Widget build(BuildContext context) {
    final name = user.name;
    final studentNo = user.studentNo;
    final isAdmin = user.isAdmin;
    final hasGroup = user.groupId != null;
    return SmashPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmashAvatar(name: name, size: 56),
          const SizedBox(width: SmashSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmashLabel(name, style: SmashText.title),
                if (studentNo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: SmashSpacing.xs),
                    child: SmashLabel(
                      '학번 $studentNo',
                      style: SmashText.caption,
                    ),
                  ),
                const SizedBox(height: SmashSpacing.sm),
                Wrap(
                  spacing: SmashSpacing.sm,
                  runSpacing: SmashSpacing.xs,
                  children: [
                    if (isAdmin)
                      const SmashBadge(
                        label: '임원',
                        tone: SmashBadgeTone.info,
                        showIcon: false,
                      ),
                    if (hasGroup)
                      SmashBadge(
                        label: groupLabel ?? '조 배정됨',
                        tone: SmashBadgeTone.neutral,
                        showIcon: false,
                      )
                    else
                      const SmashBadge(
                        label: '조 미배정',
                        tone: SmashBadgeTone.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
