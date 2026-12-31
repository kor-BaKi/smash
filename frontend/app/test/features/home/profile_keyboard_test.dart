import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/password_change.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/real_app.dart';

/// 내 정보의 시트에서 키보드가 올라왔다 내려가도 뒤의 화면이 새로 만들어지지 않고, 누른 일이 끝까지 된다
/// (키보드가 올라오면 탭 막대가 숨으면서 본문을 감싸는 틀이 바뀐다)
void main() {
  Future<void> keyboard(WidgetTester tester, double height) async {
    tester.view.viewInsets = FakeViewPadding(bottom: height);
    await tester.pumpAndSettle();
  }

  Future<RealApp> open(WidgetTester tester, String row) async {
    final app = await RealApp.start(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(SmashBottomNav),
        matching: find.text('내 정보'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(row),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ProfilePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    expect(find.byType(SmashSheetFrame), findsOneWidget);
    return app;
  }

  for (final (who, user) in [
    ('부원', galleryMemberWithGroup),
    ('임원', galleryAdminWithGroup),
  ]) {
    testWidgets('$who: 어느 탭이든 키보드가 오르내려도 화면이 새로 만들어지지 않는다', (tester) async {
      await RealApp.start(tester, user: user);
      final labels = [
        for (final i
            in tester
                .widget<SmashBottomNav>(find.byType(SmashBottomNav))
                .destinations)
          i.label,
      ];
      expect(labels.length, greaterThanOrEqualTo(3));
      for (final label in labels) {
        await tester.tap(
          find
              .descendant(
                of: find.byType(SmashBottomNav),
                matching: find.text(label),
              )
              .first,
        );
        await tester.pumpAndSettle();
        List<State> states() => [
          for (final e
              in find
                  .descendant(
                    of: find.byType(SmashTabShell),
                    matching: find.byType(Scrollable),
                  )
                  .evaluate())
            (e as StatefulElement).state,
        ];
        final before = states();
        expect(before, isNotEmpty, reason: label);
        for (final height in [300.0, 0.0]) {
          await keyboard(tester, height);
          final after = states();
          for (final s in before) {
            expect(s.mounted, isTrue, reason: '$label, 키보드 $height');
          }
          if (height == 0) expect(after, before, reason: label);
        }
      }
    });
  }

  testWidgets('비밀번호 변경', (tester) async {
    final app = await open(tester, '비밀번호 변경');
    final page = tester.state(find.byType(ProfilePage));
    await keyboard(tester, 300);
    for (final (i, text) in ['old', 'new-pw-1!', 'new-pw-1!'].indexed) {
      await tester.enterText(find.byType(TextField).at(i), text);
    }
    await keyboard(tester, 0);
    expect(tester.state(find.byType(ProfilePage)), same(page));
    await tester.tap(find.widgetWithText(SmashButton, '변경'));
    await tester.pumpAndSettle();
    expect(app.auth.changePasswordCalls, hasLength(1));
    expect(find.byType(SmashSheetFrame), findsNothing);
    expect(find.text('비밀번호를 변경했어요.'), findsOneWidget);
  });

  testWidgets('탈퇴', (tester) async {
    final app = await open(tester, '탈퇴하기');
    await keyboard(tester, 300);
    await tester.enterText(find.byType(TextField), 'pw');
    await keyboard(tester, 0);
    await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
    await tester.pumpAndSettle();
    expect(app.auth.withdrawCalls, ['pw']);
    expect(app.auth.clearSessionCalls, 1);
  });

  testWidgets('비밀번호를 바꾸는 동안 알림을 눌러 이동해도 결과를 알린다', (tester) async {
    final app = await open(tester, '비밀번호 변경');
    final gate = Completer<PasswordChangeResult>();
    app.auth.onChangePassword = () => gate.future;
    for (final (i, text) in ['old', 'new-pw-1!', 'new-pw-1!'].indexed) {
      await tester.enterText(find.byType(TextField).at(i), text);
    }
    await tester.tap(find.widgetWithText(SmashButton, '변경'));
    await tester.pump();
    app.push.tapOpened({'type': 'POLL', 'pollId': '1'});
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (find.text('이동하기').evaluate().isNotEmpty) {
      await tester.tap(find.text('이동하기'));
      await tester.pumpAndSettle();
    }
    expect(find.byType(SmashSheetFrame), findsNothing);
    gate.complete(PasswordChangeResult.wrongPassword);
    await tester.pumpAndSettle();
    expect(find.text('현재 비밀번호가 올바르지 않아요.'), findsOneWidget);
  });
}
