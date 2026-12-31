import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fonts.dart';

const _longTitle = '이번 달에 참여하지 못한 날을 이월로 채우는 활동 목록 화면';

/// 상단 바의 제목: 큰 글자에서 두 줄까지, 그래도 넘치면 글자를 줄여 잘리지 않는다 (실제 글꼴로 잰다)
void main() {
  setUpAll(loadAppFonts);

  // 제목, 배율 → 줄 수와, 글자를 줄이지 않았는지
  for (final (title, scale, lines, full) in [
    ('운영', 2.0, 1, true),
    ('운영', 3.0, 1, true),
    ('지원서 양식 관리', 1.3, 1, true),
    ('지원서 양식 관리', 2.0, 2, true),
    ('날짜별 활동 관리', 2.0, 2, true),
    ('자유활동 기간 설정', 2.0, 2, true),
    ('자유활동 기간 설정', 3.0, 2, false),
    ('이월로 채우는 활동 목록 화면', 2.0, 2, false),
    (_longTitle, 2.0, 3, false),
    // 낱말 하나가 한 줄보다 길면 낱말을 끊지 않고 글자를 줄인다
    ('자유활동기간설정', 3.0, 1, false),
    ('$_longTitle 그리고 $_longTitle 그리고 $_longTitle', 2.0, null, false),
  ]) {
    testWidgets(
      '폭 320, 글자 $scale배 "${title.length > 12 ? '긴 제목 ${title.length}자' : title}": 잘리지 않고 막대 안에 있다',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          MaterialApp(
            theme: SmashTheme.light(),
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: app!,
            ),
            home: SmashScaffold(
              appBar: SmashAppBar(
                title: title,
                onBack: () {},
                actions: [
                  SmashIconButton(
                    icon: Icons.add,
                    semanticLabel: '추가',
                    onPressed: () {},
                  ),
                ],
              ),
              body: const SizedBox.expand(key: ValueKey('body')),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(title),
            matching: find.byType(RichText),
          ),
        );
        final count = paragraph
            .getBoxesForSelection(
              TextSelection(
                baseOffset: 0,
                extentOffset: paragraph.text.toPlainText().length,
              ),
            )
            .map((b) => b.top.round())
            .toSet()
            .length;
        final used = paragraph.textScaler.scale(20) / 20;
        if (lines != null) expect(count, lines);
        if (lines == null) expect(used, 1, reason: '기본 크기보다 작아지지 않는다');
        expect(used, full ? closeTo(scale, 0.001) : lessThan(scale));
        expect(used, greaterThanOrEqualTo(1));
        expect(paragraph.didExceedMaxLines, isFalse);

        final bar = tester.getRect(find.byType(SmashAppBar));
        final text = tester.getRect(find.text(title));
        expect(
          text.height,
          closeTo(count * 28 * used, 1),
          reason: '모든 줄이 제 높이로 보인다',
        );
        expect(text.top, greaterThanOrEqualTo(bar.top));
        expect(text.bottom, lessThanOrEqualTo(bar.bottom));
        if (count == 1 && scale <= 2) expect(bar.height, 56);
        expect(
          tester.getRect(find.byKey(const ValueKey('body'))).top,
          bar.bottom,
          reason: '본문은 막대 바로 아래',
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(title)).label,
          title,
          reason: '원문 그대로 읽는다',
        );
        handle.dispose();
      },
    );
  }
}
