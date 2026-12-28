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
import 'package:app/features/home/page/home_transport_group.dart';
import 'package:app/features/settlement/settlement_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 활동 카드 안의 호차 영역(S3b-2): 대기, 배정됨, 불러오는 중, 불러오기 실패.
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

  test('소스에 어두운 옛 팔레트와 투표색, 성공색이 없다 (새 시트 3개와 호차 영역)', () {
    for (final path in [
      'lib/features/home/page/home_transport_group.dart',
      'lib/features/home/page/carryover_sheet.dart',
      'lib/features/home/page/travel_sheet.dart',
    ]) {
      final code = File(path)
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code, isNot(contains('AppColors')), reason: path);
      expect(code, isNot(contains('app_theme')), reason: path);
      expect(
        code,
        isNot(contains('SmashColors.poll')),
        reason: '$path: 투표색은 쓰지 않는다',
      );
      expect(code, isNot(contains('SmashColors.success')), reason: path);
      expect(code, isNot(contains('SmashBadgeTone.poll')), reason: path);
      expect(code, isNot(contains('SmashBadgeTone.success')), reason: path);
      expect(
        code,
        isNot(contains('showDialog')),
        reason: '$path: 대화상자가 아니라 시트',
      );
    }
  });

  test('옛 조각 파일과 옛 대화상자는 없다', () {
    expect(
      File('lib/features/home/page/home_legacy_parts.dart').existsSync(),
      isFalse,
    );
    expect(
      File('lib/features/home/page/carryover_dialog.dart').existsSync(),
      isFalse,
    );
  });

  final group1 = TransportGroupInfo(
    groupId: 1,
    groupNumber: 2,
    members: [
      TransportMemberInfo(userId: 1, name: '테스트'),
      TransportMemberInfo(userId: 5, name: '김하늘'),
    ],
  );

  late FakeTransportNotifier transport;

  Future<void> open(
    WidgetTester tester, {
    FakeTransportNotifier? notifier,
    UserInfo? user,
    double width = 360,
    double scale = 1.0,
    bool settle = true,
  }) async {
    transport = notifier ?? FakeTransportNotifier();
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (ref) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          activityProvider.overrideWith((ref) => FakeActivityNotifier()),
          transportByActivityProvider.overrideWith((ref, id) => transport),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: const Scaffold(
            backgroundColor: SmashColors.surface,
            body: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: HomeTransportGroup(activityId: 1),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }

  BoxDecoration? decorationBehind(WidgetTester tester, Finder inner) {
    final box = tester.widgetList<DecoratedBox>(
      find.ancestor(of: inner, matching: find.byType(DecoratedBox)),
    );
    return box.isEmpty ? null : box.first.decoration as BoxDecoration;
  }

  group('대기', () {
    testWidgets('시계 아이콘과 "호차 배정을 기다리고 있어요" (중립 회색 면)', (tester) async {
      await open(tester);
      expect(find.text('호차 배정을 기다리고 있어요'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(find.byIcon(Icons.directions_car), findsNothing);
      expect(
        decorationBehind(tester, find.text('호차 배정을 기다리고 있어요'))!.color,
        SmashColors.background,
      );
      expect(find.text('택시 그룹 배정 대기 중'), findsNothing, reason: '옛 말투는 없다');
    });

    testWidgets('열 때 호차를 한 번 불러온다 (이 활동의 id로)', (tester) async {
      await open(tester);
      expect(transport.loadCalls, [1]);
    });

    testWidgets('대기에는 정산 버튼이 없다', (tester) async {
      await open(tester);
      expect(find.text('택시비 정산'), findsNothing);
    });
  });

  group('배정됨', () {
    testWidgets('N호차 제목, 인원수 배지(중립), 이름표(내 이름은 연한 주색), 정산 버튼(보조 알약)이 맨 아래', (
      tester,
    ) async {
      await open(tester, notifier: FakeTransportNotifier([group1]));
      expect(find.text('2호차'), findsOneWidget);
      expect(find.byIcon(Icons.directions_car), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsNothing);
      final badges = tester
          .widgetList<SmashBadge>(find.byType(SmashBadge))
          .map((b) => (b.label, b.tone))
          .toList();
      expect(badges, [
        ('2명', SmashBadgeTone.neutral),
        ('테스트', SmashBadgeTone.info),
        ('김하늘', SmashBadgeTone.neutral),
      ]);
      final button = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '택시비 정산'),
      );
      expect(button.variant, SmashButtonVariant.secondary);
      expect(
        tester.getTopLeft(find.text('택시비 정산')).dy,
        greaterThan(tester.getBottomLeft(find.text('김하늘')).dy),
        reason: '정산 버튼은 호차 영역 맨 아래',
      );
      expect(
        decorationBehind(tester, find.text('2호차'))!.color,
        SmashColors.brandTintSoft,
      );
    });

    testWidgets('이름이 나와 같은 다른 부원의 이름표는 내 색이 아니다 (id로 본다)', (tester) async {
      await open(
        tester,
        notifier: FakeTransportNotifier([
          TransportGroupInfo(
            groupId: 1,
            groupNumber: 2,
            members: [
              TransportMemberInfo(userId: 1, name: '테스트'),
              TransportMemberInfo(userId: 5, name: '테스트'),
            ],
          ),
        ]),
      );
      final tones = tester
          .widgetList<SmashBadge>(find.widgetWithText(SmashBadge, '테스트'))
          .map((b) => b.tone);
      expect(tones, [SmashBadgeTone.info, SmashBadgeTone.neutral]);
    });

    testWidgets('구성원 1명', (tester) async {
      await open(
        tester,
        notifier: FakeTransportNotifier([
          TransportGroupInfo(
            groupId: 1,
            groupNumber: 1,
            members: [TransportMemberInfo(userId: 1, name: '테스트')],
          ),
        ]),
      );
      expect(find.text('1명'), findsOneWidget);
      expect(find.text('1호차'), findsOneWidget);
    });

    testWidgets('"택시비 정산"을 누르면 정산 화면이 열린다 (기능 그대로)', (tester) async {
      await open(tester, notifier: FakeTransportNotifier([group1]));
      await tester.tap(find.text('택시비 정산'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SettlementPage), findsOneWidget);
    });

    testWidgets('대기와 배정됨은 아이콘과 문구가 다르다 (색뿐이 아니다)', (tester) async {
      await open(tester);
      final waiting = (
        find.byIcon(Icons.schedule).evaluate().length,
        find.text('호차 배정을 기다리고 있어요').evaluate().length,
      );
      await open(tester, notifier: FakeTransportNotifier([group1]));
      final assigned = (
        find.byIcon(Icons.schedule).evaluate().length,
        find.text('호차 배정을 기다리고 있어요').evaluate().length,
      );
      expect(waiting, (1, 1));
      expect(assigned, (0, 0));
    });

    testWidgets('이 영역은 투표색(청록)과 성공색(초록)을 쓰지 않는다', (tester) async {
      await open(tester, notifier: FakeTransportNotifier([group1]));
      final forbidden = {
        SmashColors.poll,
        SmashColors.pollTint,
        SmashColors.pollBar,
        SmashColors.success,
        SmashColors.successBg,
      };
      for (final e in find.byType(DecoratedBox).evaluate()) {
        final d = (e.widget as DecoratedBox).decoration;
        if (d is BoxDecoration && d.color != null) {
          expect(forbidden.contains(d.color), isFalse);
        }
      }
      for (final e in find.byType(Icon).evaluate()) {
        expect(forbidden.contains((e.widget as Icon).color), isFalse);
      }
    });
  });

  group('불러오는 중과 실패', () {
    testWidgets('불러오는 중: 자리 표시 (대기 문구로 보이지 않는다, 스크린리더는 불러오는 중이라고 읽는다)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        notifier: FakeTransportNotifier.withState(loading: true),
        settle: false,
      );
      expect(find.text('호차 배정을 기다리고 있어요'), findsNothing);
      expect(find.bySemanticsLabel('호차를 불러오고 있어요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('불러오기 실패: 안내와 다시 시도 (대기 문구로 보이지 않는다)', (tester) async {
      await open(
        tester,
        notifier: FakeTransportNotifier.withState(error: '그룹 정보를 불러오지 못했습니다.'),
      );
      expect(find.text('호차를 불러오지 못했어요'), findsOneWidget);
      expect(find.text('호차 배정을 기다리고 있어요'), findsNothing);
      expect(find.text('다시 시도'), findsOneWidget);
    });

    testWidgets('다시 시도하면 같은 호차 조회를 다시 부르고 결과로 바뀐다', (tester) async {
      await open(
        tester,
        notifier: FakeTransportNotifier.withState(error: '실패'),
      );
      expect(transport.loadCalls.length, 1);
      transport.onLoad = (self, id) async =>
          self.setTransport(groups: [group1]);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(transport.loadCalls.length, 2);
      expect(find.text('호차를 불러오지 못했어요'), findsNothing);
      expect(find.text('2호차'), findsOneWidget);
    });

    testWidgets('배정 정보가 이미 있으면 다시 불러오다 실패해도 호차가 그대로 보인다', (tester) async {
      await open(
        tester,
        notifier: FakeTransportNotifier.withState(
          groups: [group1],
          error: '실패',
        ),
      );
      expect(find.text('2호차'), findsOneWidget);
      expect(find.text('호차를 불러오지 못했어요'), findsNothing);
    });
  });

  testWidgets('로그인 정보가 없으면 아무것도 그리지 않는다', (tester) async {
    transport = FakeTransportNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => FakeAuthNotifier()),
          activityProvider.overrideWith((ref) => FakeActivityNotifier()),
          transportByActivityProvider.overrideWith((ref, id) => transport),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: const Scaffold(body: HomeTransportGroup(activityId: 1)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('호차 배정을 기다리고 있어요'), findsNothing);
  });

  group('긴 이름과 큰 글자', () {
    final long = TransportGroupInfo(
      groupId: 1,
      groupNumber: 12,
      members: [
        TransportMemberInfo(userId: 1, name: '아주아주긴이름을가진부원입니다정말로길어요'),
        TransportMemberInfo(userId: 5, name: '또다른아주긴이름의부원입니다정말로길어요'),
        TransportMemberInfo(userId: 6, name: '김'),
      ],
    );
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('폭 $width 글자 $scale배: 이름이 잘리지 않고 줄바꿈된다, 넘치지 않는다', (
          tester,
        ) async {
          await open(
            tester,
            notifier: FakeTransportNotifier([long]),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          for (final name in [
            '아주아주긴이름을가진부원입니다정말로길어요',
            '또다른아주긴이름의부원입니다정말로길어요',
          ]) {
            final rect = tester.getRect(find.text(name));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(width + 0.5), reason: name);
            final paragraph = tester.renderObject<RenderParagraph>(
              find
                  .descendant(
                    of: find.text(name),
                    matching: find.byType(RichText),
                  )
                  .first,
            );
            expect(paragraph.didExceedMaxLines, isFalse, reason: '말줄임 없음');
          }
          expect(
            tester.getSize(find.widgetWithText(SmashButton, '택시비 정산')).height,
            greaterThanOrEqualTo(48),
          );
        });
      }
    }
  });
}
