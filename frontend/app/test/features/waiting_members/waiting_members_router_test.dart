import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_applications.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_waiting_members.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/applications/applications_page.dart';
import 'package:app/features/applications/applications_provider.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/waiting_members/waiting_member_models.dart';
import 'package:app/features/waiting_members/waiting_members_page.dart';
import 'package:app/features/waiting_members/waiting_members_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`로 운영 탭 → 지원서 관리 → 가입 대기 관리를 열고 돌아온다
void main() {
  setUpAll(loadPretendard);

  testWidgets('운영 탭 → 지원서 관리 → 가입 대기 관리 → 뒤로 → 뒤로', (tester) async {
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
          applicationsProvider.overrideWith(
            (r) => FakeApplicationsNotifier(
              initial: const ApplicationsState(
                phase: ListPhase.ready,
                formOpen: true,
                formStatus: FormStatus.ready,
              ),
            ),
          ),
          waitingMembersProvider.overrideWith(
            (r) => FakeWaitingMembersNotifier(
              initial: WaitingMembersState(
                phase: WaitingPhase.ready,
                items: const [
                  WaitingMember(
                    id: 1,
                    name: '김서연',
                    studentNo: '2026102002',
                    status: WaitingStatus.beforeSignup,
                  ),
                ],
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
    final tile = find.widgetWithText(SmashMenuTile, '지원서 관리');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(ApplicationsPage), findsOneWidget);

    final entry = find.widgetWithText(SmashButton, '가입 대기 관리');
    await tester.scrollUntilVisible(
      entry,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(WaitingMembersPage), findsOneWidget);
    expect(find.text('김서연'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(WaitingMembersPage), findsNothing);
    expect(find.byType(ApplicationsPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(ApplicationsPage), findsNothing);
  });

  testWidgets(
    '운영 탭 → 지원서 관리 → 가입 대기 관리 → 삭제가 409(이미 가입한 부원)로 거절되면 안내하고 목록은 서버를 따른다',
    (tester) async {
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
            applicationsProvider.overrideWith(
              (r) => FakeApplicationsNotifier(
                initial: const ApplicationsState(
                  phase: ListPhase.ready,
                  formOpen: true,
                  formStatus: FormStatus.ready,
                ),
              ),
            ),
            waitingMembersProvider.overrideWith(
              (r) => FakeWaitingMembersNotifier(
                deleteResult: WaitingDeleteResult.notPending,
                initial: WaitingMembersState(
                  phase: WaitingPhase.ready,
                  items: const [
                    WaitingMember(
                      id: 1,
                      name: '김서연',
                      studentNo: '2026102002',
                      status: WaitingStatus.beforeSignup,
                    ),
                  ],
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
      final tile = find.widgetWithText(SmashMenuTile, '지원서 관리');
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pump();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationsPage), findsOneWidget);

      final entry = find.widgetWithText(SmashButton, '가입 대기 관리');
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(WaitingMembersPage), findsOneWidget);
      expect(find.text('김서연'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '삭제하기'));
      await tester.pumpAndSettle();
      expect(
        find.text('이미 가입한 부원이라 여기서 지울 수 없어요. 부원 관리에서 처리해 주세요.'),
        findsOneWidget,
      );
      expect(find.byType(WaitingMembersPage), findsOneWidget);
    },
  );
}
