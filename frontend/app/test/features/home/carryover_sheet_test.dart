import 'dart:async';

import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:app/features/home/model/carryover_candidate_model.dart';
import 'package:app/features/home/model/guarantee_period.dart';
import 'package:app/features/home/page/carryover_sheet.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';

/// 이월 시트: 후보를 고르고 "이월하기"를 눌러야 확정한다 (두 단계). 서버 호출과 보내는 값은 예전과 같다.
void main() {
  setUpAll(loadPretendard);

  CarryoverCandidate future(int id, String date) =>
      CarryoverCandidate(targetActivityId: id, date: date, status: 'FUTURE');
  CarryoverCandidate past(int id, String date) => CarryoverCandidate(
    targetActivityId: id,
    date: date,
    status: 'PAST_ABSENT',
  );

  final november = GuaranteePeriod(
    start: DateTime(2026, 11, 1),
    end: DateTime(2026, 11, 30),
    label: '11월',
  );
  final round = GuaranteePeriod(
    start: DateTime(2026, 11, 9),
    end: DateTime(2026, 12, 11),
    label: '2차 회비',
    isRound: true,
    roundId: 2,
  );

  late FakeActivityNotifier fake;
  bool? result;

  Future<void> open(
    WidgetTester tester, {
    List<CarryoverCandidate> candidates = const [],
    bool loading = false,
    bool failed = false,
    double width = 360,
    double scale = 1.0,
    FakeActivityNotifier? notifier,
    GuaranteePeriod? period,
  }) async {
    result = null;
    fake =
        notifier ??
        FakeActivityNotifier(
          candidates: candidates,
          candidatesLoading: loading,
          candidatesFailed: failed,
        );
    fake.period = period;
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [activityProvider.overrideWith((r) => fake)],
        child: MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => result = await showCarryoverSheet(
                    context,
                    activityId: 1,
                    activityDate: '2026-11-26',
                    groupLabel: '수 1-3시 조',
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    if (loading) {
      // 자리 표시는 계속 움직인다
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    } else {
      await tester.pumpAndSettle();
    }
  }

  Finder text(String t) => find.text(t);
  Finder confirm() => find.widgetWithText(SmashButton, '이월하기');
  bool enabled(WidgetTester tester) =>
      tester.widget<SmashButton>(confirm()).onPressed != null;

  group('날짜 문구', () {
    test('서버가 준 날짜에서 요일을 계산한다 (시각은 만들지 않는다)', () {
      expect(carryoverDateLabel('2026-11-19'), '11월 19일 (목)');
      expect(carryoverDateLabel('2026-12-20'), '12월 20일 (일)');
      expect(carryoverDateLabel('2026-12-05'), '12월 5일 (토)');
      expect(carryoverDateSpoken('2026-11-19'), '11월 19일 목요일');
    });
    test('읽지 못하는 날짜는 받은 글자 그대로', () {
      expect(carryoverDateLabel('내일'), '내일');
      expect(carryoverDateSpoken('내일'), '내일');
    });
  });

  group('이월할 수 있는 범위', () {
    test('회차 없는 달은 "같은 달", 회차와 회차가 일부를 덮은 달은 날짜 범위, 모르면 달이라고 하지 않는다', () {
      const day = '2026-11-26';
      expect(carryoverScope(november, day), '같은 달 안에서');
      expect(carryoverScope(round, day), '11월 9일 ~ 12월 11일 안에서');
      expect(
        carryoverScope(
          GuaranteePeriod(
            start: DateTime(2026, 11, 16),
            end: DateTime(2026, 11, 30),
            label: '11월',
          ),
          day,
        ),
        '11월 16일 ~ 11월 30일 안에서',
      );
      // 회차가 우연히 한 달과 똑같아도 회차이다
      expect(
        carryoverScope(
          GuaranteePeriod(
            start: DateTime(2026, 11, 1),
            end: DateTime(2026, 11, 30),
            label: '11월 회비',
            isRound: true,
          ),
          day,
        ),
        '11월 1일 ~ 11월 30일 안에서',
      );
      expect(carryoverScope(null, day), '같은 활동 기간 안에서');
    });

    testWidgets('회차 안에서 후보가 없으면 그 날짜 범위로 안내한다', (tester) async {
      await open(tester, period: round);
      expect(
        text('11월 9일 ~ 12월 11일 안에서 놓친 활동이나 앞으로 있을 활동이 있을 때 이월할 수 있어요'),
        findsOneWidget,
      );
      expect(find.textContaining('같은 달'), findsNothing);
    });
  });

  group('상태', () {
    testWidgets('열면 후보를 서버에서 한 번 불러온다 (이 활동의 id로)', (tester) async {
      await open(tester, candidates: [past(7, '2026-11-19')]);
      expect(fake.candidateLoadCalls, [1]);
    });

    testWidgets('불러오는 중: 자리 표시이고 이월하기가 없다 (스크린리더는 불러오는 중이라고 읽는다)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, loading: true);
      expect(confirm(), findsNothing);
      expect(find.bySemanticsLabel('이월할 활동을 불러오고 있어요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('시트가 막 열린 첫 화면에는 앞서 받아 둔 후보가 아니라 자리 표시가 보인다 (불러오기가 시작되기 전)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      fake = FakeActivityNotifier(candidates: [past(7, '2026-11-19')]);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [activityProvider.overrideWith((r) => fake)],
          child: MaterialApp(
            theme: SmashTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showCarryoverSheet(
                    context,
                    activityId: 1,
                    activityDate: '2026-11-26',
                    groupLabel: '수 1-3시 조',
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(text('열기'));
      await tester.pump(); // 시트가 처음 그려진 한 프레임
      expect(find.bySemanticsLabel('이월할 활동을 불러오고 있어요'), findsOneWidget);
      expect(text('11월 19일 (목)'), findsNothing);
      await tester.pumpAndSettle();
      expect(text('11월 19일 (목)'), findsOneWidget, reason: '불러온 뒤에는 후보가 보인다');
      handle.dispose();
    });

    testWidgets('후보 없음: 안내 문구만 있고 이월하기가 없다', (tester) async {
      await open(tester, period: november);
      expect(text('이월할 수 있는 활동이 없어요'), findsOneWidget);
      expect(
        text('같은 달 안에서 놓친 활동이나 앞으로 있을 활동이 있을 때 이월할 수 있어요'),
        findsOneWidget,
      );
      expect(confirm(), findsNothing);
    });

    testWidgets('불러오기 실패: 안내와 다시 시도, 다시 시도하면 서버에서 다시 불러온다', (tester) async {
      await open(tester, failed: true);
      expect(text('이월할 활동을 불러오지 못했어요'), findsOneWidget);
      expect(fake.candidateLoadCalls.length, 1);
      fake.onLoadCandidates = (self, id) async =>
          self.setCandidates(candidates: [past(7, '2026-11-19')]);
      await tester.tap(text('다시 시도'));
      await tester.pumpAndSettle();
      expect(fake.candidateLoadCalls.length, 2);
      expect(text('이월할 활동을 불러오지 못했어요'), findsNothing);
      expect(text('11월 19일 (목)'), findsOneWidget);
    });

    testWidgets('머리에 조 이름이 한 번 보이고 후보 줄마다 반복하지 않는다', (tester) async {
      await open(
        tester,
        candidates: [past(7, '2026-11-12'), past(8, '2026-11-19')],
        period: november,
      );
      expect(text('수 1-3시 조'), findsOneWidget);
      expect(text('같은 달 안에서 보충할 수 있어요'), findsOneWidget);
    });

    testWidgets('후보 하나', (tester) async {
      await open(tester, candidates: [past(7, '2026-11-19')]);
      expect(text('참여하지 못한 활동'), findsOneWidget);
      expect(text('앞으로 있을 활동'), findsNothing, reason: '빈 묶음의 제목은 숨긴다');
      expect(text('11월 19일 (목)'), findsOneWidget);
    });

    testWidgets('두 묶음: 앞으로 있을 활동이 위, 참여하지 못한 활동이 아래, 날짜는 이른 순', (tester) async {
      await open(
        tester,
        candidates: [
          past(8, '2026-11-19'),
          future(9, '2026-11-30'),
          past(7, '2026-11-12'),
          future(10, '2026-11-26'),
        ],
      );
      double top(String t) => tester.getTopLeft(text(t)).dy;
      expect(top('앞으로 있을 활동'), lessThan(top('11월 26일 (목)')));
      expect(top('11월 26일 (목)'), lessThan(top('11월 30일 (월)')));
      expect(top('11월 30일 (월)'), lessThan(top('참여하지 못한 활동')));
      expect(top('참여하지 못한 활동'), lessThan(top('11월 12일 (목)')));
      expect(top('11월 12일 (목)'), lessThan(top('11월 19일 (목)')));
    });

    testWidgets('앞으로 있을 활동만 있으면 그 묶음 제목만 보인다', (tester) async {
      await open(tester, candidates: [future(9, '2026-11-30')]);
      expect(text('앞으로 있을 활동'), findsOneWidget);
      expect(text('참여하지 못한 활동'), findsNothing);
    });
  });

  group('고르기와 확정 (두 단계)', () {
    testWidgets('고르기 전에는 이월하기가 눌러지지 않는다', (tester) async {
      await open(tester, candidates: [past(7, '2026-11-19')]);
      expect(enabled(tester), isFalse);
      expect(fake.participateCalls, isEmpty);
    });

    testWidgets('후보를 누르면 선택 표시(체크 아이콘, 연한 주색 면)가 되고 이월하기가 눌러지지만 서버는 부르지 않는다', (
      tester,
    ) async {
      await open(
        tester,
        candidates: [past(7, '2026-11-12'), past(8, '2026-11-19')],
      );
      await tester.tap(text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      expect(enabled(tester), isTrue);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      final face = tester.widget<Container>(
        find
            .ancestor(of: text('11월 19일 (목)'), matching: find.byType(Container))
            .first,
      );
      expect((face.decoration as BoxDecoration).color, SmashColors.brandTint);
      expect(fake.participateCalls, isEmpty, reason: '고르기만으로는 확정하지 않는다');
    });

    testWidgets('다른 후보를 누르면 선택이 옮겨 간다 (하나만 선택된다)', (tester) async {
      await open(
        tester,
        candidates: [past(7, '2026-11-12'), past(8, '2026-11-19')],
      );
      await tester.tap(text('11월 12일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'CARRYOVER', 8)]);
    });

    testWidgets('스크린리더는 후보를 날짜와 요일로 읽고 선택됨을 알린다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, candidates: [past(7, '2026-11-19')]);
      expect(find.bySemanticsLabel('11월 19일 목요일'), findsOneWidget);
      await tester.tap(text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('11월 19일 목요일, 선택됨'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('이월하기를 누르면 CARRYOVER와 대상 id를 보내고 시트가 닫히며 true를 돌려준다', (
      tester,
    ) async {
      await open(tester, candidates: [future(9, '2026-11-30')]);
      await tester.tap(text('11월 30일 (월)'));
      await tester.pumpAndSettle();
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'CARRYOVER', 9)]);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(result, isTrue);
    });

    testWidgets('고르기만 하고 닫으면 서버를 부르지 않고 false를 돌려준다', (tester) async {
      await open(tester, candidates: [past(7, '2026-11-19')]);
      await tester.tap(text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.participateCalls, isEmpty);
      expect(result, isFalse);
    });

    testWidgets('바깥을 눌러 닫아도 서버를 부르지 않는다', (tester) async {
      await open(tester, candidates: [past(7, '2026-11-19')]);
      await tester.tap(text('11월 19일 (목)'));
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, isEmpty);
      expect(result, isFalse);
    });
  });

  group('확정 중과 실패', () {
    testWidgets('확정하는 동안 버튼에 처리 중 표시가 뜨고 선택 줄이 잠기며 시트는 닫히지 않는다', (
      tester,
    ) async {
      final done = Completer<ActivityFailure?>();
      await open(
        tester,
        notifier: FakeActivityNotifier(
          candidates: [past(7, '2026-11-12'), past(8, '2026-11-19')],
          onParticipate: (self, id, type, target) => done.future,
        ),
      );
      await tester.tap(text('11월 12일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(confirm());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(enabled(tester), isFalse, reason: '버튼 잠금');

      // 선택 줄 잠금: 다른 후보를 눌러도 선택이 옮겨 가지 않는다
      await tester.tap(text('11월 19일 (목)'), warnIfMissed: false);
      await tester.pump();
      expect(fake.participateCalls, [(1, 'CARRYOVER', 7)]);
      expect(
        find.bySemanticsLabel('11월 12일 목요일, 선택됨'),
        findsOneWidget,
        reason: '처음 고른 후보가 그대로 선택되어 있다',
      );
      expect(find.bySemanticsLabel('11월 19일 목요일'), findsOneWidget);

      // 닫기 시도(바깥, 뒤로 가기)도 막힌다
      await tester.tapAt(const Offset(180, 20));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(SmashSheetFrame), findsOneWidget);

      done.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(result, isTrue);
      expect(fake.participateCalls.length, 1, reason: '처리 중에 다시 보내지 않았다');
    });

    testWidgets('확정에 실패하면 시트가 남고 시트 안에 알리며 선택이 유지되고 다시 누를 수 있다', (
      tester,
    ) async {
      var attempt = 0;
      await open(
        tester,
        notifier: FakeActivityNotifier(
          candidates: [past(7, '2026-11-19')],
          onParticipate: (self, id, type, target) async {
            attempt++;
            return attempt == 1
                ? const ActivityFailure(message: '지금은 응답할 수 없어요.')
                : null;
          },
        ),
      );
      await tester.tap(text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(text('지금은 응답할 수 없어요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(enabled(tester), isTrue);
      expect(find.byIcon(Icons.check_circle), findsOneWidget, reason: '선택 유지');
      expect(result, isNull);

      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(attempt, 2);
      expect(result, isTrue);
    });

    testWidgets('이월할 수 없는 날짜이면 안내하고 후보를 다시 불러오며, 없어진 후보는 선택에서 뺀다', (
      tester,
    ) async {
      await open(
        tester,
        notifier: FakeActivityNotifier(
          candidates: [past(7, '2026-11-12'), past(8, '2026-11-19')],
          onParticipate: (self, id, type, target) async =>
              const ActivityFailure(
                code: 'INVALID_CARRYOVER_TARGET',
                message: '이월할 수 없는 날짜예요. 다시 골라 주세요.',
                reload: true,
              ),
        ),
      );
      // 다시 불러오면 7번은 이미 후보에서 빠져 있다
      fake.onLoadCandidates = (self, id) async =>
          self.setCandidates(candidates: [past(8, '2026-11-19')]);
      await tester.tap(text('11월 12일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(confirm());
      await tester.pumpAndSettle();
      expect(text('이월할 수 없는 날짜예요. 다시 골라 주세요.'), findsOneWidget);
      expect(fake.candidateLoadCalls.length, 2, reason: '후보를 다시 불러왔다');
      expect(text('11월 12일 (목)'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsNothing, reason: '선택 해제');
      expect(enabled(tester), isFalse);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });
  });

  group('폭과 글자 크기', () {
    final many = [
      future(9, '2026-11-26'),
      future(10, '2026-11-30'),
      past(7, '2026-11-05'),
      past(8, '2026-11-12'),
      past(11, '2026-11-19'),
    ];
    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('폭 $width 글자 $scale배: 넘치지 않고 후보 줄은 높이 48 이상이다', (
          tester,
        ) async {
          await open(tester, candidates: many, width: width, scale: scale);
          expect(tester.takeException(), isNull);
          for (final e in find.byType(SmashPressable).evaluate()) {
            expect(
              tester.getSize(find.byWidget(e.widget)).height,
              greaterThanOrEqualTo(48),
            );
          }
          // 끝까지 스크롤하면 이월하기가 시트 안에 닿는다
          await tester.ensureVisible(confirm());
          await tester.pump();
          expect(
            tester.getRect(confirm()).bottom,
            lessThanOrEqualTo(800.0 + 0.5),
          );
        });
      }
    }
  });
}
