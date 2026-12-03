import 'dart:io';

import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/home/page/home_legacy_parts.dart';
import 'package:app/features/home/page/taxi_settlement_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 홈의 옛 조각(호차 영역, 이동 방법 대화상자)은 D4에서 **모양만** 새 디자인으로 바꿨다.
/// 기능과 서버 호출, 문구는 그대로여야 한다. 어두운 옛 팔레트를 다시 쓰면 안 된다.
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  test('소스에 어두운 옛 팔레트(AppColors, app_theme)가 없다', () {
    final source = File(
      'lib/features/home/page/home_legacy_parts.dart',
    ).readAsStringSync();
    final code = source
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(code, isNot(contains('AppColors')));
    expect(code, isNot(contains('app_theme')));
    expect(code, isNot(contains('LegacyIsland')), reason: '어두운 섬은 없어졌다');
  });

  final group1 = TransportGroupInfo(
    groupId: 1,
    groupNumber: 2,
    members: [
      TransportMemberInfo(userId: 1, name: '테스트'),
      TransportMemberInfo(userId: 5, name: '김하늘'),
    ],
  );

  Future<FakeActivityNotifier> open(
    WidgetTester tester, {
    List<TransportGroupInfo> groups = const [],
    Widget? child,
    UserInfo? user,
  }) async {
    final activities = FakeActivityNotifier();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (ref) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          activityProvider.overrideWith((ref) => activities),
          transportByActivityProvider.overrideWith(
            (ref, id) => FakeTransportNotifier(groups),
          ),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: Scaffold(
            backgroundColor: SmashColors.background,
            body: Center(
              child: child ?? const LegacyTransportGroup(activityId: 1),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return activities;
  }

  BoxDecoration? decorationBehind(WidgetTester tester, Finder inner) {
    final box = tester.widgetList<DecoratedBox>(
      find.ancestor(of: inner, matching: find.byType(DecoratedBox)),
    );
    return box.isEmpty ? null : box.first.decoration as BoxDecoration;
  }

  group('호차 영역', () {
    testWidgets('배정 전: 연한 회색 상자에 대기 안내 (문구는 그대로, 어두운 바탕 없음)', (tester) async {
      await open(tester);
      expect(find.text('택시 그룹 배정 대기 중'), findsOneWidget);
      expect(
        decorationBehind(tester, find.text('택시 그룹 배정 대기 중'))!.color,
        SmashColors.background,
      );
    });

    testWidgets(
      '배정 후: 호차 번호와 인원, 같이 가는 사람 이름, 내 이름은 연한 주색 배지, 정산 버튼은 알약 보조 버튼',
      (tester) async {
        await open(tester, groups: [group1]);
        expect(find.text('2호차'), findsOneWidget);
        expect(find.text('2명'), findsOneWidget);
        expect(find.text('테스트'), findsOneWidget);
        expect(find.text('김하늘'), findsOneWidget);
        final mine = tester
            .widgetList<SmashBadge>(find.byType(SmashBadge))
            .toList();
        expect(mine.map((b) => (b.label, b.tone)).toList(), [
          ('테스트', SmashBadgeTone.info),
          ('김하늘', SmashBadgeTone.neutral),
        ]);
        final button = tester.widget<SmashButton>(
          find.widgetWithText(SmashButton, '택시비 정산'),
        );
        expect(button.variant, SmashButtonVariant.secondary);
      },
    );

    testWidgets('"택시비 정산"을 누르면 정산 화면이 열린다 (기능 그대로)', (tester) async {
      await open(tester, groups: [group1]);
      await tester.tap(find.text('택시비 정산'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(TaxiSettlementPage), findsOneWidget);
    });

    testWidgets('로그인 정보가 없으면 아무것도 그리지 않는다', (tester) async {
      final activities = FakeActivityNotifier();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => FakeAuthNotifier()),
            activityProvider.overrideWith((ref) => activities),
            transportByActivityProvider.overrideWith(
              (ref, id) => FakeTransportNotifier(),
            ),
          ],
          child: MaterialApp(
            theme: SmashTheme.light(),
            home: const Scaffold(body: LegacyTransportGroup(activityId: 1)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('택시 그룹 배정 대기 중'), findsNothing);
    });

    for (final width in [320.0, 360.0]) {
      testWidgets('폭 $width, 글자 2.0배, 긴 이름: 넘치지 않는다', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => FakeAuthNotifier(
                  initial: AuthState(user: galleryMemberWithGroup),
                ),
              ),
              activityProvider.overrideWith((ref) => FakeActivityNotifier()),
              transportByActivityProvider.overrideWith(
                (ref, id) => FakeTransportNotifier([
                  TransportGroupInfo(
                    groupId: 1,
                    groupNumber: 12,
                    members: [
                      TransportMemberInfo(userId: 1, name: '아주아주긴이름을가진부원'),
                      TransportMemberInfo(userId: 5, name: '또다른긴이름의부원입니다'),
                    ],
                  ),
                ]),
              ),
            ],
            child: MaterialApp(
              theme: SmashTheme.light(),
              builder: (context, app) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: app!,
              ),
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: LegacyTransportGroup(activityId: 1),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('이동 방법 대화상자', () {
    Future<FakeActivityNotifier> openDialog(WidgetTester tester) async {
      late BuildContext captured;
      final activities = await open(
        tester,
        child: Consumer(
          builder: (context, ref, _) {
            captured = context;
            return TextButton(
              onPressed: () => showLegacyTravelTypeDialog(context, ref, 7),
              child: const Text('열기'),
            );
          },
        ),
      );
      expect(captured, isNotNull);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      return activities;
    }

    testWidgets('문구는 그대로이고 새 대화상자(흰 면, 알약 버튼)로 뜬다', (tester) async {
      await openDialog(tester);
      expect(find.byType(SmashDialog), findsOneWidget);
      expect(find.text('이동 방법을 선택해주세요'), findsOneWidget);
      expect(find.text('정문에서 함께 이동하시나요?'), findsOneWidget);
      expect(find.text('같이 가겠습니다'), findsOneWidget);
      expect(find.text('따로 가겠습니다'), findsOneWidget);
    });

    testWidgets('같이 가겠습니다 → TOGETHER를 보내고 닫힌다', (tester) async {
      final activities = await openDialog(tester);
      await tester.tap(find.text('같이 가겠습니다'));
      await tester.pumpAndSettle();
      expect(activities.travelCalls, [(7, 'TOGETHER')]);
      expect(find.byType(SmashDialog), findsNothing);
    });

    testWidgets('따로 가겠습니다 → ALONE을 보내고 닫힌다', (tester) async {
      final activities = await openDialog(tester);
      await tester.tap(find.text('따로 가겠습니다'));
      await tester.pumpAndSettle();
      expect(activities.travelCalls, [(7, 'ALONE')]);
    });

    testWidgets('바깥을 눌러도 닫히지 않는다 (고를 때까지 남는다)', (tester) async {
      final activities = await openDialog(tester);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(SmashDialog), findsOneWidget);
      expect(activities.travelCalls, isEmpty);
    });
  });
}
