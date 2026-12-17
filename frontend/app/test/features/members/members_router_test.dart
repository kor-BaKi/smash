import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/assignment_page.dart';
import 'package:app/features/home/page/group_assignment_temp_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_page.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 실제 `routerProvider`로 운영 탭 → 부원 관리 → 부원 상세 → 뒤로, 그리고 임시 항목 "조 편성·자동 배정"의 두 탭
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          membersProvider.overrideWith(
            (r) => FakeMembersNotifier(
              initial: const MembersState(
                phase: MembersPhase.ready,
                groups: [MemberGroup(id: 1, label: '월요일 오후 조')],
                members: [
                  MemberSummary(
                    id: 4,
                    name: '김서연',
                    studentNo: '2026102002',
                    status: 'ACTIVE',
                    isAdmin: false,
                    groupId: 1,
                  ),
                ],
              ),
            ),
          ),
          memberDetailProvider.overrideWith(
            (r, id) => FakeMemberDetailNotifier(
              id,
              initial: MemberDetailState(
                phase: MemberDetailPhase.ready,
                detail: MemberDetail(
                  id: id,
                  name: '김서연',
                  studentNo: '2026102002',
                  isAdmin: false,
                  status: 'ACTIVE',
                  department: '디지털보안학과',
                  groupId: 1,
                  groupLabel: '월요일 오후 조',
                ),
              ),
            ),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) =>
              MaterialApp.router(routerConfig: r.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String label) async {
    final tile = find.widgetWithText(SmashMenuTile, label);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  testWidgets('운영 탭 → 부원 관리 → 부원 상세 → 뒤로 → 뒤로', (tester) async {
    await start(tester);
    await openMenu(tester, '부원 관리');
    expect(find.byType(MembersPage), findsOneWidget);
    expect(find.text('활동 중 1명'), findsOneWidget);

    await tester.tap(find.widgetWithText(SmashPanel, '김서연'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberDetailPage), findsOneWidget);
    expect(find.text('디지털보안학과'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberDetailPage), findsNothing);
    expect(find.byType(MembersPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(MembersPage), findsNothing);
  });

  testWidgets('운영 탭 → 조 편성·자동 배정: 탭이 둘(조 편성, 자동 배정)이고 부원 목록 탭은 없다', (
    tester,
  ) async {
    await start(tester);
    await openMenu(tester, '조 편성·자동 배정');
    expect(find.byType(GroupAssignmentTempPage), findsOneWidget);
    expect(find.text('조 편성·자동 배정'), findsWidgets);
    expect(find.widgetWithText(Tab, '조 편성'), findsOneWidget);
    expect(find.widgetWithText(Tab, '자동 배정'), findsOneWidget);
    expect(find.widgetWithText(Tab, '부원 목록'), findsNothing);
    expect(find.byType(Tab), findsNWidgets(2));
    expect(find.byType(AssignmentPage), findsNothing, reason: '자동 배정은 두 번째 탭');
    await tester.tap(find.widgetWithText(Tab, '자동 배정'));
    await tester.pumpAndSettle();
    expect(find.byType(AssignmentPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(GroupAssignmentTempPage), findsNothing);
  });
}
