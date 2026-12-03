import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/model/activity_model.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump.dart';
import '../../support/screen_pump.dart';

/// 홈 활동 카드의 상태: 응답 전, 응답함, 마감, 자유활동, 이월해서 쓴 날, 이동 방법, 처리 중.
/// 카드는 서버와 시계를 모른다: 보이는 모든 것은 서버가 준 활동(TodayActivity) 값에서 나온다.
void main() {
  setUpAll(loadPretendard);

  final actions = <SmashParticipationAction>[];
  var cancels = 0;
  var travels = 0;
  var participants = 0;

  Future<void> show(
    WidgetTester tester,
    HomeActivityCardArgs args, {
    double width = 360,
    double scale = 1.0,
    bool canCarryover = true,
  }) async {
    actions.clear();
    cancels = travels = participants = 0;
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      smashHarness(
        SingleChildScrollView(
          child: HomeActivityCard(
            activity: args.activity,
            busy: args.busy,
            canCarryover: canCarryover,
            transport: args.transport,
            onAction: actions.add,
            onCancel: () => cancels++,
            onChangeTravel: () => travels++,
            onShowParticipants: () => participants++,
          ),
        ),
        width: width,
        textScale: scale,
      ),
    );
    await tester.pump();
  }

  HomeActivityCardArgs args(
    Map<String, Object?> o, {
    bool busy = false,
    Widget? transport,
  }) => HomeActivityCardArgs(
    galleryActivity(
      id: 1,
      group: (o['group'] as String?) ?? '월 13:30 조',
      type: (o['type'] as String?) ?? 'REGULAR',
      mine: (o['mine'] as bool?) ?? true,
      buttons: (o['buttons'] as List<String>?) ?? const ['ATTEND', 'ABSENT'],
      response: o['response'] as String?,
      travel: o['travel'] as String?,
      closed: (o['closed'] as bool?) ?? false,
    ),
    busy: busy,
    transport: transport,
  );

  Finder label(String text) => find.text(text);

  group('응답 전', () {
    testWidgets('제목, 마감 전 표시, 서버가 준 순서대로 참여/불참 버튼', (tester) async {
      await show(tester, args({}));
      expect(label('월 13:30 조 정규활동'), findsOneWidget);
      expect(label('내 조'), findsOneWidget, reason: '내 조 활동에는 "내 조" 배지');
      expect(label('마감 전'), findsOneWidget);
      expect(label('마감됐어요'), findsNothing);
      expect(label('참여'), findsOneWidget);
      expect(label('불참'), findsOneWidget);
      expect(label('다시 선택'), findsNothing);
      expect(label('이동 방법'), findsNothing);
      final attend = tester.getTopLeft(
        find.bySemanticsLabel(RegExp('^참여, ')).first,
      );
      final absent = tester.getTopLeft(
        find.bySemanticsLabel(RegExp('^불참, ')).first,
      );
      expect(attend.dx, lessThan(absent.dx));
    });

    testWidgets('버튼을 누르면 행동이 전달된다 (참여, 불참)', (tester) async {
      await show(tester, args({}));
      await tester.tap(find.bySemanticsLabel(RegExp('^참여, ')));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(RegExp('^불참, ')));
      await tester.pump();
      expect(actions, [
        SmashParticipationAction.attend,
        SmashParticipationAction.absent,
      ]);
    });

    testWidgets('처리 중(busy)이면 버튼이 눌러지지 않는다', (tester) async {
      await show(tester, args({}, busy: true));
      await tester.tap(
        find.bySemanticsLabel(RegExp('^참여, ')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(actions, isEmpty);
    });

    testWidgets('이월해서 쓴 날(내 조 정규활동에 이월/타조참만): 안내 문구와 두 버튼', (tester) async {
      await show(
        tester,
        args({
          'buttons': ['CARRYOVER', 'OTHER_GROUP'],
        }),
      );
      expect(
        label('이 날은 다른 날로 이월해서 쓴 날이에요. 이월하거나 타조참으로 응답해 주세요.'),
        findsOneWidget,
      );
      expect(label('이월'), findsOneWidget);
      expect(label('타조참'), findsOneWidget);
      expect(label('참여'), findsNothing);
    });

    testWidgets('다른 조 활동(이월/타조참)에는 이월한 날 안내가 없다', (tester) async {
      await show(
        tester,
        args({
          'mine': false,
          'buttons': ['CARRYOVER', 'OTHER_GROUP'],
        }),
      );
      expect(label('내 조'), findsNothing, reason: '다른 조 활동에는 "내 조" 배지가 없다');
      expect(find.textContaining('이월해서 쓴 날'), findsNothing);
    });

    testWidgets('자유활동: 이름은 자유활동이고 참여/불참 버튼', (tester) async {
      await show(
        tester,
        args({
          'type': 'FREE',
          'buttons': ['FREE_ATTEND', 'ABSENT'],
        }),
      );
      expect(label('월 13:30 조 자유활동'), findsOneWidget);
      expect(label('자유활동'), findsOneWidget, reason: '배지');
      expect(label('참여'), findsOneWidget);
      expect(find.textContaining('이월해서 쓴 날'), findsNothing);
    });

    testWidgets('서버가 모르는 버튼을 주면 버린다 (앱이 깨지지 않는다)', (tester) async {
      await show(
        tester,
        args({
          'buttons': ['ATTEND', 'SOMETHING_NEW'],
        }),
      );
      expect(label('참여'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('알 수 있는 버튼이 하나도 없으면 버튼 줄이 없다', (tester) async {
      await show(
        tester,
        args({
          'buttons': ['SOMETHING_NEW'],
        }),
      );
      expect(find.byType(SmashParticipationButtons), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('응답함', () {
    testWidgets('"참여로 응답했어요"와 다시 선택, 이동 방법 줄', (tester) async {
      await show(tester, args({'response': 'REGULAR'}));
      expect(label('참여로 응답했어요'), findsOneWidget);
      expect(label('다시 선택'), findsOneWidget);
      expect(label('이동 방법'), findsOneWidget);
      expect(find.byType(SmashParticipationButtons), findsNothing);
    });

    for (final (type, text) in [
      ('FREE_ATTEND', '자유활동 참여로 응답했어요'),
      ('REGULAR', '참여로 응답했어요'),
      ('ABSENT', '불참으로 응답했어요'),
      ('CARRYOVER', '이월로 응답했어요'),
      ('OTHER_GROUP', '타조참으로 응답했어요'),
    ]) {
      testWidgets('$type → "$text"', (tester) async {
        await show(tester, args({'response': type}));
        expect(label(text), findsOneWidget);
      });
    }

    testWidgets('응답 종류마다 아이콘이 다르다 (색뿐 아니라 아이콘과 문구로 구분한다)', (tester) async {
      final seen = <IconData>{};
      for (final (type, icon) in [
        ('REGULAR', Icons.check_circle),
        ('FREE_ATTEND', Icons.check_circle),
        ('ABSENT', Icons.remove_circle_outline),
        ('CARRYOVER', Icons.event_repeat_outlined),
        ('OTHER_GROUP', Icons.groups_outlined),
      ]) {
        await show(tester, args({'response': type}));
        expect(find.byIcon(icon), findsWidgets, reason: type);
        seen.add(icon);
      }
      expect(seen.length, 4, reason: '참여/자유활동 참여는 같은 아이콘, 나머지는 서로 다르다');
    });

    testWidgets('자유활동에는 서버가 이월과 타조참을 줘도 만들지 않는다 (자유활동은 이월 대상이 아니다)', (
      tester,
    ) async {
      await show(
        tester,
        args({
          'type': 'FREE',
          'buttons': ['FREE_ATTEND', 'ABSENT', 'CARRYOVER', 'OTHER_GROUP'],
        }),
      );
      expect(label('참여'), findsOneWidget);
      expect(label('불참'), findsOneWidget);
      expect(label('이월'), findsNothing);
      expect(label('타조참'), findsNothing);
    });

    testWidgets('조가 없는 부원(canCarryover false)에게는 이월 버튼이 없고 타조참은 남는다', (
      tester,
    ) async {
      await show(
        tester,
        args({
          'mine': false,
          'buttons': ['CARRYOVER', 'OTHER_GROUP'],
        }),
        canCarryover: false,
      );
      expect(label('이월'), findsNothing);
      expect(label('타조참'), findsOneWidget);
    });

    testWidgets('이동 방법: 참여, 이월, 타조참은 정하고 불참과 자유활동 참여는 정하지 않는다', (tester) async {
      for (final type in ['REGULAR', 'CARRYOVER', 'OTHER_GROUP']) {
        await show(tester, args({'response': type}));
        expect(label('이동 방법'), findsOneWidget, reason: type);
      }
      for (final type in ['ABSENT', 'FREE_ATTEND']) {
        await show(tester, args({'response': type}));
        expect(label('이동 방법'), findsNothing, reason: type);
      }
    });

    testWidgets('이동 방법 값: 정하지 않음(경고색, 정하기), 같이 가요, 따로 가요 (바꾸기)', (
      tester,
    ) async {
      await show(tester, args({'response': 'REGULAR'}));
      expect(label('아직 정하지 않았어요'), findsOneWidget);
      expect(label('정하기'), findsOneWidget);
      expect(
        tester.widget<Text>(label('아직 정하지 않았어요')).style?.color,
        SmashColors.warning,
      );

      await show(tester, args({'response': 'REGULAR', 'travel': 'TOGETHER'}));
      expect(label('같이 가요'), findsOneWidget);
      expect(label('바꾸기'), findsOneWidget);
      expect(label('정하기'), findsNothing);

      await show(tester, args({'response': 'REGULAR', 'travel': 'ALONE'}));
      expect(label('따로 가요'), findsOneWidget);
    });

    testWidgets('다시 선택, 정하기, 참여 현황 보기가 각각의 콜백을 부른다', (tester) async {
      await show(tester, args({'response': 'REGULAR'}));
      await tester.tap(label('다시 선택'));
      await tester.tap(label('정하기'));
      await tester.tap(label('참여 현황 보기'));
      expect([cancels, travels, participants], [1, 1, 1]);
    });

    testWidgets('처리 중이면 다시 선택과 이동 방법 버튼이 눌러지지 않는다', (tester) async {
      await show(tester, args({'response': 'REGULAR'}, busy: true));
      await tester.tap(label('정하기'), warnIfMissed: false);
      await tester.tap(find.byType(SmashButton).first, warnIfMissed: false);
      await tester.pump();
      expect([cancels, travels], [0, 0]);
    });

    testWidgets('호차 영역은 응답하고 이동 방법을 정하는 활동에서만 붙는다', (tester) async {
      const slot = Text('호차 영역');
      await show(tester, args({'response': 'REGULAR'}, transport: slot));
      expect(label('호차 영역'), findsOneWidget);
      await show(tester, args({'response': 'ABSENT'}, transport: slot));
      expect(label('호차 영역'), findsNothing);
      await show(tester, args({}, transport: slot));
      expect(label('호차 영역'), findsNothing);
    });
  });

  group('마감', () {
    testWidgets('마감, 응답함: 결과만 보이고 다시 선택도 버튼도 없다', (tester) async {
      await show(
        tester,
        args({'response': 'REGULAR', 'travel': 'ALONE', 'closed': true}),
      );
      expect(label('마감됐어요'), findsOneWidget);
      expect(label('마감 전'), findsNothing);
      expect(label('참여로 응답했어요'), findsOneWidget);
      expect(label('다시 선택'), findsNothing);
      expect(find.byType(SmashParticipationButtons), findsNothing);
      expect(
        label('따로 가요'),
        findsOneWidget,
        reason: '이동 방법은 마감 뒤에도 바꿀 수 있다 (서버 규칙)',
      );
      expect(label('바꾸기'), findsOneWidget);
    });

    testWidgets('마감, 응답 안 함: "응답 시간이 지났어요" (버튼 대신 상태를 문구로 보인다)', (
      tester,
    ) async {
      await show(tester, args({'closed': true}));
      expect(label('응답 시간이 지났어요'), findsOneWidget);
      expect(find.byType(SmashParticipationButtons), findsNothing);
      expect(label('다시 선택'), findsNothing);
    });

    testWidgets('마감 전/후는 활동의 voteClosed만 따른다 (카드는 시계를 모른다)', (tester) async {
      await show(tester, args({}));
      expect(label('마감 전'), findsOneWidget);
      await show(tester, args({'closed': true}));
      expect(label('마감됐어요'), findsWidgets);
    });
  });

  group('서버 값 변환', () {
    test('"으로/로" 조사: 받침이 있으면(ㄹ 제외) 으로, 아니면 로', () {
      expect(HomeActivityCard.withRo('참여'), '참여로');
      expect(HomeActivityCard.withRo('불참'), '불참으로');
      expect(HomeActivityCard.withRo('이월'), '이월로', reason: 'ㄹ 받침은 로');
      expect(HomeActivityCard.withRo('타조참'), '타조참으로');
    });

    test('응답 종류 → 말', () {
      expect(HomeActivityCard.responseWord('REGULAR'), '참여');
      expect(HomeActivityCard.responseWord('FREE_ATTEND'), '참여');
      expect(HomeActivityCard.responseWord('ATTEND'), '참여');
      expect(HomeActivityCard.responseWord('ABSENT'), '불참');
      expect(HomeActivityCard.responseWord('CARRYOVER'), '이월');
      expect(HomeActivityCard.responseWord('OTHER_GROUP'), '타조참');
      expect(HomeActivityCard.responseWord('X'), isNull);
    });

    test('버튼 종류 → 행동 (ATTEND, REGULAR, FREE_ATTEND는 참여)', () {
      expect(
        HomeActivityCard.actionFor('ATTEND'),
        SmashParticipationAction.attend,
      );
      expect(
        HomeActivityCard.actionFor('REGULAR'),
        SmashParticipationAction.attend,
      );
      expect(
        HomeActivityCard.actionFor('FREE_ATTEND'),
        SmashParticipationAction.attend,
      );
      expect(
        HomeActivityCard.actionFor('ABSENT'),
        SmashParticipationAction.absent,
      );
      expect(
        HomeActivityCard.actionFor('CARRYOVER'),
        SmashParticipationAction.carryover,
      );
      expect(
        HomeActivityCard.actionFor('OTHER_GROUP'),
        SmashParticipationAction.otherGroup,
      );
      expect(HomeActivityCard.actionFor('X'), isNull);
    });

    test('행동 → 서버 응답 종류: 정규활동의 참여는 REGULAR, 자유활동의 참여는 FREE_ATTEND', () {
      final regular = galleryActivity();
      final free = galleryActivity(
        type: 'FREE',
        buttons: const ['FREE_ATTEND', 'ABSENT'],
      );
      expect(
        HomeActivityCard.serverTypeFor(
          regular,
          SmashParticipationAction.attend,
        ),
        'REGULAR',
      );
      expect(
        HomeActivityCard.serverTypeFor(free, SmashParticipationAction.attend),
        'FREE_ATTEND',
      );
      expect(
        HomeActivityCard.serverTypeFor(
          regular,
          SmashParticipationAction.absent,
        ),
        'ABSENT',
      );
      expect(
        HomeActivityCard.serverTypeFor(
          regular,
          SmashParticipationAction.carryover,
        ),
        'CARRYOVER',
      );
      expect(
        HomeActivityCard.serverTypeFor(
          regular,
          SmashParticipationAction.otherGroup,
        ),
        'OTHER_GROUP',
      );
    });
  });

  group('폭 320, 글자 2.0배', () {
    for (final a in [
      <String, Object?>{},
      {'response': 'REGULAR'},
      {'response': 'REGULAR', 'travel': 'TOGETHER', 'closed': true},
      {
        'buttons': ['CARRYOVER', 'OTHER_GROUP'],
      },
      {'closed': true},
      {'group': '월요일 오후 1시 30분 정규활동 조', 'response': 'OTHER_GROUP'},
    ]) {
      testWidgets('$a: 넘침 없이 폭 안에 있다', (tester) async {
        await show(tester, args(a), width: 320, scale: 2.0);
        expect(tester.takeException(), isNull);
        final rect = tester.getRect(find.byType(HomeActivityCard));
        expect(rect.left, greaterThanOrEqualTo(-0.5));
        expect(rect.right, lessThanOrEqualTo(320.5));
        for (final element in find.byType(SmashButton).evaluate()) {
          final r = tester.getRect(find.byWidget(element.widget));
          expect(r.height, greaterThanOrEqualTo(40), reason: '터치 영역');
          expect(r.right, lessThanOrEqualTo(320.5));
        }
      });
    }

    testWidgets('글자 2.0배, 폭 320에서 버튼들은 서로 겹치지 않고 모두 폭 안에서 눌러진다', (
      tester,
    ) async {
      await show(
        tester,
        args({
          'buttons': ['CARRYOVER', 'OTHER_GROUP'],
        }),
        width: 320,
        scale: 2.0,
      );
      final a = tester.getRect(find.bySemanticsLabel(RegExp('^이월, ')).first);
      final b = tester.getRect(find.bySemanticsLabel(RegExp('^타조참, ')).first);
      expect(a.overlaps(b), isFalse);
      for (final r in [a, b]) {
        expect(r.height, greaterThanOrEqualTo(48));
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(320.5));
      }
      await tester.tap(find.bySemanticsLabel(RegExp('^타조참, ')));
      expect(actions, [SmashParticipationAction.otherGroup]);
    });
  });
}

/// 테스트가 카드를 만들 때 쓰는 인자 묶음
class HomeActivityCardArgs {
  HomeActivityCardArgs(this.activity, {this.busy = false, this.transport});

  final TodayActivity activity;
  final bool busy;
  final Widget? transport;
}
