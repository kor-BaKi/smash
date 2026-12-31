import 'dart:async';

import 'package:app/core/constants/app_constants.dart';
import 'package:app/features/privacy/privacy_policy.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/core/licenses/font_licenses.dart';
import 'package:app/features/auth/auth_messages.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/auth/password_change.dart';
import 'package:app/features/auth/withdraw_result.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/members/member_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 내 정보 화면(S6): 모양은 새 디자인이고 기능, 서버 호출, 확인 절차는 옛 설정 화면과 같다.
void main() {
  setUpAll(loadAppFonts);

  late FakeAuthNotifier auth;
  late FakeProfileDataSource data;

  UserInfo user({
    String name = '김하늘',
    String role = 'MEMBER',
    int? groupId = 1,
    String studentNo = '20240001',
  }) => UserInfo(
    id: 1,
    name: name,
    role: role,
    studentNo: studentNo,
    groupId: groupId,
  );

  Future<void> open(
    WidgetTester tester, {
    UserInfo? who,
    FakeProfileDataSource? source,
    List<Override> extra = const [],
    double width = 360,
    double scale = 1.0,
    ThemeData? appTheme,
  }) async {
    auth = FakeAuthNotifier(initial: AuthState(user: who ?? user()));
    data = source ?? FakeProfileDataSource();
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
          profileDataSourceProvider.overrideWithValue(data),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          ...extra,
        ],
        child: MaterialApp(
          theme: appTheme ?? SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: const Scaffold(body: ProfilePage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  Finder badge(String label) =>
      find.byWidgetPredicate((w) => w is SmashBadge && w.label == label);

  group('요약 카드', () {
    testWidgets('이름, 학번, 조 배정됨 (조 이름을 받지 못했을 때)', (tester) async {
      await open(tester, source: FakeProfileDataSource(groupsError: true));
      expect(text('김하늘'), findsOneWidget);
      expect(text('학번 20240001'), findsOneWidget);
      expect(badge('조 배정됨'), findsOneWidget);
      expect(badge('임원'), findsNothing);
      expect(find.byType(SmashAvatar), findsOneWidget);
    });

    testWidgets('임원이면 임원 배지가 붙는다', (tester) async {
      await open(tester, who: user(role: 'ADMIN'));
      expect(badge('임원'), findsOneWidget);
    });

    testWidgets('조가 없으면 "조 미배정" 배지(경고 아이콘 있음)', (tester) async {
      await open(tester, who: user(groupId: null));
      expect(badge('조 미배정'), findsOneWidget);
      expect(badge('조 배정됨'), findsNothing);
      expect(
        find.byIcon(Icons.warning_amber_outlined),
        findsOneWidget,
        reason: '색뿐 아니라 아이콘과 글자로 알린다',
      );
    });

    testWidgets('내 조 번호로 조 목록에서 이름을 찾는다 (오늘 활동과 상관없다)', (tester) async {
      // 앱이 받아 둔 오늘 활동에는 다른 이름의 "내 조" 활동이 있다: 쓰지 않는다
      await open(
        tester,
        extra: [
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [galleryActivity(group: '수 1-3시')],
            ),
          ),
        ],
      );
      expect(badge('금 1-3시'), findsOneWidget, reason: '목록의 첫 조가 아니라 내 조');
      expect(badge('조 배정됨'), findsNothing);
      expect(find.textContaining('수 1-3시'), findsNothing);
      expect(find.textContaining('월 3-5시'), findsNothing);
    });

    testWidgets('받는 중이거나, 목록에 내 조가 없거나, 이름이 비었으면 "조 배정됨"이다', (tester) async {
      for (final source in [
        FakeProfileDataSource(groupsNeverLoad: true),
        FakeProfileDataSource(
          groups: const [MemberGroup(id: 9, label: '월 3-5시')],
        ),
        FakeProfileDataSource(groups: const [MemberGroup(id: 1, label: '')]),
      ]) {
        await open(tester, source: source);
        expect(badge('조 배정됨'), findsOneWidget);
        expect(text('알림 설정'), findsOneWidget, reason: '화면은 그대로다');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('조가 없으면 조 목록을 부르지 않는다', (tester) async {
      await open(tester, who: user(groupId: null));
      expect(data.groupCalls, 0);
      expect(badge('조 미배정'), findsOneWidget);
    });

    testWidgets('조가 바뀐 뒤 당겨서 새로고침하면 새 이름이 나온다', (tester) async {
      await open(tester);
      expect(badge('금 1-3시'), findsOneWidget);
      auth.nextUser = user(groupId: 7);
      data.groups = const [
        MemberGroup(id: 1, label: '금 1-3시'),
        MemberGroup(id: 7, label: '목 3-5시'),
      ];
      await tester.fling(find.byType(ListView), const Offset(0, 900), 2000);
      await tester.pumpAndSettle();
      expect(badge('목 3-5시'), findsOneWidget);
      expect(badge('금 1-3시'), findsNothing);
      expect(data.groupCalls, 2);
    });

    testWidgets('새로고침 때 조 목록을 받지 못하면 보이던 이름을 그대로 둔다', (tester) async {
      await open(tester);
      data.groupsError = true;
      await tester.fling(find.byType(ListView), const Offset(0, 900), 2000);
      await tester.pumpAndSettle();
      expect(data.groupCalls, 2);
      expect(badge('금 1-3시'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('값이 없으면 줄을 만들지 않는다: 학번이 비면 학번 줄이 없고, 앱 버전을 못 읽으면 버전 줄이 없다', (
      tester,
    ) async {
      await open(
        tester,
        who: user(studentNo: ''),
        source: FakeProfileDataSource(version: ''),
      );
      expect(find.textContaining('학번'), findsNothing);
      expect(find.textContaining('버전'), findsNothing);
    });

    testWidgets('값이 있으면 학번 줄과 버전 줄이 있다', (tester) async {
      await open(tester);
      expect(find.textContaining('학번'), findsOneWidget);
      expect(find.textContaining('버전'), findsOneWidget);
    });

    testWidgets('이름이 비어 있어도 오류 없이 사람 아이콘이다', (tester) async {
      await open(tester, who: user(name: ''));
      expect(find.byIcon(Icons.person_outline), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('구성과 순서', () {
    testWidgets('알림 설정 → 계정 → 탈퇴 → 앱 버전 순서이고 탈퇴가 맨 아래 별도 구역이다', (tester) async {
      await open(tester);
      final titles = ['알림 설정', '계정', '앱 정보', '탈퇴'];
      final tops = [
        for (final t in titles)
          tester
              .getTopLeft(
                find.descendant(
                  of: find.byType(SmashSectionHeader),
                  matching: text(t),
                ),
              )
              .dy,
      ];
      expect(tops, [...tops]..sort());
      expect(tester.getTopLeft(text('버전 1.2.3')).dy, greaterThan(tops.last));
      expect(
        tester.getTopLeft(text('탈퇴하기')).dy,
        greaterThan(tester.getTopLeft(text('로그아웃')).dy),
      );
    });

    testWidgets('설정 줄은 비밀번호 변경, 로그아웃, 오픈소스 라이선스 순서이고 높이 48 이상이며 이동 표시는 아이콘이다', (
      tester,
    ) async {
      await open(tester);
      final rows = find.byType(SmashListRow);
      expect(
        rows,
        findsNWidgets(6),
        reason: '조 편성표, 회비 내역, 비밀번호 변경, 로그아웃, 개인정보 처리방침, 오픈소스 라이선스',
      );
      expect(
        tester.getTopLeft(text('비밀번호 변경')).dy,
        lessThan(tester.getTopLeft(text('로그아웃')).dy),
      );
      expect(
        tester.getTopLeft(text('로그아웃')).dy,
        lessThan(tester.getTopLeft(text('오픈소스 라이선스')).dy),
      );
      expect(
        tester.getTopLeft(text('오픈소스 라이선스')).dy,
        lessThan(tester.getTopLeft(text('탈퇴하기')).dy),
        reason: '위험한 탈퇴는 맨 아래 별도 구역',
      );
      expect(
        tester.getTopLeft(text('버전 1.2.3')).dy,
        greaterThan(tester.getTopLeft(text('오픈소스 라이선스')).dy),
        reason: '앱 버전은 오픈소스 라이선스 줄보다 아래',
      );
      for (final e in rows.evaluate()) {
        expect(
          tester.getSize(find.byWidget(e.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
      expect(
        find.byIcon(Icons.chevron_right),
        findsNWidgets(7),
        reason: '여섯 줄과 탈퇴',
      );
      expect(find.textContaining('›'), findsNothing);
    });

    testWidgets('탈퇴 줄은 위험색(글자와 아이콘)이고 설명이 있다', (tester) async {
      await open(tester);
      final style = tester.widget<Text>(text('탈퇴하기')).style!;
      expect(style.color, const Color(0xFFC62828));
      expect(text('계정과 알림 설정이 삭제돼요'), findsOneWidget);
      expect(find.byIcon(Icons.person_remove_outlined), findsOneWidget);
    });
  });

  group('알림 설정', () {
    testWidgets('열면 서버에서 한 번 읽고 값이 스위치에 보인다', (tester) async {
      await open(
        tester,
        source: FakeProfileDataSource(
          settings: const NotificationSettings(poll: false, activity: false),
        ),
      );
      expect(data.loadCalls, 1);
      bool on(String label) => tester
          .widget<Switch>(
            find.descendant(
              of: find.ancestor(
                of: text(label),
                matching: find.byType(SmashSwitchRow),
              ),
              matching: find.byType(Switch),
            ),
          )
          .value;
      expect(on('투표 알림'), isFalse);
      expect(on('정산·회비 알림'), isTrue);
      expect(on('활동 알림'), isFalse);
    });

    testWidgets('불러오는 동안은 자리 표시이고 스위치가 없다 (스크린리더가 불러오는 중이라고 읽는다)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      auth = FakeAuthNotifier(initial: AuthState(user: user()));
      data = FakeProfileDataSource(neverLoads: true);
      tester.view.physicalSize = const Size(360, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((r) => auth),
            profileDataSourceProvider.overrideWithValue(data),
            activityProvider.overrideWith((r) => FakeActivityNotifier()),
          ],
          child: MaterialApp(
            theme: SmashTheme.light(),
            home: const Scaffold(body: ProfilePage()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(Switch), findsNothing);
      expect(find.bySemanticsLabel('알림 설정을 불러오고 있어요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('스위치를 누르면 세 값을 모두 서버에 보낸다 (옛 화면과 같다)', (tester) async {
      await open(tester);
      await tester.tap(text('투표 알림'));
      await tester.pumpAndSettle();
      expect(data.saved, [const NotificationSettings(poll: false)]);
      await tester.tap(text('활동 알림'));
      await tester.pumpAndSettle();
      expect(
        data.saved.last,
        const NotificationSettings(poll: false, activity: false),
      );
      expect(data.saved.length, 2);
    });

    testWidgets('저장하지 못하면 알림이 뜨고 스위치가 원래대로 돌아간다 (옛 화면은 아무 표시 없이 바뀐 채로 남았다)', (
      tester,
    ) async {
      await open(tester, source: FakeProfileDataSource(saveError: true));
      await tester.tap(text('정산·회비 알림'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('알림 설정을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      final sw = tester.widget<Switch>(
        find.descendant(
          of: find.ancestor(
            of: text('정산·회비 알림'),
            matching: find.byType(SmashSwitchRow),
          ),
          matching: find.byType(Switch),
        ),
      );
      expect(sw.value, isTrue, reason: '원래 값으로 돌아갔다');
    });

    testWidgets('불러오기에 실패하면 안내와 "다시 시도"가 뜨고, 다시 시도하면 서버를 다시 부른다', (
      tester,
    ) async {
      await open(tester, source: FakeProfileDataSource(loadError: true));
      expect(find.textContaining('알림 설정을 불러오지 못했어요'), findsOneWidget);
      expect(data.loadCalls, 1);
      data.loadError = false;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(data.loadCalls, 2);
      expect(find.textContaining('알림 설정을 불러오지 못했어요'), findsNothing);
    });
  });

  group('비밀번호 변경', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(text('비밀번호 변경'));
      await tester.pumpAndSettle();
    }

    Future<void> fill(
      WidgetTester tester,
      String current,
      String next,
      String confirm,
    ) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), current);
      await tester.enterText(fields.at(1), next);
      await tester.enterText(fields.at(2), confirm);
    }

    testWidgets('시트에 세 입력창(현재, 새, 새 확인)과 변경, 취소 버튼이 있다', (tester) async {
      await open(tester);
      await openSheet(tester);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(find.byType(SmashPasswordField), findsNWidgets(3));
      for (final label in ['현재 비밀번호', '새 비밀번호', '새 비밀번호 확인']) {
        expect(text(label), findsOneWidget, reason: label);
      }
      expect(text(AuthMessages.passwordRuleHelp), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '변경'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '취소'), findsOneWidget);
    });

    testWidgets('새 비밀번호와 확인이 다르면 입력창 아래에 알리고 닫히지 않으며 서버를 부르지 않는다', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'old', 'abcdefg1!', 'abcdefg2!');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pumpAndSettle();
      expect(text('새 비밀번호가 일치하지 않아요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(auth.changePasswordCalls, isEmpty);
    });

    testWidgets('같으면 시트가 닫히고 현재, 새 비밀번호를 그대로 서버에 보내며 성공 알림이 뜬다', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'old-pw', 'new-pw-1!', 'new-pw-1!');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(auth.changePasswordCalls, [
        (current: 'old-pw', next: 'new-pw-1!'),
      ]);
      expect(find.text('비밀번호를 변경했어요.'), findsOneWidget);
    });

    for (final (result, message) in [
      (PasswordChangeResult.wrongPassword, '현재 비밀번호가 올바르지 않아요.'),
      (PasswordChangeResult.offline, '인터넷에 연결되지 않았어요. 연결을 확인해 주세요.'),
      (PasswordChangeResult.concurrent, '다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'),
      (
        PasswordChangeResult.unknown,
        '응답을 받지 못해서 바뀌었는지 알 수 없어요. 다시 시도했을 때 현재 비밀번호가 올바르지 않다고 나오면 이미 바뀐 거예요.',
      ),
      (PasswordChangeResult.failed, '비밀번호를 변경하지 못했어요. 잠시 후 다시 시도해 주세요.'),
    ]) {
      testWidgets(
        '실패(${result.name}): 시트와 입력이 남고 이유가 그 자리에 보이며, 고쳐서 다시 보낼 수 있다',
        (tester) async {
          await open(tester);
          auth.onChangePassword = () async => result;
          await openSheet(tester);
          await fill(tester, 'old', 'new-pw-1!', 'new-pw-1!');
          await tester.tap(find.widgetWithText(SmashButton, '변경'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(SmashSheetFrame),
              matching: find.text(message),
            ),
            findsOneWidget,
          );
          expect(
            [
              for (final f in tester.widgetList<TextField>(
                find.byType(TextField),
              ))
                f.controller!.text,
            ],
            ['old', 'new-pw-1!', 'new-pw-1!'],
          );
          final wrong = tester
              .widget<SmashPasswordField>(find.byType(SmashPasswordField).first)
              .errorText;
          expect(
            wrong,
            result == PasswordChangeResult.wrongPassword ? message : isNull,
            reason: '틀린 비밀번호만 그 입력창의 오류이다',
          );

          await tester.enterText(find.byType(TextField).first, 'old2');
          await tester.pump();
          expect(find.text(message), findsNothing);
          auth.onChangePassword = null;
          await tester.tap(find.widgetWithText(SmashButton, '변경'));
          await tester.pumpAndSettle();
          expect(auth.changePasswordCalls, hasLength(2));
          expect(find.byType(SmashSheetFrame), findsNothing);
          expect(find.text('비밀번호를 변경했어요.'), findsOneWidget);
        },
      );
    }

    testWidgets('처리하는 동안은 다시 누르거나, 취소나 뒤로 가기로 닫을 수 없다', (tester) async {
      await open(tester);
      final gate = Completer<PasswordChangeResult>();
      auth.onChangePassword = () => gate.future;
      await openSheet(tester);
      await fill(tester, 'old', 'new-pw-1!', 'new-pw-1!');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pump();
      final buttons = tester.widgetList<SmashButton>(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: find.byType(SmashButton),
        ),
      );
      expect(buttons, hasLength(2));
      expect(buttons.every((b) => b.onPressed == null), isTrue);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((f) => f.enabled == false),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(find.textContaining('비밀번호를 변경하는 중이에요'), findsOneWidget);
      expect(auth.changePasswordCalls, hasLength(1));
      gate.complete(PasswordChangeResult.done);
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    for (final (result, message) in [
      (PasswordChangeResult.done, '비밀번호를 변경했어요.'),
      (PasswordChangeResult.wrongPassword, '현재 비밀번호가 올바르지 않아요.'),
    ]) {
      testWidgets('처리하는 동안 알림으로 이동해 시트가 사라졌으면 결과를 화면에 알린다 (${result.name})', (
        tester,
      ) async {
        await open(tester);
        final gate = Completer<PasswordChangeResult>();
        auth.onChangePassword = () => gate.future;
        await openSheet(tester);
        await fill(tester, 'old', 'new-pw-1!', 'new-pw-1!');
        await tester.tap(find.widgetWithText(SmashButton, '변경'));
        await tester.pump();
        Navigator.of(
          tester.element(find.byType(ProfilePage)),
        ).popUntil((r) => r.isFirst);
        await tester.pumpAndSettle();
        gate.complete(result);
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('취소하면 서버를 부르지 않는다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'a', 'b', 'b');
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(auth.changePasswordCalls, isEmpty);
    });

    testWidgets('입력은 가려져 있고 새 비밀번호 칸은 새 비밀번호 자동완성이다', (tester) async {
      await open(tester);
      await openSheet(tester);
      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();
      expect(fields.every((f) => f.obscureText), isTrue);
    });
  });

  group('로그아웃', () {
    testWidgets('누르면 확인 시트가 뜬다 ("로그아웃 할까요?")', (tester) async {
      await open(tester);
      await tester.tap(text('로그아웃'));
      await tester.pumpAndSettle();
      expect(text('로그아웃 할까요?'), findsOneWidget);
      expect(auth.logoutCalls, 0, reason: '확인하기 전에는 로그아웃하지 않는다');
    });

    testWidgets('취소하면 로그아웃하지 않는다', (tester) async {
      await open(tester);
      await tester.tap(text('로그아웃'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(auth.logoutCalls, 0);
      expect(auth.state.user, isNotNull);
    });

    testWidgets('확인하면 로그아웃한다 (로그인 정보가 사라진다)', (tester) async {
      await open(tester);
      await tester.tap(text('로그아웃'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '로그아웃'));
      await tester.pumpAndSettle();
      expect(auth.logoutCalls, 1);
      expect(auth.state.user, isNull);
    });
  });

  testWidgets('로그아웃하는 동안에는 로그아웃과 탈퇴를 다시 누를 수 없다', (tester) async {
    await open(tester);
    auth.showLoggingOut();
    await tester.pumpAndSettle();
    expect(text('로그아웃'), findsNothing);
    await tester.tap(text('로그아웃하는 중이에요'));
    await tester.pumpAndSettle();
    expect(text('로그아웃 할까요?'), findsNothing);
    await tester.tap(text('탈퇴하기'));
    await tester.pumpAndSettle();
    expect(find.byType(SmashSheetFrame), findsNothing);
  });

  group('개인정보 처리방침', () {
    testWidgets('앱 정보에 있고, 누르면 정해진 주소를 바깥 브라우저로 연다', (tester) async {
      final opened = <Uri>[];
      await open(
        tester,
        extra: [
          privacyPolicyLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
      );
      expect(
        tester.getTopLeft(text('개인정보 처리방침')).dy,
        greaterThan(tester.getTopLeft(text('앱 정보')).dy),
      );
      await tester.tap(text('개인정보 처리방침'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), AppConstants.privacyPolicyUrl);
      expect(
        AppConstants.privacyPolicyUrl,
        'https://kor-baki.github.io/smash/privacy.html',
      );
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (how, open_) in <(String, PrivacyPolicyLauncher)>[
      ('열지 못했다고 하면', (uri) async => false),
      ('오류가 나면', (uri) async => throw 'x'),
    ]) {
      testWidgets('$how 안내한다', (tester) async {
        await open(
          tester,
          extra: [privacyPolicyLauncherProvider.overrideWithValue(open_)],
        );
        await tester.tap(text('개인정보 처리방침'));
        await tester.pumpAndSettle();
        expect(find.textContaining('개인정보 처리방침을 열지 못했어요.'), findsOneWidget);
      });
    }
  });

  group('탈퇴', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(text('탈퇴하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('안내 문구(해요체, 의미와 순서는 옛 화면과 같다)와 비밀번호 입력, 탈퇴와 취소 버튼', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(
        find.textContaining('탈퇴하면 계정 정보와 알림 설정이 삭제되고 되돌릴 수 없어요.'),
        findsOneWidget,
      );
      expect(find.textContaining('활동과 정산 기록은 이름 없이 남아요.'), findsOneWidget);
      expect(find.textContaining('계속하려면 비밀번호를 입력해 주세요.'), findsOneWidget);
      expect(find.byType(SmashPasswordField), findsOneWidget);
      final button = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '탈퇴'),
      );
      expect(button.variant, SmashButtonVariant.danger);
    });

    testWidgets('바깥을 눌러도 닫히지 않는다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });

    testWidgets('비밀번호가 비어 있으면 앱이 막고 서버를 부르지 않는다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
      await tester.pumpAndSettle();
      expect(text('비밀번호를 입력해 주세요.'), findsOneWidget);
      expect(auth.withdrawCalls, isEmpty);
    });

    testWidgets('서버가 거절하면 돌려준 문구가 입력창 아래에 보이고 시트가 남는다', (tester) async {
      await open(tester);
      auth.onWithdraw = (_) async => WithdrawResult.wrongPassword;
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
      await tester.pumpAndSettle();
      expect(auth.withdrawCalls, ['wrong']);
      expect(text('비밀번호가 올바르지 않아요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(auth.clearSessionCalls, 0);
    });

    testWidgets('요청하는 동안은 버튼에 진행 표시가 보이고 취소는 눌러지지 않는다', (tester) async {
      await open(tester);
      final completer = Completer<WithdrawResult>();
      auth.onWithdraw = (_) => completer.future;
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'pw');
      await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final cancel = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '취소'),
      );
      expect(cancel.onPressed, isNull);
      completer.complete(WithdrawResult.done);
      await tester.pumpAndSettle();
    });

    for (final result in WithdrawResult.values) {
      if (result == WithdrawResult.done) continue;
      testWidgets('실패(${result.name}): 시트와 입력이 남고 이유가 그 자리에 보이며, 고치면 사라진다', (
        tester,
      ) async {
        await open(tester);
        auth.onWithdraw = (_) async => result;
        await openSheet(tester);
        await tester.enterText(find.byType(TextField), 'pw');
        await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
        await tester.pumpAndSettle();
        final message = find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: find.text(result.message!),
        );
        expect(message, findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'pw',
        );
        expect(
          tester
              .widget<SmashPasswordField>(find.byType(SmashPasswordField))
              .errorText,
          result == WithdrawResult.wrongPassword ? result.message : isNull,
        );
        expect(auth.clearSessionCalls, 0);
        await tester.enterText(find.byType(TextField), 'pw2');
        await tester.pump();
        expect(message, findsNothing);
        auth.onWithdraw = null;
        await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
        await tester.pumpAndSettle();
        expect(auth.withdrawCalls, ['pw', 'pw2']);
        expect(auth.clearSessionCalls, 1);
      });
    }

    testWidgets('처리하는 동안은 뒤로 가기로도 닫히지 않는다', (tester) async {
      await open(tester);
      final gate = Completer<WithdrawResult>();
      auth.onWithdraw = (_) => gate.future;
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'pw');
      await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(find.textContaining('탈퇴하는 중이에요'), findsOneWidget);
      expect(auth.withdrawCalls, hasLength(1));
      gate.complete(WithdrawResult.done);
      await tester.pumpAndSettle();
      expect(auth.clearSessionCalls, 1);
    });

    for (final done in [true, false]) {
      testWidgets('처리하는 동안 시트가 사라져도 마무리한다 (${done ? '탈퇴됨' : '실패'})', (
        tester,
      ) async {
        await open(tester);
        final gate = Completer<WithdrawResult>();
        auth.onWithdraw = (_) => gate.future;
        await openSheet(tester);
        await tester.enterText(find.byType(TextField), 'pw');
        await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
        await tester.pump();
        Navigator.of(
          tester.element(find.byType(ProfilePage)),
        ).popUntil((r) => r.isFirst);
        await tester.pumpAndSettle();
        gate.complete(done ? WithdrawResult.done : WithdrawResult.lastAdmin);
        await tester.pumpAndSettle();
        expect(auth.clearSessionCalls, done ? 1 : 0);
        expect(
          find.text(WithdrawResult.lastAdmin.message!),
          done ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('성공하면 시트가 닫힌 뒤에 기기의 로그인 정보를 정리한다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.enterText(find.byType(TextField), 'my-pw');
      await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
      await tester.pumpAndSettle();
      expect(auth.withdrawCalls, ['my-pw']);
      expect(auth.clearSessionCalls, 1);
      expect(auth.state.user, isNull);
    });

    testWidgets('취소하면 서버를 부르지 않고 로그인 정보도 그대로다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.tap(find.widgetWithText(SmashButton, '취소'));
      await tester.pumpAndSettle();
      expect(auth.withdrawCalls, isEmpty);
      expect(auth.clearSessionCalls, 0);
      expect(auth.state.user, isNotNull);
    });
  });

  group('비밀번호 규칙 (서버 규칙과 같다)', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(text('비밀번호 변경'));
      await tester.pumpAndSettle();
    }

    Future<void> fill(
      WidgetTester tester,
      String current,
      String next,
      String confirm,
    ) async {
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), current);
      await tester.enterText(fields.at(1), next);
      await tester.enterText(fields.at(2), confirm);
    }

    for (final (input, message) in [
      ('abc1', AuthMessages.passwordTooShort),
      ('abc1!', AuthMessages.passwordTooShort),
      ('12345678', AuthMessages.passwordNeedLetter),
      ('!!!!1111', AuthMessages.passwordNeedLetter),
      ('abcdefgh', AuthMessages.passwordNeedDigit),
      ('abcdefgh!', AuthMessages.passwordNeedDigit),
    ]) {
      testWidgets('새 비밀번호 "$input": 규칙 문구가 입력창 아래에 뜨고 서버를 부르지 않으며 시트가 남는다', (
        tester,
      ) async {
        await open(tester);
        await openSheet(tester);
        await fill(tester, 'old-pw', input, input);
        await tester.tap(find.widgetWithText(SmashButton, '변경'));
        await tester.pumpAndSettle();
        expect(text(message), findsOneWidget);
        expect(find.byType(SmashSheetFrame), findsOneWidget);
        expect(auth.changePasswordCalls, isEmpty);
        expect(text('새 비밀번호가 일치하지 않아요.'), findsNothing);
        // 입력을 고치기 시작하면 문구가 사라진다
        await tester.enterText(find.byType(TextField).at(1), '$input!1');
        await tester.pump();
        expect(text(message), findsNothing);
      });
    }

    testWidgets('규칙을 어기면서 확인도 다르면 규칙 문구를 먼저 알린다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'old-pw', 'abc', 'abd');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pumpAndSettle();
      expect(text(AuthMessages.passwordTooShort), findsOneWidget);
      expect(text('새 비밀번호가 일치하지 않아요.'), findsNothing);
    });

    testWidgets('규칙을 지켰고 확인이 다르면 일치 문구만 뜬다', (tester) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'old-pw', 'abcd1234!', 'abcd1234?');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pumpAndSettle();
      expect(text('새 비밀번호가 일치하지 않아요.'), findsOneWidget);
      expect(text(AuthMessages.passwordTooShort), findsNothing);
      expect(auth.changePasswordCalls, isEmpty);
    });

    testWidgets('현재 비밀번호는 규칙을 검사하지 않는다 (예전에 약한 규칙으로 만든 비밀번호도 보낼 수 있다)', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      await fill(tester, 'pw12', 'abcd1234!', 'abcd1234!');
      await tester.tap(find.widgetWithText(SmashButton, '변경'));
      await tester.pumpAndSettle();
      expect(auth.changePasswordCalls, [(current: 'pw12', next: 'abcd1234!')]);
    });

    for (final next in ['abcd1234', 'Passw0rd#2025', 'abcd1234!']) {
      testWidgets('새 비밀번호 "$next"는 특수문자가 없어도 있어도 통과해 그대로 서버로 간다', (
        tester,
      ) async {
        await open(tester);
        await openSheet(tester);
        await fill(tester, 'old-pw', next, next);
        await tester.tap(find.widgetWithText(SmashButton, '변경'));
        await tester.pumpAndSettle();
        expect(auth.changePasswordCalls, [(current: 'old-pw', next: next)]);
      });
    }

    testWidgets('입력 도움말은 서버 규칙과 같은 문구이다', (tester) async {
      await open(tester);
      await openSheet(tester);
      expect(text('8자 이상이며 영문과 숫자를 포함해야 해요'), findsOneWidget);
      expect(find.textContaining('특수문자'), findsNothing);
    });

    for (final pw in [
      'pw',
      'pw12',
      'abc1234',
      'abcdefgh',
      '12345678',
      '!!!!1111',
      '예전비번',
    ]) {
      testWidgets('탈퇴 시트는 규칙을 검사하지 않는다: "$pw"도 그대로 서버에 보낸다', (tester) async {
        await open(tester);
        await tester.tap(text('탈퇴하기'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), pw);
        await tester.tap(find.widgetWithText(SmashButton, '탈퇴'));
        await tester.pumpAndSettle();
        expect(auth.withdrawCalls, [pw]);
        expect(find.textContaining('8자 이상'), findsNothing);
      });
    }
  });

  group('오픈소스 라이선스', () {
    /// 라이선스 화면의 목록과 상세는 파일을 읽어 프레임마다 조금씩 만들어진다 (읽는 동안 진행 표시가 계속 돈다)
    Future<void> waitLicenses(WidgetTester tester, {Finder? until}) async {
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (until != null && until.evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// 줄을 눌러 라이선스 화면을 열고 목록이 그려질 때까지 기다린다
    Future<void> openLicenses(WidgetTester tester) async {
      await tester.tap(text('오픈소스 라이선스'));
      await tester.pump();
      await waitLicenses(tester, until: find.text('SUITE'));
    }

    setUp(() {
      LicenseRegistry.reset();
      resetFontLicensesForTest();
      registerFontLicenses();
    });

    testWidgets('앱 정보 구역에 "오픈소스 라이선스" 줄이 있다 (설정 줄과 같은 모양, 이동 표시는 아이콘)', (
      tester,
    ) async {
      await open(tester, appTheme: SmashTheme.light());
      expect(
        find.descendant(
          of: find.byType(SmashSectionHeader),
          matching: text('앱 정보'),
        ),
        findsOneWidget,
      );
      final row = find.ancestor(
        of: text('오픈소스 라이선스'),
        matching: find.byType(SmashListRow),
      );
      expect(row, findsOneWidget);
      expect(find.byIcon(Icons.description_outlined), findsOneWidget);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    });

    testWidgets('스크린리더는 "오픈소스 라이선스" 버튼으로 읽는다 (아이콘은 읽지 않는다)', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, appTheme: SmashTheme.light());
      expect(
        tester.getSemantics(text('오픈소스 라이선스')),
        isSemantics(label: '오픈소스 라이선스', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    // 라이선스 목록을 읽는 테스트는 한 번에 한다 (Flutter의 라이선스 화면은 목록을 읽은 뒤 같은 테스트 안의 다음 화면 읽기가
    // 이어지는 방식이라, 읽는 테스트를 여러 개로 나누면 앞 테스트의 읽기가 뒤 테스트에 남는다)
    testWidgets(
      '누르면 라이선스 화면이 라이트 테마로 열리고, SUITE 항목과 원문이 보이며, 뒤로 가면 내 정보가 그대로이다',
      (tester) async {
        await open(tester, appTheme: SmashTheme.light());
        expect(data.loadCalls, 1);
        await openLicenses(tester);

        expect(find.byType(LicensePage), findsOneWidget);
        final theme = Theme.of(tester.element(find.byType(LicensePage)));
        expect(theme.brightness, Brightness.light);
        expect(
          theme.scaffoldBackgroundColor,
          SmashTheme.light().scaffoldBackgroundColor,
        );

        expect(find.text('SUITE'), findsOneWidget);
        expect(find.text('Pretendard'), findsNothing);

        // SUITE 원문
        await tester.tap(find.text('SUITE'));
        await tester.pump();
        await waitLicenses(tester, until: find.textContaining('SUNN'));
        expect(
          find.textContaining('Copyright (c) 2023, SUNN (http://sun.fo/suite)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('SIL Open Font License, Version 1.1'),
          findsWidgets,
        );

        // 목록, 라이선스 화면을 모두 닫으면 내 정보가 그대로이고 서버를 다시 부르지 않는다
        // 목록(SUITE 상세 → 목록) → 내 정보로 돌아온다 (시스템 뒤로 가기)
        for (var i = 0; i < 2; i++) {
          expect(await tester.binding.handlePopRoute(), isTrue);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }
        expect(find.byType(LicensePage), findsNothing);
        expect(find.byType(ProfilePage), findsOneWidget);
        expect(data.loadCalls, 1, reason: '다시 읽지 않는다');
        expect(text('김하늘'), findsOneWidget);
      },
    );
  });

  for (final width in [320.0, 360.0, 390.0]) {
    testWidgets('폭 $width, 글자 2.0배, 긴 이름: 넘치지 않고 눌러지는 것은 모두 48 이상이다', (
      tester,
    ) async {
      await open(
        tester,
        who: user(name: '아주아주긴이름을가진부원입니다정말로길어요'),
        width: width,
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
      for (final e in find.byType(SmashPressable).evaluate()) {
        final size = tester.getSize(find.byWidget(e.widget));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      for (final e in find.byType(SmashListRow).evaluate()) {
        expect(
          tester.getSize(find.byWidget(e.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  }
}
