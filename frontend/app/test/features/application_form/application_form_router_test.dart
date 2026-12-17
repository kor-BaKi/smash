import 'package:app/app.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_application_form.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/application_form/application_form_manage_page.dart';
import 'package:app/features/application_form/form_models.dart';
import 'package:app/features/application_form/form_provider.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 실제 `routerProvider`로 운영 탭에서 지원서 양식 관리를 열고 돌아온다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  testWidgets('운영 탭 → 지원서 양식 관리 → 뒤로', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeFormManagementNotifier(
      initial: FormManagementState(
        phase: FormPhase.ready,
        form: const ApplicationFormData(
          id: 1,
          isActive: true,
          questions: [
            FormQuestionItem(
              id: 1,
              content: '지원 동기를 알려 주세요',
              kind: QuestionKind.multiline,
              isRequired: true,
              orderIndex: 0,
            ),
          ],
        ),
      ),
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
          formManagementProvider.overrideWith((r) => fake),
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
    final tile = find.widgetWithText(SmashMenuTile, '지원서 양식 관리');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('지원 폼 관리'), findsNothing);
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(ApplicationFormManagePage), findsOneWidget);
    expect(find.text('지원 동기를 알려 주세요'), findsOneWidget);
    expect(fake.calls, contains('load'), reason: '열 때 서버 값을 받는다');

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(ApplicationFormManagePage), findsNothing);
  });

  testWidgets('운영 탭 → 지원서 양식 관리 → 종료된 양식의 스위치 → 시트 취소 → 뒤로', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeFormManagementNotifier(
      initial: FormManagementState(
        phase: FormPhase.ready,
        serverToday: DateTime(2026, 12, 16),
        form: const ApplicationFormData(
          id: 1,
          isActive: true,
          availability: FormAvailability.ended,
          startDate: '2026-12-01T09:00:00',
          endDate: '2026-12-10T00:00:00',
          questions: [],
        ),
      ),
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
          formManagementProvider.overrideWith((r) => fake),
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
    final tile = find.widgetWithText(SmashMenuTile, '지원서 양식 관리');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('접수 종료'), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('언제까지 더 받을까요?'), findsWidgets);
    expect(fake.calls, isNot(contains(startsWith('toggle'))));

    await tester.tap(find.widgetWithText(SmashButton, '취소'));
    await tester.pumpAndSettle();
    expect(find.byType(SmashSheetFrame), findsNothing);
    expect(find.byType(ApplicationFormManagePage), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(ApplicationFormManagePage), findsNothing);
  });
}
