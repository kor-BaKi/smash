import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_applications.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/applications/application_detail_page.dart';
import 'package:app/features/applications/application_detail_provider.dart';
import 'package:app/features/applications/application_models.dart';
import 'package:app/features/applications/applications_page.dart';
import 'package:app/features/applications/applications_provider.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`로 운영 탭에서 지원서 관리와 지원서 상세를 열고 돌아온다
void main() {
  setUpAll(loadPretendard);

  ApplicationRecord rec(int id, String name) => ApplicationRecord(
    id: id,
    name: name,
    studentNo: '20261000$id',
    department: '체육교육과',
    phone: '010-9999-000$id',
    availabilities: 'MON:SLOT_13_15',
    status: ApplicationStatus.pending,
    createdAt: '2026-12-03T15:00:00',
  );

  ApplicationsState listState(List<ApplicationRecord> list) =>
      ApplicationsState(
        phase: ListPhase.ready,
        items: list,
        formOpen: true,
        formStatus: FormStatus.ready,
      );

  ApplicationDetailState detail(ApplicationRecord r) =>
      ApplicationDetailState(phase: DetailPhase.ready, record: r);

  group('실제 라우터', () {
    testWidgets('운영 탭 → 지원서 관리 → 지원서 상세 → 뒤로 → 뒤로', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final list = FakeApplicationsNotifier(
        initial: listState([rec(1, '김서연'), rec(2, '이도윤')]),
      );
      final detailFake = FakeApplicationDetailNotifier(
        1,
        initial: detail(rec(1, '김서연')),
      );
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
            applicationsProvider.overrideWith((r) => list),
            applicationDetailProvider.overrideWith((r, id) => detailFake),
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
      await tester.tap(find.text('김서연'));
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationReviewPage), findsOneWidget);
      expect(find.text('김서연 지원서'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationReviewPage), findsNothing);
      expect(find.byType(ApplicationsPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationsPage), findsNothing);
    });
  });
}
