import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/design/typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/screen_pump.dart';

/// 큰 제목 화면: 스크롤하면 큰 제목이 작은 상단 바 제목으로 바뀐다. 상단 바 자리는 항상 차지한다(44).
const _top = 47.0;

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(360, 640),
  double scale = 1.0,
  bool reduceMotion = false,
  TargetPlatform? platform,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: SmashTheme.light().copyWith(platform: platform),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: _top),
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduceMotion,
        ),
        child: app!,
      ),
      home: Scaffold(body: page),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _items(int n, {double height = 60}) => Column(
  children: [
    for (var i = 0; i < n; i++)
      SizedBox(key: ValueKey('item$i'), height: height, width: 10),
  ],
);

Widget _scrolling({
  int count = 30,
  String title = '운영',
  Widget? header,
  Future<void> Function()? onRefresh,
}) => SmashLargeTitlePage.scrolling(
  title: title,
  header: header,
  builder: (context, head) {
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [head, _items(count)],
    );
    return onRefresh == null
        ? list
        : RefreshIndicator(onRefresh: onRefresh, child: list);
  },
);

Widget _collapsing({
  double contentHeight = 1200,
  Object? token,
  Widget? pinned = const SizedBox(key: ValueKey('pinned'), height: 40),
}) => SmashLargeTitlePage.collapsing(
  title: '일정',
  resetToken: token,
  pinned: pinned,
  // 앱처럼 보기가 바뀌면 안쪽 내용도 새로 만든다
  child: KeyedSubtree(
    key: ValueKey(token),
    child: SingleChildScrollView(
      key: const ValueKey('scroll'),
      child: SizedBox(height: contentHeight, width: double.infinity),
    ),
  ),
);

Finder get _bar => find.byKey(SmashLargeTitlePage.barKey);
Finder _smallIn(String title) =>
    find.descendant(of: _bar, matching: find.text(title));
Finder _bigIn(String title) => find.descendant(
  of: find.byType(SmashLargeTitle),
  matching: find.text(title),
);

double _smallOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.descendant(of: _bar, matching: find.byType(AnimatedOpacity)),
    )
    .opacity;

BoxDecoration _barDecoration(WidgetTester tester) =>
    tester.widget<AnimatedContainer>(_bar).decoration! as BoxDecoration;

bool _collapsed(WidgetTester tester) => _smallOpacity(tester) == 1;

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

Future<void> _jump(WidgetTester tester, double to) async {
  _position(tester).jumpTo(to);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadPretendard);

  group('내용과 함께 스크롤하는 방식', () {
    testWidgets('처음에는 큰 제목(34, w400)이 보이고 상단 바는 비어 있다', (tester) async {
      await _pump(tester, _scrolling());
      final big = tester.widget<Text>(_bigIn('운영'));
      expect(big.style!.fontSize, SmashText.display.fontSize);
      expect(big.style!.fontWeight, FontWeight.w400);
      expect(big.maxLines, isNull);
      expect(_collapsed(tester), isFalse);
      expect(_barDecoration(tester).color, SmashColors.background);
      expect(
        (_barDecoration(tester).border! as Border).bottom.color,
        SmashColors.background,
      );
    });

    testWidgets('큰 제목의 여백은 위 4, 좌우 16, 아래 8이다 (위는 상단 바가 비운다)', (tester) async {
      await _pump(tester, _scrolling());
      expect(SmashLargeTitle.padding, const EdgeInsets.fromLTRB(16, 4, 16, 8));
      expect(tester.getRect(_bigIn('운영')).top, tester.getRect(_bar).bottom + 4);
      expect(tester.getRect(_bigIn('운영')).left, 16);
    });

    testWidgets('상단 바는 위 안전 영역과 44를 항상 차지하고 큰 제목은 그 아래에서 시작한다', (tester) async {
      await _pump(tester, _scrolling());
      expect(tester.getRect(_bar).top, 0);
      expect(tester.getRect(_bar).height, _top + 44);
      expect(tester.getRect(_bigIn('운영')).top, greaterThanOrEqualTo(_top + 44));
      expect(tester.getRect(find.byType(ListView)).top, _top + 44);
    });

    testWidgets('내용은 위 안전 영역을 또 받지 않는다', (tester) async {
      EdgeInsets? seen;
      await _pump(
        tester,
        SmashLargeTitlePage.scrolling(
          title: '운영',
          builder: (context, head) {
            seen = MediaQuery.paddingOf(context);
            return ListView(children: [head]);
          },
        ),
      );
      expect(seen!.top, 0);
    });

    testWidgets('제목이 다 올라가면 상단 바에 작은 제목과 아래 선이 나타나고, 돌아오면 사라진다', (
      tester,
    ) async {
      await _pump(tester, _scrolling());
      await _jump(tester, 300);
      expect(_collapsed(tester), isTrue);
      expect(_barDecoration(tester).color, SmashColors.surface);
      expect(
        (_barDecoration(tester).border! as Border).bottom.color,
        SmashColors.line,
      );
      await _jump(tester, 0);
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('접히는 지점: 제목 높이에서 아래 여백(8)을 뺀 만큼 올라갔을 때', (tester) async {
      await _pump(tester, _scrolling());
      final headerHeight = tester.getSize(find.byType(SmashLargeTitle)).height;
      final threshold = headerHeight - 8;
      await _jump(tester, threshold - 1);
      expect(_collapsed(tester), isFalse);
      await _jump(tester, threshold + 1);
      expect(_collapsed(tester), isTrue);
    });

    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('$platform: 내용이 짧으면 위로 끌어도 큰 제목이 그대로다 (튕김 포함)', (
        tester,
      ) async {
        await _pump(tester, _scrolling(count: 2), platform: platform);
        final gesture = await tester.startGesture(const Offset(180, 500));
        await gesture.moveBy(const Offset(0, -300));
        await tester.pump();
        expect(_collapsed(tester), isFalse);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(_collapsed(tester), isFalse);
        expect(_bigIn('운영'), findsOneWidget);
      });
    }

    testWidgets('당겨서 새로고침이 그대로 되고 큰 제목은 펼쳐진 채다', (tester) async {
      var refreshed = 0;
      await _pump(tester, _scrolling(onRefresh: () async => refreshed++));
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(refreshed, 1);
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('머리말을 직접 주면 그것이 큰 제목 자리에 오고 작은 제목은 title이다', (tester) async {
      await _pump(
        tester,
        _scrolling(
          title: '홈',
          header: const SizedBox(key: ValueKey('greeting'), height: 120),
        ),
      );
      expect(find.byType(SmashLargeTitle), findsNothing);
      expect(find.byKey(const ValueKey('greeting')), findsOneWidget);
      await _jump(tester, 111);
      expect(_collapsed(tester), isFalse);
      await _jump(tester, 113);
      expect(_collapsed(tester), isTrue);
      expect(_smallIn('홈'), findsOneWidget);
    });

    testWidgets('가로 스크롤과 안쪽의 세로 스크롤은 제목을 접지 않는다', (tester) async {
      await _pump(
        tester,
        SmashLargeTitlePage.scrolling(
          title: '운영',
          builder: (context, head) => ListView(
            children: [
              head,
              SizedBox(
                height: 80,
                child: ListView(
                  key: const ValueKey('h'),
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < 30; i++) const SizedBox(width: 80),
                  ],
                ),
              ),
              SizedBox(
                height: 120,
                child: ListView(
                  key: const ValueKey('v'),
                  children: [
                    for (var i = 0; i < 30; i++) const SizedBox(height: 40),
                  ],
                ),
              ),
              _items(30),
            ],
          ),
        ),
      );
      await tester.drag(find.byKey(const ValueKey('h')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(_collapsed(tester), isFalse);
      await tester.drag(find.byKey(const ValueKey('v')), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('접힌 채 내용이 줄어들면(다시 불러온 결과 등) 스크롤하지 않아도 큰 제목으로 돌아온다', (
      tester,
    ) async {
      await _pump(tester, _scrolling());
      await _jump(tester, 400);
      expect(_collapsed(tester), isTrue);
      await _pump(tester, _scrolling(count: 1));
      expect(_collapsed(tester), isFalse);
      expect(_bigIn('운영'), findsOneWidget);
    });

    testWidgets('항목을 화면에 맞춰 스크롤해도 상단 바 뒤에 숨지 않는다', (tester) async {
      await _pump(tester, _scrolling());
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('item10'))),
      );
      await tester.pumpAndSettle();
      expect(_collapsed(tester), isTrue);
      expect(
        tester.getRect(find.byKey(const ValueKey('item10'))).top,
        greaterThanOrEqualTo(tester.getRect(_bar).bottom - 0.5),
      );
    });
  });

  group('위에서 접는 방식', () {
    testWidgets('큰 제목, 고정 영역, 내용 순서로 놓인다', (tester) async {
      await _pump(tester, _collapsing());
      final bar = tester.getRect(_bar);
      final big = tester.getRect(_bigIn('일정'));
      final pinned = tester.getRect(find.byKey(const ValueKey('pinned')));
      final content = tester.getRect(find.byKey(const ValueKey('scroll')));
      expect(big.top, greaterThanOrEqualTo(bar.bottom));
      expect(pinned.top, greaterThanOrEqualTo(big.bottom));
      expect(content.top, pinned.bottom);
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('안쪽이 24를 넘게 내려가면 큰 제목이 접히고 고정 영역은 바 아래에 남는다', (tester) async {
      await _pump(tester, _collapsing());
      await _jump(tester, 20);
      expect(_collapsed(tester), isFalse);
      await _jump(tester, 100);
      expect(_collapsed(tester), isTrue);
      expect(_bigIn('일정'), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('pinned'))).top,
        tester.getRect(_bar).bottom,
      );
    });

    testWidgets('조금만 올라와서는 펼쳐지지 않고 맨 위에 닿으면 다시 펼쳐진다', (tester) async {
      await _pump(tester, _collapsing());
      await _jump(tester, 200);
      await _jump(tester, 5);
      expect(_collapsed(tester), isTrue);
      await _jump(tester, 0);
      expect(_collapsed(tester), isFalse);
      expect(_bigIn('일정'), findsOneWidget);
    });

    testWidgets('접으면 스크롤이 없어질 만큼 짧은 내용에서는 접지 않는다 (접었다 펴기 반복 없음)', (
      tester,
    ) async {
      // 화면 640 - 위 47 - 바 44 - 큰 제목 - 고정 40: 남는 높이보다 조금 긴 내용
      await _pump(tester, _collapsing(contentHeight: 520));
      final max = _position(tester).maxScrollExtent;
      expect(max, greaterThan(24));
      expect(max, lessThan(24 + 66));
      await _jump(tester, max);
      expect(_collapsed(tester), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('내용의 가장 바깥이 가로 스크롤이면 옆으로 밀어도 접지 않는다', (tester) async {
      await _pump(
        tester,
        SmashLargeTitlePage.collapsing(
          title: '일정',
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [for (var i = 0; i < 40; i++) const SizedBox(width: 80)],
          ),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, greaterThan(24));
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('보기가 바뀌면(resetToken) 다시 펼친다', (tester) async {
      await _pump(tester, _collapsing(token: 'a'));
      await _jump(tester, 200);
      expect(_collapsed(tester), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          theme: SmashTheme.light(),
          home: Scaffold(body: _collapsing(token: 'b', pinned: null)),
        ),
      );
      await tester.pumpAndSettle();
      expect(_collapsed(tester), isFalse);
    });

    testWidgets('자리가 모자라면(낮은 화면) 큰 제목을 접어 둔다', (tester) async {
      await _pump(tester, _collapsing(), size: const Size(360, 190));
      expect(_collapsed(tester), isTrue);
      expect(_bigIn('일정'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('글자 2.0배에서는 접어 두는 기준 높이도 두 배다', (tester) async {
      await _pump(
        tester,
        _collapsing(),
        size: const Size(360, 360),
        scale: 1.0,
      );
      expect(_collapsed(tester), isFalse);
      await _pump(
        tester,
        _collapsing(),
        size: const Size(360, 360),
        scale: 2.0,
      );
      expect(_collapsed(tester), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('글자 크기, 모션, 읽기', () {
    testWidgets('폭 320, 글자 2.0배: 긴 큰 제목은 줄바꿈되고 작은 제목은 한 줄 말줄임에 1.3배까지만 커진다', (
      tester,
    ) async {
      const long = '아주 긴 화면 제목이 두 줄 넘게 이어지는 경우';
      await _pump(
        tester,
        _scrolling(title: long),
        size: const Size(320, 568),
        scale: 2.0,
      );
      final big = tester.getRect(_bigIn(long));
      expect(big.height, greaterThan(42 * 2.0 * 1.5), reason: '여러 줄');
      expect(big.right, lessThanOrEqualTo(320.5));
      final small = tester.widget<Text>(_smallIn(long));
      expect(small.maxLines, 1);
      expect(small.overflow, TextOverflow.ellipsis);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: _smallIn(long), matching: find.byType(RichText)),
      );
      expect(paragraph.textScaler.scale(10), closeTo(13, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('동작 줄이기에서는 바로 바뀐다', (tester) async {
      await _pump(tester, _scrolling(), reduceMotion: true);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.descendant(of: _bar, matching: find.byType(AnimatedOpacity)),
            )
            .duration,
        Duration.zero,
      );
      expect(tester.widget<AnimatedContainer>(_bar).duration, Duration.zero);
    });

    testWidgets('제목(heading)은 상태마다 하나만 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _scrolling());
      List<bool> headers() => [
        for (final e in find.bySemanticsLabel('운영').evaluate())
          tester.getSemantics(find.byWidget(e.widget)).flagsCollection.isHeader,
      ];
      expect(find.bySemanticsLabel('운영'), findsOneWidget);
      expect(headers(), [true]);
      await _jump(tester, 400);
      expect(find.bySemanticsLabel('운영'), findsOneWidget);
      expect(headers(), [true]);
      handle.dispose();
    });
  });
}
