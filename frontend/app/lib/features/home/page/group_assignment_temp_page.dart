import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../model/group_model.dart';
import '../model/member_register_model.dart';
import '../provider/group_management_provider.dart';
import '../provider/member_register_provider.dart';
import 'assignment_page.dart';

/// 임시 페이지: 옛 부원 관리에 같이 있던 "조 편성" 표와 "자동 배정"을 내용 그대로 옮겨 둔 것이다.
/// S10-2에서 새로 만들기 전까지 운영 메뉴의 "조 편성·자동 배정"으로 접근하고, 이 파일은 그때 지운다
class GroupAssignmentTempPage extends ConsumerStatefulWidget {
  const GroupAssignmentTempPage({super.key});

  @override
  ConsumerState<GroupAssignmentTempPage> createState() =>
      _GroupAssignmentTempPageState();
}

class _GroupAssignmentTempPageState
    extends ConsumerState<GroupAssignmentTempPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    Future.microtask(() {
      ref.read(memberRegisterProvider.notifier).loadAllMembers();
      ref.read(groupManagementProvider.notifier).loadAll();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('조 편성·자동 배정'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.lime,
          unselectedLabelColor: AppColors.darkGray,
          indicatorColor: AppColors.lime,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
          tabs: const [
            Tab(text: '조 편성'),
            Tab(text: '자동 배정'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // 탭1: 조 편성
          const _GroupOverviewTab(),
          // 탭2: 자동 배정
          const AssignmentPage(),
        ],
      ),
    );
  }
}

class _GroupOverviewTab extends ConsumerWidget {
  const _GroupOverviewTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupState = ref.watch(groupManagementProvider);
    final memberState = ref.watch(memberRegisterProvider);

    if (groupState.isLoading || memberState.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.lime),
      );
    }

    final Map<int, List<RegisteredMember>> membersByGroup = {};
    final List<RegisteredMember> unassigned = [];

    for (final member in memberState.allMembers) {
      if (member.groupId == null) {
        unassigned.add(member);
      } else {
        membersByGroup.putIfAbsent(member.groupId!, () => []).add(member);
      }
    }

    for (final list in membersByGroup.values) {
      list.sort((a, b) => a.name.compareTo(b.name));
    }

    final maxMembers = membersByGroup.values.isEmpty
        ? 0
        : membersByGroup.values
              .map((m) => m.length)
              .reduce((a, b) => a > b ? a : b);

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.card,
      onRefresh: () async {
        await ref.read(groupManagementProvider.notifier).loadAll();
        await ref.read(memberRegisterProvider.notifier).loadAllMembers();
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: _GroupTable(
            groups: groupState.groups,
            membersByGroup: membersByGroup,
            unassigned: unassigned,
            maxMembers: maxMembers,
            allMembers: memberState.allMembers,
          ),
        ),
      ),
    );
  }
}

class _GroupTable extends ConsumerWidget {
  final List<GroupDetail> groups;
  final Map<int, List<RegisteredMember>> membersByGroup;
  final List<RegisteredMember> unassigned;
  final int maxMembers;
  final List<RegisteredMember> allMembers;

  const _GroupTable({
    required this.groups,
    required this.membersByGroup,
    required this.unassigned,
    required this.maxMembers,
    required this.allMembers,
  });

  String _getMemberName(List<RegisteredMember> members, int? userId) {
    if (userId == null) return '-';
    final member = members.where((m) => m.id == userId).toList();
    return member.isEmpty ? '-' : member.first.name;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const double cellWidth = 90;
    const double labelWidth = 60;
    const double rowHeight = 40;

    final headerStyle = const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.lime,
    );
    final labelStyle = const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.gray,
    );
    final cellStyle = const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.white,
    );

    return Table(
      defaultColumnWidth: const FixedColumnWidth(cellWidth),
      columnWidths: {
        0: const FixedColumnWidth(labelWidth),
        for (int i = 1; i <= groups.length; i++)
          i: const FixedColumnWidth(cellWidth),
      },
      border: TableBorder.all(
        color: AppColors.border,
        width: 1,
        borderRadius: BorderRadius.circular(12),
      ),
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: AppColors.lime.withValues(alpha: 0.1),
          ),
          children: [
            _TableCell(child: const SizedBox(), height: rowHeight),
            ...groups.map(
              (g) => _TableCell(
                child: Text(
                  g.label,
                  style: headerStyle,
                  textAlign: TextAlign.center,
                ),
                height: rowHeight,
              ),
            ),
          ],
        ),
        TableRow(
          children: [
            _TableCell(
              child: Text('조장', style: labelStyle),
              height: rowHeight,
            ),
            ...groups.map(
              (g) => _TableCell(
                child: Text(
                  _getMemberName(allMembers, g.leaderUserId),
                  style: cellStyle,
                  textAlign: TextAlign.center,
                ),
                height: rowHeight,
              ),
            ),
          ],
        ),
        TableRow(
          children: [
            _TableCell(
              child: Text('부조장', style: labelStyle),
              height: rowHeight,
            ),
            ...groups.map(
              (g) => _TableCell(
                child: Text(
                  _getMemberName(allMembers, g.viceLeaderUserId),
                  style: cellStyle,
                  textAlign: TextAlign.center,
                ),
                height: rowHeight,
              ),
            ),
          ],
        ),
        for (int i = 0; i < maxMembers; i++)
          TableRow(
            children: [
              _TableCell(
                child: Text(i == 0 ? '부원' : '', style: labelStyle),
                height: rowHeight,
              ),
              ...groups.map((g) {
                final members = membersByGroup[g.id] ?? [];
                final member = i < members.length ? members[i] : null;
                return _TableCell(
                  child: Text(
                    member?.name ?? '',
                    style: cellStyle,
                    textAlign: TextAlign.center,
                  ),
                  height: rowHeight,
                );
              }),
            ],
          ),
      ],
    );
  }
}

class _TableCell extends StatelessWidget {
  final Widget child;
  final double height;

  const _TableCell({required this.child, required this.height});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Center(child: child),
      ),
    );
  }
}
