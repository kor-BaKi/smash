import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_free_period.dart';
import 'package:app/features/free_period_admin/free_period_models.dart';
import 'package:app/features/free_period_admin/free_period_page.dart';
import 'package:app/features/free_period_admin/free_period_remote.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 자유활동 기간 화면: 상태, 세 구역(오늘 경계), 추가/수정/지난 기간/삭제 시트, 보내는 값, 사전 검사, 코드별 오류, 이탈 확인
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  DioException http(int status, String code) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: RequestOptions(path: '/x'),
      statusCode: status,
      data: {
        'error': {'code': code, 'message': '서버 문구'},
      },
    ),
  );
  final network = DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: DioExceptionType.connectionError,
  );
  DateTime d(int y, int m, int day) => DateTime(y, m, day);

  late FakeFreePeriodRemote remote;

  Future<void> open(
    WidgetTester tester, {
    FakeFreePeriodRemote? r,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeFreePeriodRemote();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [freePeriodRemoteProvider.overrideWithValue(remote)],
        child: MaterialApp(
          locale: const Locale('ko', 'KR'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const FreePeriodAdminPage(),
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<SmashButton>(button(label)).onPressed != null;
  String nb(String s) {
    var w = s.replaceAll(' ', '\u00A0').replaceFirst('년\u00A0', '년 ');
    final i = w.lastIndexOf('\u00A0');
    return w.replaceRange(i, i + 1, ' ');
  }

  Future<void> openAdd(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('기간 추가'));
    await tester.pumpAndSettle();
  }

  /// 날짜 칸을 눌러 달력에서 [day]일을 고른다 ([monthsAhead]달 뒤 달로 넘어간 뒤)
  Future<void> pick(
    WidgetTester tester,
    String field,
    int day, {
    int monthsAhead = 0,
  }) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$field, ')));
    await tester.pumpAndSettle();
    for (var i = 0; i < monthsAhead; i++) {
      await tester.tap(find.bySemanticsLabel('다음 달'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(SmashPressable, '$day').first);
    await tester.pump();
    await tester.tap(find.widgetWithText(SmashButton, '선택'));
    await tester.pumpAndSettle();
  }

  group('상태', () {
    testWidgets('제목은 메뉴 항목 이름과 같고 설명 카드가 있다', (tester) async {
      await open(tester);
      expect(find.text('자유활동 기간 설정'), findsOneWidget);
      expect(find.textContaining('자유활동'), findsWidgets);
    });

    testWidgets('불러오는 중에는 자리 표시가 있고 + 버튼이 없다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(hangFetch: true),
        settle: false,
      );
      expect(find.bySemanticsLabel('자유활동 기간을 불러오고 있어요'), findsOneWidget);
      expect(find.bySemanticsLabel('기간 추가'), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 다시 시도가 있고, 다시 시도하면 목록이 나온다', (tester) async {
      await open(tester, r: FakeFreePeriodRemote(fetchErrors: [network]));
      expect(find.text('자유활동 기간을 불러오지 못했어요'), findsOneWidget);
      expect(find.bySemanticsLabel('기간 추가'), findsNothing);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간을 불러오지 못했어요'), findsNothing);
      expect(find.text('진행 중'), findsWidgets);
    });

    testWidgets('서버의 오늘을 알 수 없으면 앱 시계로 대신하지 않고 불러오기 실패로 보인다', (tester) async {
      await open(tester, r: FakeFreePeriodRemote(noDateHeader: true));
      expect(find.text('자유활동 기간을 불러오지 못했어요'), findsOneWidget);
    });

    testWidgets('기간이 없으면 안내와 "기간 추가" 버튼이 있고 누르면 추가 시트가 열린다', (tester) async {
      await open(tester, r: FakeFreePeriodRemote(periods: const []));
      expect(find.text('설정된 자유활동 기간이 없어요'), findsOneWidget);
      await tester.tap(button('기간 추가'));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간 추가'), findsOneWidget);
    });
  });

  group('세 구역과 오늘 경계 (오늘 = 서버의 12월 22일)', () {
    testWidgets('진행 중, 예정, 지난 기간으로 나뉘고 날짜와 날수가 보인다. 진행 중에만 "진행 중" 표시가 붙는다', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('진행 중'), findsNWidgets(2), reason: '구역 제목과 표시');
      expect(find.text('예정'), findsOneWidget);
      expect(find.text('지난 기간'), findsOneWidget);
      expect(find.text(nb('12월 20일 (일)')), findsOneWidget);
      expect(find.text(nb('12월 27일 (일)')), findsOneWidget);
      expect(find.text('8일'), findsOneWidget);
      expect(
        find.text(nb('2027년 1월 4일 (월)')),
        findsOneWidget,
        reason: '내년은 연도가 붙는다',
      );
    });

    testWidgets('종료일이 오늘이면 진행 중, 어제면 지난 기간, 시작일이 내일이면 예정이다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(
          periods: [
            FreePeriod(id: 1, start: d(2026, 12, 15), end: d(2026, 12, 22)),
            FreePeriod(id: 2, start: d(2026, 12, 10), end: d(2026, 12, 21)),
            FreePeriod(id: 3, start: d(2026, 12, 23), end: d(2026, 12, 25)),
          ],
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'12월 22일.*, 진행 중$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'12월 21일.*, 지난 기간$')),
        findsOneWidget,
      );
      expect(find.text('예정'), findsOneWidget);
    });

    testWidgets('비는 구역은 숨긴다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(
          periods: [
            FreePeriod(id: 2, start: d(2027, 1, 4), end: d(2027, 1, 10)),
          ],
        ),
      );
      expect(find.text('예정'), findsOneWidget);
      expect(find.text('지난 기간'), findsNothing);
      expect(find.text('진행 중'), findsNothing);
    });
  });

  group('추가', () {
    testWidgets(
      '두 날짜를 고르면 "추가하기"가 켜지고, 서버에 그 날짜가 가고, 시트가 닫히고 토스트가 뜨고, 다시 받는다',
      (tester) async {
        await open(tester);
        await openAdd(tester);
        expect(enabled(tester, '추가하기'), isFalse);
        await pick(tester, '시작일', 28);
        await pick(tester, '종료일', 31);
        expect(enabled(tester, '추가하기'), isTrue);
        await tester.tap(button('추가하기'));
        await tester.pumpAndSettle();
        expect(remote.calls, contains('create 2026-12-28 2026-12-31'));
        expect(remote.calls.last, 'fetch');
        expect(find.text('자유활동 기간 추가'), findsNothing);
        expect(toast('기간을 추가했어요.'), findsOneWidget);
        expect(find.text(nb('12월 28일 (월)')), findsOneWidget);
      },
    );

    testWidgets('종료일이 시작일보다 앞이면 그 자리에서 알리고 "추가하기"가 꺼진다', (tester) async {
      await open(tester);
      await openAdd(tester);
      await pick(tester, '시작일', 30);
      await pick(tester, '종료일', 28);
      expect(find.text('종료일은 시작일 이후로 골라 주세요.'), findsOneWidget);
      expect(enabled(tester, '추가하기'), isFalse);
    });

    testWidgets('이미 있는 기간과 겹치면 알리고 막는다. 하루만 맞닿아도 겹친다 (1월 4일~10일이 있다)', (
      tester,
    ) async {
      await open(tester);
      await openAdd(tester);
      await pick(tester, '시작일', 30);
      await pick(tester, '종료일', 4, monthsAhead: 1);
      expect(find.text('이미 있는 자유활동 기간과 겹쳐요.'), findsOneWidget);
      expect(enabled(tester, '추가하기'), isFalse);
    });

    testWidgets('하루 떨어져 있으면(1월 3일) 겹치지 않는다', (tester) async {
      await open(tester);
      await openAdd(tester);
      await pick(tester, '시작일', 30);
      await pick(tester, '종료일', 3, monthsAhead: 1);
      expect(find.text('이미 있는 자유활동 기간과 겹쳐요.'), findsNothing);
      expect(enabled(tester, '추가하기'), isTrue);
    });

    testWidgets('날짜 고르기는 서버의 오늘(12월 22일)부터이고 그 이전 날짜는 고를 수 없다', (tester) async {
      await open(tester);
      await openAdd(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^시작일, ')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('12월 21일 월요일, 선택할 수 없음'), findsOneWidget);
      expect(find.bySemanticsLabel('12월 22일 화요일, 오늘'), findsOneWidget);
    });

    testWidgets(
      '서버의 오늘이 앱 시계와 달라도 서버의 오늘을 따른다 (2027년 3월 10일): 시작 달력이 3월이고 그 전날은 고를 수 없다',
      (tester) async {
        await open(
          tester,
          r: FakeFreePeriodRemote(
            today: d(2027, 3, 10),
            periods: [
              FreePeriod(id: 1, start: d(2027, 3, 15), end: d(2027, 3, 20)),
            ],
          ),
        );
        await openAdd(tester);
        await tester.tap(find.bySemanticsLabel(RegExp('^시작일, ')));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('3월 10일 수요일, 오늘'), findsOneWidget);
        expect(find.bySemanticsLabel('3월 9일 화요일, 선택할 수 없음'), findsOneWidget);
      },
    );

    testWidgets('날짜를 고른 뒤 취소하면 "바꾼 날짜가 사라져요."를 묻는다. 계속 고르기는 남는다', (
      tester,
    ) async {
      await open(tester);
      await openAdd(tester);
      await pick(tester, '시작일', 28);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.text('바꾼 날짜가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 고르기'));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간 추가'), findsOneWidget);
    });

    testWidgets('아무것도 안 고르고 취소하면 묻지 않고 닫힌다', (tester) async {
      await open(tester);
      await openAdd(tester);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간 추가'), findsNothing);
      expect(remote.calls, ['fetch']);
    });
  });

  group('수정과 지난 기간', () {
    testWidgets('예정 기간을 누르면 수정 시트가 현재 날짜로 열리고, 바꾸기 전에는 저장이 꺼져 있다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^2027년 1월 4일.*부터')));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간 수정'), findsOneWidget);
      expect(enabled(tester, '저장하기'), isFalse);
      expect(find.text('이 기간 삭제하기'), findsOneWidget);
    });

    testWidgets('종료일을 바꾸어 저장하면 PUT 값이 가고 토스트가 뜨고 목록이 바뀐다 (자기 자신과는 겹치지 않는다)', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^2027년 1월 4일.*부터')));
      await tester.pumpAndSettle();
      await pick(tester, '종료일', 12);
      expect(find.text('이미 있는 자유활동 기간과 겹쳐요.'), findsNothing);
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(remote.calls, contains('update 2 2027-1-4 2027-1-12'));
      expect(toast('저장했어요.'), findsOneWidget);
      expect(
        find.text(nb('1월 12일 (화)')),
        findsNothing,
        reason: '올해가 아니라 연도가 붙는다',
      );
      expect(find.text(nb('2027년 1월 12일 (화)')), findsOneWidget);
    });

    testWidgets('진행 중 기간은 시작일이 지난 날이어도 열리고 원래 시작일이 그대로 보인다', (tester) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 20일.*, 진행 중$')));
      await tester.pumpAndSettle();
      expect(find.text('자유활동 기간 수정'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^시작일, 12월')), findsOneWidget);
    });

    testWidgets('지난 기간은 읽기 전용 시트이다: "지난 기간은 수정할 수 없어요."와 삭제만 있고 저장은 없다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^9월 1일.*, 지난 기간$')));
      await tester.pumpAndSettle();
      expect(find.text('지난 기간은 수정할 수 없어요.'), findsOneWidget);
      expect(button('저장하기'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^시작일, ')), findsNothing);
      expect(button('삭제하기'), findsOneWidget);
      await tester.tap(button('닫기'));
      await tester.pumpAndSettle();
      expect(remote.calls, ['fetch']);
    });
  });

  group('삭제', () {
    testWidgets('수정 시트의 "이 기간 삭제하기" → 확인 시트(날짜, 영향) → 삭제하기 → 서버에서 지우고 토스트', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^2027년 1월 4일.*부터')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이 기간 삭제하기'));
      await tester.pumpAndSettle();
      expect(find.text('이 기간을 삭제할까요?'), findsOneWidget);
      expect(find.text('이미 만들어진 활동은 그대로예요.'), findsOneWidget);
      expect(remote.calls, ['fetch'], reason: '확인 전에는 지우지 않는다');
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(remote.calls, contains('delete 2'));
      expect(toast('삭제했어요.'), findsOneWidget);
      expect(find.text(nb('2027년 1월 4일 (월)')), findsNothing);
    });

    testWidgets('확인 시트에서 돌아가기를 누르면 지우지 않는다', (tester) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^9월 1일.*, 지난 기간$')));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(remote.calls, ['fetch']);
    });

    testWidgets('삭제가 실패하면 시트가 열린 채 시트 안 문구와 토스트가 함께 보이고, 다시 누르면 지워진다', (
      tester,
    ) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(deleteErrors: [http(500, 'SERVER_ERROR')]),
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^9월 1일.*, 지난 기간$')));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(find.text('이 기간을 삭제할까요?'), findsOneWidget);
      expect(inSheet(find.text('삭제하지 못했어요. 잠시 후 다시 시도해 주세요.')), findsOneWidget);
      expect(toast('삭제하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(find.text('이 기간을 삭제할까요?'), findsNothing);
      expect(toast('삭제했어요.'), findsOneWidget);
    });
  });

  group('오류 문구 (코드별, 서버 문구는 보이지 않는다)', () {
    for (final (name, error, text) in [
      (
        '400 INVALID_INPUT',
        http(400, 'INVALID_INPUT'),
        '날짜를 확인해 주세요. 종료일은 시작일 이후, 오늘 이후여야 해요.',
      ),
      (
        '409 OVERLAPPING_PERIOD',
        http(409, 'OVERLAPPING_PERIOD'),
        '이미 있는 자유활동 기간과 겹쳐요.',
      ),
      (
        '409 CONCURRENT_REQUEST',
        http(409, 'CONCURRENT_REQUEST'),
        '다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.',
      ),
      ('500', http(500, 'SERVER_ERROR'), '저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
    ]) {
      testWidgets('추가 $name: 시트 안 문구와 토스트가 함께 보이고 시트가 열려 있다', (tester) async {
        await open(tester, r: FakeFreePeriodRemote(createErrors: [error]));
        await openAdd(tester);
        await pick(tester, '시작일', 28);
        await pick(tester, '종료일', 31);
        await tester.tap(button('추가하기'));
        await tester.pumpAndSettle();
        expect(find.text('자유활동 기간 추가'), findsOneWidget);
        expect(inSheet(find.text(text)), findsOneWidget);
        expect(toast(text), findsOneWidget);
        expect(find.textContaining('서버 문구'), findsNothing);
      });
    }

    testWidgets('404이면 안내 문구와 함께 목록을 다시 받는다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(
          updateErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^2027년 1월 4일.*부터')));
      await tester.pumpAndSettle();
      await pick(tester, '종료일', 12);
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(toast('기간을 찾을 수 없어요. 새로고침해 주세요.'), findsOneWidget);
      expect(remote.calls.where((c) => c == 'fetch').length, 2);
    });

    testWidgets('결과를 알 수 없고 서버에 반영돼 있으면 성공이고, 없으면 실패 문구이다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(createErrors: [network], applyOnError: true),
      );
      await openAdd(tester);
      await pick(tester, '시작일', 28);
      await pick(tester, '종료일', 31);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(toast('기간을 추가했어요.'), findsOneWidget);
      expect(find.text('자유활동 기간 추가'), findsNothing);
    });

    testWidgets('다시 고르면 시트 안 오류 문구가 지워진다', (tester) async {
      await open(
        tester,
        r: FakeFreePeriodRemote(createErrors: [http(500, 'SERVER_ERROR')]),
      );
      await openAdd(tester);
      await pick(tester, '시작일', 28);
      await pick(tester, '종료일', 31);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('저장하지 못했어요. 잠시 후 다시 시도해 주세요.')), findsOneWidget);
      await pick(tester, '종료일', 30);
      expect(inSheet(find.text('저장하지 못했어요. 잠시 후 다시 시도해 주세요.')), findsNothing);
    });
  });
}
