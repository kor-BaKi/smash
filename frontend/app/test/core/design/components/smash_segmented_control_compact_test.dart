import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fonts.dart';

/// 조각 선택의 좁은 모양: 체크 아이콘 없이 "불합격 123"까지 한 줄에 담는다
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  const labels = ['대기 128', '합격 100', '불합격 123'];

  Future<void> pump(WidgetTester tester, double width) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: width,
          child: SmashSegmentedControl<int>(
            compact: true,
            segments: [
              for (final (i, label) in labels.indexed)
                SmashSegment(value: i, label: label, semanticLabel: '상태 $i'),
            ],
            selected: 2,
            onChanged: (_) {},
          ),
        ),
      ),
    ),
  );

  /// 서로 다른 줄의 수
  int rows(WidgetTester tester) => {
    for (final e in find.byType(SmashPressable).evaluate())
      tester.getTopLeft(find.byWidget(e.widget)).dy.round(),
  }.length;

  testWidgets('가장 긴 글자에 좌우 여백 2씩만 더한 폭이면 한 줄이고, 그보다 좁으면 줄을 나눈다', (
    tester,
  ) async {
    final painter = TextPainter(
      text: const TextSpan(text: '불합격 123', style: SmashText.bodyStrong),
      textDirection: TextDirection.ltr,
    )..layout();
    // 바깥 여백 4씩과 테두리 1씩
    final fits = 3 * (painter.width.ceil() + 4.0) + 8 + 2;
    painter.dispose();
    await pump(tester, fits + 3);
    expect(rows(tester), 1);
    await pump(tester, fits - 6);
    expect(rows(tester), greaterThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('체크 아이콘이 없고, 따로 준 이름으로 읽는다', (tester) async {
    await pump(tester, 358);
    expect(find.byType(Icon), findsNothing);
    expect(find.bySemanticsLabel('상태 2'), findsOneWidget);
    expect(find.bySemanticsLabel('불합격 123'), findsNothing);
  });
}
