import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/poll_create_page.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 투표 만들기의 마감 시각 처리: 스위치를 켰는데 시각이 비면 막고, 서버가 지난 시각을 거절하면(INVALID_CLOSE_TIME)
/// 구체적인 문구를 마감 시각 칸 아래에 보인다. 입력값은 그대로 남고 기기 시계로 미리 막지 않는다.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late FakePollNotifier polls;
  late HttpClientAdapter original;
  setUp(() => original = ApiClient.instance.httpClientAdapter);
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Future<void> open(
    WidgetTester tester, {
    PollCreatePreset? preset,
    Size size = const Size(390, 1600),
    bool real = false,
    void Function(FakePollNotifier)? tweak,
  }) async {
    FlutterSecureStorage.setMockInitialValues({});
    polls = FakePollNotifier();
    tweak?.call(polls);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          pollProvider.overrideWith((r) => real ? PollNotifier() : polls),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          home: PollCreatePage(preset: preset),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.text(t);
  Finder submit() => find.widgetWithText(SmashButton, '등록');
  Future<void> tapSubmit(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      submit(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(submit());
    await tester.pumpAndSettle();
  }

  const filled = PollCreatePreset(
    title: 'MT 날짜',
    description: '가능한 날짜',
    options: ['토요일', '일요일'],
    anonymous: true,
    hasDeadline: true,
  );
  final past = DateTime(2000, 1, 1, 10, 0);
  final future = DateTime(2030, 1, 1, 10, 0);

  group('마감 시간 설정을 켰는데 시각이 비어 있음', () {
    testWidgets('등록을 눌러도 서버로 아무 호출도 가지 않고 마감 시각 칸 아래에 알린다', (tester) async {
      await open(tester, preset: filled);
      expect(text('마감 시각을 골라 주세요.'), findsNothing, reason: '누르기 전에는 없다');
      await tapSubmit(tester);
      expect(polls.createCalls, isEmpty);
      expect(text('마감 시각을 골라 주세요.'), findsOneWidget);
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
      // 입력값은 그대로이다
      expect(find.text('MT 날짜'), findsOneWidget);
      expect(find.text('토요일'), findsOneWidget);
    });

    testWidgets('오류가 나면 마감 시각 칸이 화면에 보인다 (스크롤된다)', (tester) async {
      await open(tester, preset: filled, size: const Size(390, 520));
      await tapSubmit(tester);
      final field = tester.getRect(find.byType(SmashDateTimeField));
      expect(field.top, greaterThanOrEqualTo(0));
      expect(field.bottom, lessThanOrEqualTo(520));
      expect(text('마감 시각을 골라 주세요.'), findsOneWidget);
    });

    testWidgets('스크린리더가 오류를 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, preset: filled);
      await tapSubmit(tester);
      expect(
        find.bySemanticsLabel(RegExp('오류: 마감 시각을 골라 주세요.')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('스위치를 끄면 오류가 사라지고 마감 없이 등록된다', (tester) async {
      await open(tester, preset: filled);
      await tapSubmit(tester);
      expect(text('마감 시각을 골라 주세요.'), findsOneWidget);
      await tester.tap(find.byType(SmashSwitchRow).at(1));
      await tester.pumpAndSettle();
      expect(text('마감 시각을 골라 주세요.'), findsNothing);
      await tapSubmit(tester);
      expect(polls.createCalls, hasLength(1));
      expect(polls.createCalls.single.closedAt, isNull);
      expect(polls.createCalls.single.title, 'MT 날짜');
    });

    testWidgets('스위치를 껐다 켜도 오류는 다시 나타나지 않는다 (누르기 전까지)', (tester) async {
      await open(tester, preset: filled);
      await tapSubmit(tester);
      await tester.tap(find.byType(SmashSwitchRow).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SmashSwitchRow).at(1));
      await tester.pumpAndSettle();
      expect(text('마감 시각을 골라 주세요.'), findsNothing);
    });

    testWidgets('제목이 비어 있으면 제목 오류가 먼저이고 마감 시각 오류도 함께 보인다', (tester) async {
      await open(
        tester,
        preset: const PollCreatePreset(options: ['가', '나'], hasDeadline: true),
      );
      await tapSubmit(tester);
      expect(text('제목을 입력해 주세요.'), findsOneWidget);
      expect(text('마감 시각을 골라 주세요.'), findsOneWidget);
      expect(polls.createCalls, isEmpty);
    });

    testWidgets('시각을 고르면 그대로 보낸다 (마감 시각을 골랐으면 오류가 없다)', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: future,
        ),
      );
      await tapSubmit(tester);
      expect(text('마감 시각을 골라 주세요.'), findsNothing);
      expect(polls.createCalls.single.closedAt, future.toIso8601String());
    });

    testWidgets('스위치가 꺼져 있으면 시각이 없어도 오류가 없고 마감 없이 등록된다', (tester) async {
      await open(
        tester,
        preset: const PollCreatePreset(title: 'MT', options: ['가', '나']),
      );
      await tapSubmit(tester);
      expect(polls.createCalls.single.closedAt, isNull);
      expect(find.textContaining('마감 시각을'), findsNothing);
    });
  });

  group('서버가 마감 시각을 거절함 (INVALID_CLOSE_TIME)', () {
    void rejectCloseTime(FakePollNotifier p) {
      p.onCreate = (self) async {
        self.setState(
          self.state.copyWith(
            errorMessage: '투표 생성에 실패했습니다.',
            createErrorCode: 'INVALID_CLOSE_TIME',
          ),
        );
        return false;
      };
    }

    testWidgets('구체적인 문구가 마감 시각 칸 아래에 보이고 일반 실패 안내는 없다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT 날짜',
          options: const ['토요일', '일요일'],
          hasDeadline: true,
          closedAt: past,
        ),
        tweak: rejectCloseTime,
      );
      await tapSubmit(tester);
      expect(text('마감 시각은 지금보다 늦게 정해 주세요.'), findsOneWidget);
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
      expect(find.byType(PollCreatePage), findsOneWidget);
    });

    testWidgets('기기 시계로 미리 막지 않는다: 지난 시각도 그대로 서버에 보낸다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: past,
        ),
      );
      await tapSubmit(tester);
      expect(polls.createCalls, hasLength(1));
      expect(polls.createCalls.single.closedAt, past.toIso8601String());
    });

    testWidgets('입력한 값(제목, 설명, 선택지, 기명 여부, 마감 시각)이 그대로 남는다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT 날짜',
          description: '가능한 날짜',
          options: const ['토요일', '일요일'],
          anonymous: true,
          hasDeadline: true,
          closedAt: past,
        ),
        tweak: rejectCloseTime,
      );
      await tapSubmit(tester);
      expect(find.text('MT 날짜'), findsOneWidget);
      expect(find.text('가능한 날짜'), findsOneWidget);
      expect(find.text('토요일'), findsOneWidget);
      expect(find.text('일요일'), findsOneWidget);
      final switches = tester
          .widgetList<SmashSwitchRow>(find.byType(SmashSwitchRow))
          .map((s) => s.value)
          .toList();
      expect(switches, [
        true,
        true,
        true,
      ], reason: '익명, 마감 시간 설정, 알림이 그대로 켜져 있다');
      expect(
        tester
            .widget<SmashDateTimeField>(find.byType(SmashDateTimeField))
            .value,
        past,
      );
    });

    testWidgets('마감 시각 칸이 화면에 보인다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: past,
        ),
        size: const Size(390, 520),
        tweak: rejectCloseTime,
      );
      await tapSubmit(tester);
      final field = tester.getRect(find.byType(SmashDateTimeField));
      expect(field.top, greaterThanOrEqualTo(0));
      expect(field.bottom, lessThanOrEqualTo(520));
    });

    testWidgets('스크린리더가 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: past,
        ),
        tweak: rejectCloseTime,
      );
      await tapSubmit(tester);
      expect(
        find.bySemanticsLabel(RegExp('오류: 마감 시각은 지금보다 늦게 정해 주세요.')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('스위치를 끄면 오류가 사라지고 다시 등록하면 마감 없이 보낸다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: past,
        ),
        tweak: rejectCloseTime,
      );
      await tapSubmit(tester);
      await tester.tap(find.byType(SmashSwitchRow).at(1));
      await tester.pumpAndSettle();
      expect(text('마감 시각은 지금보다 늦게 정해 주세요.'), findsNothing);
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
      polls.onCreate = null;
      await tapSubmit(tester);
      expect(polls.createCalls.last.closedAt, isNull);
    });

    testWidgets('마감 시각 말고 다른 이유의 실패는 일반 안내이다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: future,
        ),
        tweak: (p) => p.onCreate = (self) async {
          self.setState(
            self.state.copyWith(
              errorMessage: '투표 생성에 실패했습니다.',
              createErrorCode: 'INVALID_INPUT',
            ),
          );
          return false;
        },
      );
      await tapSubmit(tester);
      expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.textContaining('마감 시각은 지금보다'), findsNothing);
    });

    testWidgets(
      '진짜 notifier와 가짜 서버: 400 INVALID_CLOSE_TIME이 마감 시각 칸 아래 문구가 된다',
      (tester) async {
        final http = FakeHttpAdapter(
          (o) async => jsonResponse(400, {
            'success': false,
            'error': {
              'code': 'INVALID_CLOSE_TIME',
              'message': '마감 시각은 지금보다 이후로 설정해 주세요.',
            },
          }),
        );
        ApiClient.instance.httpClientAdapter = http;
        await open(
          tester,
          real: true,
          preset: PollCreatePreset(
            title: 'MT',
            options: const ['가', '나'],
            hasDeadline: true,
            closedAt: past,
          ),
        );
        await tapSubmit(tester);
        expect(http.requests.single.method, 'POST');
        expect(http.requests.single.path, endsWith('/admin/polls'));
        expect(text('마감 시각은 지금보다 늦게 정해 주세요.'), findsOneWidget);
        expect(
          find.textContaining('이후로 설정해 주세요'),
          findsNothing,
          reason: '서버 문구를 그대로 보이지 않는다',
        );
        expect(text('투표를 만들지 못했어요. 잠시 후 다시 시도해 주세요.'), findsNothing);
      },
    );
  });

  group('갤러리 미리 넣는 값', () {
    testWidgets('closeTimeRejected는 열자마자 서버가 거절한 모습이다', (tester) async {
      await open(
        tester,
        preset: PollCreatePreset(
          title: 'MT',
          options: const ['가', '나'],
          hasDeadline: true,
          closedAt: past,
          closeTimeRejected: true,
        ),
      );
      expect(text('마감 시각은 지금보다 늦게 정해 주세요.'), findsOneWidget);
    });

    testWidgets('submitOnOpen과 마감 켜짐은 열자마자 시각 오류를 보인다 (서버는 부르지 않는다)', (
      tester,
    ) async {
      await open(
        tester,
        preset: const PollCreatePreset(
          title: 'MT',
          options: ['가', '나'],
          hasDeadline: true,
          submitOnOpen: true,
        ),
      );
      expect(text('마감 시각을 골라 주세요.'), findsOneWidget);
      expect(polls.createCalls, isEmpty);
    });
  });
}
