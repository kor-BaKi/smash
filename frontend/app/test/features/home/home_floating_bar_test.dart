import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/admin_menu_page.dart';
import 'package:app/features/home/page/home_page.dart';
import 'package:app/features/home/page/legacy_tab_frame.dart';
import 'package:app/features/home/page/schedule_tab.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 진짜 홈 셸의 모든 탭에서 마지막 내용이 떠 있는 탭 막대에 가리지 않는다.
/// 새 디자인 탭(홈, 운영)은 끝까지 스크롤했을 때 마지막 항목이 막대 위에 오고,
/// 옛 화면 탭(일정의 달력과 투표, 내 정보)은 옛 화면 자체가 막대 위에서 끝난다 (어두운 바탕만 막대 뒤로 이어진다).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  // (이름, 크기, 위 안전 영역, 아래 안전 영역)
  const devices = <(String, Size, double, double)>[
    ('320×568', Size(320, 568), 44, 34),
    ('360×640(아래 여백 없음)', Size(360, 640), 24, 0),
    ('390×844', Size(390, 844), 47, 34),
  ];

  Future<void> open(
    WidgetTester tester,
    HomeTab tab, {
    required (String, Size, double, double) device,
    double scale = 1.0,
    bool admin = false,
    ScheduleView view = ScheduleView.calendar,
  }) async {
    tester.view.physicalSize = device.$2;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: admin ? galleryAdminWithGroup : galleryMemberWithGroup,
              ),
            ),
          ),
          activityProvider.overrideWith(
            (r) => FakeActivityNotifier(
              activities: [
                galleryActivity(response: 'REGULAR', travel: 'TOGETHER'),
                galleryActivity(id: 2, group: '화 15:30 조'),
                galleryActivity(id: 3, group: '수 13:30 조'),
              ],
            ),
          ),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('ko', 'KR'),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(top: device.$3, bottom: device.$4),
              viewPadding: EdgeInsets.only(top: device.$3, bottom: device.$4),
              textScaler: TextScaler.linear(scale),
            ),
            child: app!,
          ),
          home: HomePage(
            initialTab: tab,
            tabBuilder: (context, t, user) => t == HomeTab.schedule
                ? ScheduleTab(initialView: view)
                : buildHomeTab(context, t, user),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double capsuleTop(WidgetTester tester) =>
      tester.getRect(find.byKey(SmashBottomNav.barKey)).top;

  Future<void> scrollToEnd(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
    }
  }

  /// 옛 화면은 이 검사와 상관없는 넘침(옛 달력, 옛 설정의 큰 글자)이 있을 수 있어 오류를 따로 모은다
  Future<void> ignoringLegacyErrors(Future<void> Function() body) async {
    final original = FlutterError.onError;
    FlutterError.onError = (_) {};
    try {
      await body();
    } finally {
      FlutterError.onError = original;
    }
  }

  for (final device in devices) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('홈 탭 ${device.$1} 글자 $scale배: 끝까지 밀면 마지막 활동 카드가 막대 위에 있다', (
        tester,
      ) async {
        await open(tester, HomeTab.home, device: device, scale: scale);
        await scrollToEnd(tester);
        // 다른 조 활동이 없으므로 마지막 내용은 마지막 활동 카드다
        final cards = find.byType(HomeActivityCard);
        final bottom = [
          for (final e in cards.evaluate())
            tester.getRect(find.byWidget(e.widget)).bottom,
        ].reduce((a, b) => a > b ? a : b);
        expect(bottom, lessThanOrEqualTo(capsuleTop(tester)));
        expect(tester.takeException(), isNull);
      });

      testWidgets('내 정보 탭 ${device.$1} 글자 $scale배: 끝까지 밀면 탈퇴와 앱 버전이 막대 위에 있다', (
        tester,
      ) async {
        await open(tester, HomeTab.profile, device: device, scale: scale);
        await scrollToEnd(tester);
        final withdraw = find.ancestor(
          of: find.text('탈퇴하기'),
          matching: find.byType(SmashPanel),
        );
        expect(
          tester.getRect(withdraw).bottom,
          lessThanOrEqualTo(capsuleTop(tester)),
        );
        expect(
          tester.getRect(find.text('버전 1.2.3')).bottom,
          lessThanOrEqualTo(capsuleTop(tester)),
          reason: '앱 버전은 맨 아래에 있고 막대에 가리지 않는다',
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('운영 탭 ${device.$1} 글자 $scale배: 마지막 항목이 막대 위에 있다', (
        tester,
      ) async {
        await open(
          tester,
          HomeTab.admin,
          device: device,
          scale: scale,
          admin: true,
        );
        await scrollToEnd(tester);
        final label = adminMenuSections.last.items.last.label;
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(SmashMenuTile),
        );
        expect(
          tester.getRect(row).bottom,
          lessThanOrEqualTo(capsuleTop(tester)),
        );
        expect(tester.takeException(), isNull);
      });
    }

    for (final (name, tab, view) in [
      ('일정(달력)', HomeTab.schedule, ScheduleView.calendar),
      ('일정(투표)', HomeTab.schedule, ScheduleView.polls),
    ]) {
      testWidgets(
        '옛 화면 $name ${device.$1}: 옛 내용은 막대 위에서 끝나고 어두운 바탕만 막대 뒤로 이어진다',
        (tester) async {
          await ignoringLegacyErrors(() async {
            await open(tester, tab, device: device, view: view);
          });
          final frame = find.byType(LegacyTabFrame);
          expect(frame, findsOneWidget);
          final backdrop = find
              .descendant(of: frame, matching: find.byType(ColoredBox))
              .first;
          expect(
            tester.getRect(backdrop).bottom,
            device.$2.height,
            reason: '어두운 바탕은 화면 끝까지 (막대 뒤로 이어진다)',
          );
          expect(tester.widget<ColoredBox>(backdrop).color, AppColors.bg);
          final safe = find
              .descendant(of: frame, matching: find.byType(SafeArea))
              .first;
          final content = find
              .descendant(of: safe, matching: find.byType(Scaffold))
              .first;
          expect(
            tester.getRect(content).bottom,
            lessThanOrEqualTo(capsuleTop(tester)),
            reason: '옛 화면은 막대 위에서 끝난다',
          );
        },
      );
    }
  }
}
