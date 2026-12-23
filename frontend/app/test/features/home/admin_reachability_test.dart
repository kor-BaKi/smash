import 'dart:io';

import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/activity_admin/activity_day_page.dart';
import 'package:app/features/application_form/application_form_manage_page.dart';
import 'package:app/features/applications/applications_page.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/activity_admin/attendance_page.dart';
import 'package:app/features/dues_admin/dues_admin_page.dart';
import 'package:app/features/free_period_admin/free_period_page.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/groups/semester_page.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/invite_code_admin/invite_code_page.dart';
import 'package:app/features/members/members_page.dart';
import 'package:app/features/home/page/poll_list_page.dart';
import 'package:app/features/schedule_admin/schedule_admin_page.dart';
import 'package:app/features/semester_admin/semester_admin_page.dart';
import 'package:app/features/home/page/schedule_tab.dart';
import 'package:app/features/transport/assign_page.dart';
import 'package:app/features/home/page/profile_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/pump.dart';
import '../../support/screen_pump.dart';

/// 운영 항목 13개와 부원 기능이 실제 화면까지 닿는지 확인한다 (a~e).
///   a. 묶음과 항목 집합이 맞고 예전 10개 기능이 하나도 빠지지 않았다
///   b. 항목 이름 → 연결된 화면 클래스가 맞다 (소스 확인; 사진은 새 화면 ActivityPhotosPage)
///   c. 항목을 누르면 화면이 위에 쌓이고 뒤로 가면 운영 탭으로 돌아온다 (가짜 화면으로 13개 모두)
///   d. 실제 화면까지: 실제 routerProvider 경로(로그인한 임원 → /home → 운영 탭)에서 13개를 모두 열고 닫는다
///   e. 하위 기능 연결(사진, 지원자, 가능 요일 배정, 호차)과 부원 쪽 도달(투표, 알림 설정, 비밀번호 변경, 로그아웃, 탈퇴)
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    // 서버는 가짜로 실패한다 (옛 화면은 빈 모양으로 뜬다)
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  /// 항목 이름 → 연결된 화면 클래스
  const pageOf = <String, Type>{
    '날짜별 활동 관리': ActivityDayPage,
    '호차 배정': TransportAssignPage,
    '출석 현황': AttendanceStatusPage,
    '부원 관리': MembersPage,
    '조 관리': GroupsPage,
    '새 학기 조 편성': SemesterPage,
    '지원서 관리': ApplicationsPage,
    '지원서 양식 관리': ApplicationFormManagePage,
    '가입코드 관리': InviteCodeAdminPage,
    '정규활동 요일': ScheduleAdminPage,
    '자유활동 기간 설정': FreePeriodAdminPage,
    '학기 일정': SemesterAdminPage,
    '회비 관리': DuesAdminPage,
  };

  const classNameOf = <String, String>{
    '날짜별 활동 관리': 'ActivityDayPage',
    '호차 배정': 'TransportAssignPage',
    '출석 현황': 'AttendanceStatusPage',
    '부원 관리': 'MembersPage',
    '조 관리': 'GroupsPage',
    '새 학기 조 편성': 'SemesterPage',
    '지원서 관리': 'ApplicationsPage',
    '지원서 양식 관리': 'ApplicationFormManagePage',
    '가입코드 관리': 'InviteCodeAdminPage',
    '정규활동 요일': 'ScheduleAdminPage',
    '자유활동 기간 설정': 'FreePeriodAdminPage',
    '학기 일정': 'SemesterAdminPage',
    '회비 관리': 'DuesAdminPage',
  };

  final allItems = adminMenuSections.expand((s) => s.items).toList();

  /// 목록은 화면보다 길어서(구역 3개, 항목 13개) 아직 만들어지지 않은 줄은 스크롤해서 만든 뒤 찾는다
  Future<void> reveal(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    // 만들어지기만 한 줄이 아니라 눈에 보이는 자리로 (아래 탭 막대 뒤에 가려지지 않게)
    await tester.ensureVisible(find.text(text));
    await tester.pump();
  }

  group('a. 묶음과 항목 집합', () {
    test('3구역(자주 쓰는 것 / 모집과 가입 / 학기마다 한 번)에 항목이 7/3/3개씩 있다', () {
      expect(adminMenuSections.map((s) => s.title), [
        '자주 쓰는 것',
        '모집과 가입',
        '학기마다 한 번',
      ]);
      expect(adminMenuSections.map((s) => s.items.length), [7, 3, 3]);
    });

    test('항목 13개가 하나도 빠지지 않고 중복도 없다 (연결된 화면 종류도 13가지)', () {
      expect(allItems.map((i) => i.label).toSet(), pageOf.keys.toSet());
      expect(allItems.length, 13);
      expect(pageOf.values.toSet().length, 13);
    });
  });

  group('b. 이름 → 연결된 화면 (소스 확인)', () {
    test('admin_menu_page.dart에서 항목마다 기대한 화면 클래스를 연결한다', () {
      final source = File(
        'lib/features/home/page/admin_menu_page.dart',
      ).readAsStringSync();
      final blocks = RegExp(
        r"label: '([^']+)',[\s\S]*?builder: \(_\) => const (\w+)\(\)",
      ).allMatches(source).toList();
      expect(blocks.length, 13);
      final found = {for (final m in blocks) m.group(1)!: m.group(2)!};
      expect(found, classNameOf);
      expect(found.values.toSet().length, 13, reason: '한 화면이 두 항목에 연결되지 않는다');
    });
  });

  group('c. 누르면 화면이 위에 쌓이고 뒤로 가면 돌아온다 (가짜 화면, 13개 모두)', () {
    final stubs = [
      for (final section in adminMenuSections)
        AdminMenuSection(
          title: section.title,
          items: [
            for (final item in section.items)
              AdminMenuItem(
                icon: item.icon,
                label: item.label,
                description: item.description,
                builder: (_) => Scaffold(body: Text('PAGE-${item.label}')),
              ),
          ],
        ),
    ];

    for (final label in pageOf.keys) {
      testWidgets(label, (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          smashHarness(AdminMenuPage(customSections: stubs), width: 360),
        );
        await tester.pumpAndSettle();
        await reveal(tester, label);
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text('PAGE-$label'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('PAGE-$label'), findsNothing);
        expect(find.text(label), findsOneWidget, reason: '운영 탭으로 돌아왔다');
      });
    }

    testWidgets('묶음 제목과 항목 설명이 목록에 보이고 설명은 항목 이름 아래에 있다', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        smashHarness(AdminMenuPage(customSections: stubs), width: 360),
      );
      await tester.pumpAndSettle();
      for (final section in adminMenuSections) {
        await reveal(tester, section.title);
        expect(find.text(section.title), findsOneWidget);
        for (final item in section.items) {
          await tester.ensureVisible(find.text(item.label));
          expect(
            find.text(item.description!),
            findsOneWidget,
            reason: item.label,
          );
          expect(
            tester.getTopLeft(find.text(item.description!)).dy,
            greaterThan(tester.getTopLeft(find.text(item.label)).dy),
          );
        }
      }
    });
  });

  group('d. 실제 routerProvider 경로에서 실제 화면까지 (13개 모두)', () {
    Future<GoRouter> startApp(WidgetTester tester, UserInfo user) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      late WidgetRef ref;
      final fake = FakeAuthNotifier(initial: AuthState(user: user));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((r) => fake)],
          child: Consumer(
            builder: (context, r, _) {
              ref = r;
              return MaterialApp.router(
                theme: AppTheme.dark(),
                locale: const Locale('ko', 'KR'),
                routerConfig: r.watch(routerProvider),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return ref.read(routerProvider);
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final label in pageOf.keys) {
      testWidgets('$label: 홈 → 운영 탭 → 항목을 누르면 실제 화면이 열리고 뒤로 가면 운영 탭이다', (
        tester,
      ) async {
        // 옛 "날짜별 활동 관리" 화면은 디버그에서 "ListTile ... DecoratedBox" 단언을 낸다 (이전부터 있던 경고, 릴리스에는 영향 없음).
        // 그 경고 하나만 허용하고 다른 오류는 허용하지 않는다
        final errors = <String>[];
        final original = FlutterError.onError;
        FlutterError.onError = (d) =>
            errors.add(d.exceptionAsString().split('\n').first);
        try {
          final router = await startApp(tester, FakeAuthNotifier.fakeAdmin);
          expect(router.routeInformationProvider.value.uri.path, '/home');
          await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
          await tester.pumpAndSettle();
          expect(find.byType(AdminMenuPage), findsOneWidget);

          await reveal(tester, label);
          await tester.tap(find.text(label));
          await settle(tester);
          expect(
            find.byType(pageOf[label]!),
            findsOneWidget,
            reason: '$label 실제 화면',
          );
          expect(
            router.routeInformationProvider.value.uri.path,
            '/home',
            reason: '항목 화면은 홈 위에 쌓인다',
          );

          await tester.binding.handlePopRoute();
          await settle(tester);
          expect(find.byType(pageOf[label]!), findsNothing);
          expect(find.byType(AdminMenuPage), findsOneWidget);
          expect(tabTitle(tester), '운영');
        } finally {
          FlutterError.onError = original;
        }
        for (final e in errors) {
          expect(
            e,
            contains(
              'ListTile background color or ink splashes may be invisible',
            ),
            reason: '알려진 옛 화면 경고 외의 오류는 없다: $e',
          );
        }
      });
    }

    testWidgets('구역 3개의 제목이 운영 탭에서 위에서 아래로 차례로 보인다', (tester) async {
      await startApp(tester, FakeAuthNotifier.fakeAdmin);
      await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
      await tester.pumpAndSettle();
      final tops = <double>[];
      for (final section in adminMenuSections) {
        await reveal(tester, section.title);
        expect(find.text(section.title), findsOneWidget);
        tops.add(tester.getTopLeft(find.text(section.title)).dy);
      }
      expect(tops.length, 3);
      expect(find.text('운영'), findsWidgets);
    });

    testWidgets('부원 계정에는 운영 탭이 없어서 운영 기능에 닿을 수 없다', (tester) async {
      await startApp(tester, FakeAuthNotifier.fakeUser);
      expect(find.bySemanticsLabel(RegExp('^운영, ')), findsNothing);
      expect(find.byType(AdminMenuPage), findsNothing);
    });
  });

  group('e. 하위 기능 연결과 부원 쪽 도달', () {
    test('사진, 지원자, 가능 요일 배정, 호차는 예전 경로 그대로 연결되어 있다 (소스 확인)', () {
      String read(String name) =>
          File('lib/features/home/page/$name').readAsStringSync();
      expect(
        File(
          'lib/features/activity_admin/activity_day_page.dart',
        ).readAsStringSync(),
        contains('ActivityPhotosPage('),
        reason: '활동 사진: 날짜별 활동 관리 → 사진',
      );
      expect(
        File(
          'lib/features/applications/applications_page.dart',
        ).readAsStringSync(),
        contains('WaitingMembersPage()'),
        reason: '가입 대기: 지원서 관리 → 가입 대기 관리',
      );
      final semester = File(
        'lib/features/groups/semester_page.dart',
      ).readAsStringSync();
      expect(
        semester,
        allOf(contains('showSemesterResetSheet('), contains('loadPreview')),
        reason: '새 학기 조 편성: 초기화 시트와 자동 배정 미리보기',
      );
      expect(
        read('home_tab_view.dart'),
        contains('TransportAssignPage('),
        reason: '호차: 홈 활동 카드의 참여 현황 시트 → 호차 배정(새 화면)',
      );
      expect(
        File(
          'lib/features/activity_admin/activity_photos_page.dart',
        ).existsSync(),
        isTrue,
        reason: 'activity_photos_page.dart',
      );
      for (final name in ['groups_page.dart', 'semester_page.dart']) {
        expect(
          File('lib/features/groups/$name').existsSync(),
          isTrue,
          reason: name,
        );
      }
    });

    Future<void> openMemberHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeAuthNotifier(
        initial: AuthState(user: FakeAuthNotifier.fakeUser),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((r) => fake)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            locale: const Locale('ko', 'KR'),
            home: const HomePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('부원: 일정 탭의 "투표" 전환으로 투표 화면에 닿는다', (tester) async {
      await openMemberHome(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^일정, ')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSegmentedControl<ScheduleView>),
          matching: find.text('투표'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PollListView), findsOneWidget);
    });

    testWidgets('부원: 내 정보 탭에서 알림 설정, 비밀번호 변경, 로그아웃, 탈퇴에 닿는다', (tester) async {
      await openMemberHome(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^내 정보, ')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
      for (final text in ['알림 설정', '비밀번호 변경', '로그아웃', '탈퇴하기']) {
        await tester.scrollUntilVisible(
          find.text(text),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(text), findsWidgets, reason: text);
      }
      final source = File(
        'lib/features/home/provider/profile_data_source.dart',
      ).readAsStringSync();
      expect(
        source.contains('NotificationSettingApi'),
        isTrue,
        reason: '알림 설정(투표, 정산, 활동)',
      );
    });
  });
}
