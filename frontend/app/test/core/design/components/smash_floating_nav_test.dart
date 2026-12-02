import 'dart:ui' show ImageFilter;

import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/shadows.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/contrast.dart';
import '../../../support/pixels.dart';

/// 떠 있는 반투명 하단 탭 막대: 모양과 여백, 흐림 범위, 고대비 대체, 어떤 내용 위에서도 지키는 라벨 대비,
/// 본문이 막대 뒤까지 이어지고 마지막 내용은 가려지지 않는 것.
const _size = Size(360, 640);

const _tabs = [
  SmashNavDestination(label: '홈', icon: Icons.home_outlined),
  SmashNavDestination(label: '일정', icon: Icons.calendar_month_outlined),
  SmashNavDestination(label: '내 정보', icon: Icons.person_outline),
];

List<SmashNavDestination> _count(int n) => [
  for (var i = 0; i < n; i++)
    SmashNavDestination(label: '탭$i', icon: Icons.circle_outlined),
];

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  double safeBottom = 34,
  double keyboard = 0,
  bool highContrast = false,
  Key? boundary,
}) async {
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  Widget app = MaterialApp(
    theme: SmashTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        padding: EdgeInsets.only(
          top: 24,
          bottom: keyboard > 0 ? 0 : safeBottom,
        ),
        viewPadding: EdgeInsets.only(top: 24, bottom: safeBottom),
        viewInsets: EdgeInsets.only(bottom: keyboard),
        highContrast: highContrast,
      ),
      child: child!,
    ),
    home: home,
  );
  if (boundary != null) app = RepaintBoundary(key: boundary, child: app);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

Widget _shell(
  Widget body, {
  List<SmashNavDestination> tabs = _tabs,
  SmashAppBar? appBar,
}) => SmashTabShell(
  destinations: tabs,
  selectedIndex: 0,
  onSelected: (_) {},
  appBar: appBar,
  body: body,
);

Rect _capsule(WidgetTester tester) =>
    tester.getRect(find.byKey(SmashBottomNav.barKey));

BoxDecoration _decoration(WidgetTester tester) =>
    tester.widget<DecoratedBox>(find.byKey(SmashBottomNav.barKey)).decoration
        as BoxDecoration;

void main() {
  group('모양과 여백', () {
    for (final (count, side) in [(2, 40.0), (3, 40.0), (4, 16.0), (5, 8.0)]) {
      testWidgets('탭 $count개: 좌우 여백 $side, 막대 높이 64, 위 여백 8', (tester) async {
        await _pump(tester, _shell(const SizedBox(), tabs: _count(count)));
        final bar = _capsule(tester);
        expect(bar.left, side);
        expect(_size.width - bar.right, side);
        expect(bar.height, 64);
        final whole = tester.getRect(find.byType(SmashBottomNav));
        expect(bar.top - whole.top, 8);
        expect(whole.width, _size.width);
      });
    }

    for (final (safe, gap) in [
      (34.0, 34.0),
      (24.0, 24.0),
      (0.0, 12.0),
      (8.0, 12.0),
    ]) {
      testWidgets('아래 안전 영역 $safe이면 화면 아래와 막대 사이가 $gap이다', (tester) async {
        await _pump(tester, _shell(const SizedBox()), safeBottom: safe);
        expect(_size.height - _capsule(tester).bottom, gap);
      });
    }

    testWidgets('알약 모양이고 떠 있는 그림자가 있다', (tester) async {
      await _pump(tester, _shell(const SizedBox()));
      expect(_decoration(tester).borderRadius, BorderRadius.circular(999));
      final painter =
          tester
                  .widget<CustomPaint>(find.byKey(SmashBottomNav.shadowKey))
                  .painter!
              as SmashOuterShadowPainter;
      expect(painter.shadows, SmashShadows.elevation2);
      expect(painter.radius, 999);
      expect(
        tester.getRect(find.byKey(SmashBottomNav.shadowKey)),
        _capsule(tester),
        reason: '그림자 모양은 막대와 같다',
      );
    });

    testWidgets('막대 아래 바깥에는 그림자가 보인다 (흰 내용 위)', (tester) async {
      const boundary = ValueKey('shot');
      await _pump(
        tester,
        _shell(
          const ColoredBox(color: Color(0xFFFFFFFF), child: SizedBox.expand()),
        ),
        boundary: boundary,
      );
      final pixel = await readPixels(tester, boundary);
      final bar = _capsule(tester);
      final below = pixel(bar.center.dx.round(), (bar.bottom + 4).round());
      expect(
        colorDistance(below, const Color(0xFFFFFFFF)),
        greaterThan(200),
        reason: '$below',
      );
    });

    testWidgets('흰 내용 위에서 막대 아래쪽도 흰색에 가깝다 (그림자가 안쪽으로 비치지 않는다)', (tester) async {
      const boundary = ValueKey('shot');
      await _pump(
        tester,
        _shell(
          const ColoredBox(color: Color(0xFFFFFFFF), child: SizedBox.expand()),
        ),
        boundary: boundary,
      );
      final pixel = await readPixels(tester, boundary);
      final bar = _capsule(tester);
      final seen = pixel((bar.right - 40).round(), (bar.bottom - 5).round());
      expect(
        colorDistance(seen, const Color(0xFFFFFFFF)),
        lessThan(100),
        reason: '$seen',
      );
    });
  });

  group('흐림과 반투명', () {
    testWidgets('흰색 60%에 흐림 12를 쓰고, 흐림은 막대 모양 안쪽에만 적용한다', (tester) async {
      await _pump(tester, _shell(const SizedBox()));
      final color = _decoration(tester).color!;
      expect(color.a, closeTo(0.60, 0.005));
      expect(color.withValues(alpha: 1), SmashColors.surface);
      final filter = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
      expect(filter.filter, ImageFilter.blur(sigmaX: 12, sigmaY: 12));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(
        tester.getRect(find.byType(BackdropFilter)),
        _capsule(tester),
        reason: '흐림 범위는 막대 크기다',
      );
      expect(
        tester.getRect(
          find.ancestor(
            of: find.byType(BackdropFilter),
            matching: find.byType(ClipRRect),
          ),
        ),
        _capsule(tester),
        reason: '둥근 모양으로 잘라 흐림이 화면 전체에 번지지 않는다',
      );
    });

    testWidgets('시스템 고대비에서는 흐림 없이 불투명하고 테두리가 또렷하다', (tester) async {
      await _pump(tester, _shell(const SizedBox()), highContrast: true);
      expect(find.byType(BackdropFilter), findsNothing);
      final decoration = _decoration(tester);
      expect(decoration.color, SmashColors.surface);
      expect((decoration.border! as Border).top.color, SmashColors.border);
    });

    testWidgets('보통 상태의 테두리는 장식선 색이다', (tester) async {
      await _pump(tester, _shell(const SizedBox()));
      expect(
        (_decoration(tester).border! as Border).top.color,
        SmashColors.line,
      );
    });
  });

  group('라벨 대비: 막대 뒤에 무엇이 와도 4.5:1', () {
    // 막대 뒤에 올 수 있는 것: 가장 밝은 흰색부터 검정, 진한 남보라 머리, 옛 화면의 어두운 바탕까지
    final backgrounds = <String, Color>{
      '흰색(가장 밝음)': const Color(0xFFFFFFFF),
      '화면 바탕': SmashColors.background,
      '진한 남보라 머리': SmashColors.brandDeep,
      '남보라(주색)': SmashColors.brand,
      '청록(투표색)': SmashColors.poll,
      '오류 빨강': SmashColors.danger,
      '옛 화면의 어두운 바탕': AppColors.bg,
      '검정(가장 어두움)': const Color(0xFF000000),
    };

    Color composite(Color bg, double alpha) =>
        Color.alphaBlend(SmashColors.surface.withValues(alpha: alpha), bg);

    backgrounds.forEach((name, bg) {
      test('$name 위: 선택 안 한 라벨(본문색)', () {
        expect(
          contrastRatio(
            SmashColors.text,
            composite(bg, SmashBottomNav.barOpacity),
          ),
          greaterThanOrEqualTo(4.5),
        );
      });
    });

    test('선택한 라벨은 불투명한 연한 남보라 알약 위에 있어 뒤 내용과 무관하게 4.5:1 이상', () {
      expect(SmashColors.brandTint.a, 1);
      expect(
        contrastRatio(SmashColors.brand, SmashColors.brandTint),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('보조 글자색이었다면 이 투명도에서 검정 위 기준에 못 미친다 (본문색을 쓰는 이유)', () {
      expect(
        contrastRatio(
          SmashColors.textSecondary,
          composite(const Color(0xFF000000), SmashBottomNav.barOpacity),
        ),
        lessThan(4.5),
      );
    });

    testWidgets('선택하지 않은 칸의 글자와 아이콘은 본문색, 선택한 칸은 브랜드색이다', (tester) async {
      await _pump(tester, _shell(const SizedBox()));
      for (var i = 0; i < _tabs.length; i++) {
        final expected = i == 0 ? SmashColors.brand : SmashColors.text;
        expect(
          tester.widget<Text>(find.text(_tabs[i].label)).style!.color,
          expected,
          reason: _tabs[i].label,
        );
        expect(
          tester.widget<Icon>(find.byIcon(_tabs[i].icon)).color,
          expected,
          reason: _tabs[i].label,
        );
      }
    });

    for (final (name, bg) in [
      ('검정', const Color(0xFF000000)),
      ('진한 남보라', SmashColors.brandDeep),
      ('흰색', const Color(0xFFFFFFFF)),
    ]) {
      testWidgets('실제로 그린 화면에서도: $name 내용 위의 막대 바탕 픽셀이 라벨과 4.5:1 이상', (
        tester,
      ) async {
        const boundary = ValueKey('shot');
        await _pump(
          tester,
          _shell(ColoredBox(color: bg, child: const SizedBox.expand())),
          boundary: boundary,
        );
        final pixel = await readPixels(tester, boundary);
        final bar = _capsule(tester);
        // 알약(첫 칸)이 아닌 마지막 칸의 위쪽 가장자리 안쪽: 글자와 아이콘이 없는 곳
        final x = bar.right - 40;
        final y = bar.top + 6;
        final seen = pixel(x.round(), y.round());
        expect(
          contrastRatio(SmashColors.text, seen),
          greaterThanOrEqualTo(4.5),
          reason: '막대 픽셀 $seen',
        );
        // 반투명이라 어두운 내용은 막대 바탕에 비친다
        if (bg != const Color(0xFFFFFFFF)) {
          expect(
            colorDistance(seen, SmashColors.surface),
            greaterThan(3000),
            reason: '막대 뒤가 비쳐야 한다: $seen',
          );
        }
      });
    }

    testWidgets('고대비에서는 검정 내용 위에서도 막대 바탕 픽셀이 흰색이다', (tester) async {
      const boundary = ValueKey('shot');
      await _pump(
        tester,
        _shell(
          const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand()),
        ),
        boundary: boundary,
        highContrast: true,
      );
      final pixel = await readPixels(tester, boundary);
      final bar = _capsule(tester);
      final seen = pixel((bar.right - 40).round(), (bar.top + 6).round());
      expect(colorDistance(seen, SmashColors.surface), lessThan(10));
    });
  });

  group('키보드 포커스', () {
    testWidgets('탭 키로 옮기면 포커스를 받은 칸에 본문색 2 테두리가 보이고, 그 전에는 없다', (tester) async {
      await _pump(tester, _shell(const SizedBox()));
      List<BoxDecoration> rings() => [
        for (final c in tester.widgetList<Container>(
          find.descendant(
            of: find.byType(SmashBottomNav),
            matching: find.byType(Container),
          ),
        ))
          if (c.foregroundDecoration case final BoxDecoration d) d,
      ];
      expect(rings(), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final shown = rings();
      expect(shown, hasLength(1));
      final side = (shown.single.border! as Border).top;
      expect(side.color, SmashColors.text);
      expect(side.width, 2);
    });
  });

  group('본문과의 관계', () {
    testWidgets('본문은 막대 뒤까지 이어져 좌우 여백으로 비치고, 그 여백은 눌림이 본문에 닿는다', (
      tester,
    ) async {
      var taps = 0;
      const boundary = ValueKey('shot');
      await _pump(
        tester,
        _shell(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const ColoredBox(
              color: Color(0xFFFF0000),
              child: SizedBox.expand(),
            ),
          ),
        ),
        boundary: boundary,
      );
      final bar = _capsule(tester);
      final pixel = await readPixels(tester, boundary);
      final beside = pixel(8, bar.center.dy.round());
      expect(
        colorDistance(beside, const Color(0xFFFF0000)),
        lessThan(900),
        reason: '막대 옆에 본문이 보인다',
      );
      await tester.tapAt(Offset(10, bar.center.dy));
      expect(taps, 1);
      await tester.tapAt(Offset(bar.center.dx, bar.top + 2));
      expect(taps, 1, reason: '막대 위의 눌림은 뒤 본문에 닿지 않는다');
    });

    testWidgets('아래 여백에 padding.bottom을 더한 목록은 마지막 항목이 막대에 가리지 않는다', (
      tester,
    ) async {
      await _pump(
        tester,
        _shell(
          Builder(
            builder: (context) => ListView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                for (var i = 0; i < 30; i++)
                  SizedBox(key: ValueKey('item$i'), height: 60),
              ],
            ),
          ),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      final last = tester.getRect(find.byKey(const ValueKey('item29')));
      expect(last.bottom, _capsule(tester).top - SmashBottomNav.topGap);
    });

    testWidgets('본문의 SafeArea는 막대 위에서 끝나고 안쪽 SafeArea는 또 비우지 않는다', (
      tester,
    ) async {
      await _pump(
        tester,
        _shell(
          const SafeArea(
            child: SafeArea(child: SizedBox.expand(key: ValueKey('inner'))),
          ),
        ),
      );
      final inner = tester.getRect(find.byKey(const ValueKey('inner')));
      expect(inner.bottom, _capsule(tester).top - SmashBottomNav.topGap);
    });

    testWidgets('앱바가 있으면 본문 위쪽은 앱바 아래이고 위 안전 영역을 또 받지 않는다', (tester) async {
      EdgeInsets? seen;
      await _pump(
        tester,
        _shell(
          Builder(
            builder: (context) {
              seen = MediaQuery.paddingOf(context);
              return const SizedBox.expand(key: ValueKey('body'));
            },
          ),
          appBar: const SmashAppBar(title: '제목'),
        ),
      );
      expect(seen!.top, 0);
      expect(tester.getRect(find.byKey(const ValueKey('body'))).top, 24 + 56);
    });

    testWidgets('앱바가 없으면 본문이 위 안전 영역(상태 표시줄)을 피한다', (tester) async {
      await _pump(tester, _shell(const SizedBox.expand(key: ValueKey('body'))));
      expect(tester.getRect(find.byKey(const ValueKey('body'))).top, 24);
    });

    testWidgets('스낵바는 떠 있는 막대 위에 뜬다', (tester) async {
      await _pump(
        tester,
        _shell(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showSmashSnackBar(context, '저장했어요'),
              child: const Text('띄우기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('띄우기'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(SnackBar)).bottom,
        lessThanOrEqualTo(_capsule(tester).top + 0.5),
      );
    });

    testWidgets('키보드가 올라오면 탭 막대가 사라지고 본문이 키보드 위까지 쓴다', (tester) async {
      await _pump(
        tester,
        _shell(const SizedBox.expand(key: ValueKey('body'))),
        keyboard: 250,
      );
      expect(find.byType(SmashBottomNav), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('body'))).bottom,
        _size.height - 250,
      );
    });

    testWidgets('floatingBottom 막대를 키보드와 함께 직접 쓰면 떠 있게 하지 않고 키보드 위에 붙는다', (
      tester,
    ) async {
      await _pump(
        tester,
        const SmashScaffold(
          floatingBottom: true,
          body: SizedBox.expand(key: ValueKey('body')),
          bottom: SizedBox(key: ValueKey('bar'), height: 50),
        ),
        keyboard: 250,
      );
      final bar = tester.getRect(find.byKey(const ValueKey('bar')));
      expect(bar.bottom, _size.height - 250);
      expect(
        tester.getRect(find.byKey(const ValueKey('body'))).bottom,
        bar.top,
      );
    });
  });
}
