import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/semester_admin/semester_admin_models.dart';
import 'package:app/features/semester_admin/semester_admin_page.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 학기 일정 화면: 상태, 세 구역(서버 상태 기준), 지난 학기는 보기만, 추가/수정/삭제 시트, 보내는 값, 사전 검사,
/// 코드별 오류, 이탈 확인, 저장 뒤 홈 다시 받기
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

  late FakeSemesterAdminRemote remote;
  late FakeSemesterCurrentRemote current;
  late FakeActivityNotifier activities;

  Future<void> open(
    WidgetTester tester, {
    FakeSemesterAdminRemote? r,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeSemesterAdminRemote();
    current = FakeSemesterCurrentRemote.inSemester();
    activities = FakeActivityNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          semesterAdminRemoteProvider.overrideWithValue(remote),
          semesterCurrentRemoteProvider.overrideWithValue(current),
          activityProvider.overrideWith((ref) => activities),
        ],
        child: MaterialApp(
          locale: const Locale('ko', 'KR'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const SemesterAdminPage()),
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
    activities.loadCalls.clear();
    current.calls = 0;
  }

  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<SmashButton>(button(label)).onPressed != null;

  Future<void> openAdd(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('학기 추가'));
    await tester.pumpAndSettle();
  }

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

  /// 예정 학기 하나만 있는 서버 (추가 시험에서 겹치지 않는 날짜를 고르기 쉽다)
  FakeSemesterAdminRemote onlyUpcoming() => FakeSemesterAdminRemote(
    semesters: [
      AdminSemester(
        id: 3,
        start: d(2027, 3, 2),
        end: d(2027, 6, 18),
        status: SemesterStatus.upcoming,
      ),
    ],
  );

  group('상태', () {
    testWidgets('제목은 메뉴 항목 이름과 같고 설명 카드가 있다', (tester) async {
      await open(tester);
      expect(find.text('학기 일정'), findsOneWidget);
      expect(find.textContaining('이 기간에만 활동 투표가 올라와요'), findsOneWidget);
    });

    testWidgets('불러오는 중에는 자리 표시가 있고 + 버튼이 없다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(hangFetch: true),
        settle: false,
      );
      expect(find.bySemanticsLabel('학기 일정을 불러오고 있어요'), findsOneWidget);
      expect(find.bySemanticsLabel('학기 추가'), findsNothing);
    });

    testWidgets('불러오기에 실패하면 오류와 다시 시도가 있고, 다시 시도하면 목록이 나온다', (tester) async {
      await open(tester, r: FakeSemesterAdminRemote(fetchErrors: [network]));
      expect(find.text('학기 일정을 불러오지 못했어요'), findsOneWidget);
      expect(find.bySemanticsLabel('학기 추가'), findsNothing);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('학기 일정을 불러오지 못했어요'), findsNothing);
      expect(find.text('지난 학기'), findsOneWidget);
    });

    testWidgets('서버의 오늘을 알 수 없으면 앱 시계로 대신하지 않고 불러오기 실패로 보인다', (tester) async {
      await open(tester, r: FakeSemesterAdminRemote(noDateHeader: true));
      expect(find.text('학기 일정을 불러오지 못했어요'), findsOneWidget);
    });

    testWidgets('학기가 없으면 안내와 "학기 추가" 버튼이 있고 누르면 추가 시트가 열린다', (tester) async {
      await open(tester, r: FakeSemesterAdminRemote(semesters: const []));
      expect(find.text('등록된 학기가 없어요'), findsOneWidget);
      await tester.tap(button('학기 추가'));
      await tester.pumpAndSettle();
      expect(find.text('학기 추가'), findsWidgets);
      expect(inSheet(button('추가하기')), findsOneWidget);
    });
  });

  group('세 구역 (서버가 준 상태 기준)', () {
    testWidgets('진행 중, 예정, 지난 학기로 나뉘고 지난 학기는 최근이 위이다', (tester) async {
      await open(tester);
      expect(find.text('진행 중'), findsNWidgets(2), reason: '구역 제목과 표시');
      expect(find.text('예정'), findsOneWidget);
      expect(find.text('지난 학기'), findsOneWidget);
      expect(find.text('지난 학기는 보기만 할 수 있어요.'), findsOneWidget);
      final y2026 = tester.getTopLeft(
        find.bySemanticsLabel(RegExp('^3월 2일.*지난 학기\$')),
      );
      final y2025 = tester.getTopLeft(
        find.bySemanticsLabel(RegExp('^2025년 9월 1일.*지난 학기\$')),
      );
      expect(y2026.dy, lessThan(y2025.dy));
    });

    testWidgets('비는 구역은 숨긴다', (tester) async {
      await open(tester, r: onlyUpcoming());
      expect(find.text('예정'), findsOneWidget);
      expect(find.text('지난 학기'), findsNothing);
      expect(find.text('진행 중'), findsNothing);
    });
  });

  group('지난 학기는 보기만 된다', () {
    testWidgets('눌러도 수정 시트가 열리지 않고 삭제할 길도 없다', (tester) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^2025년 9월 1일.*지난 학기\$')));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('학기 수정'), findsNothing);
      expect(find.text('이 학기 삭제하기'), findsNothing);
      expect(remote.calls, ['fetch']);
    });
  });

  group('추가', () {
    testWidgets('두 날짜를 고르면 "추가하기"가 켜지고, 서버에 그 날짜가 가고, 토스트가 뜨고, 다시 받는다', (
      tester,
    ) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      expect(enabled(tester, '추가하기'), isFalse);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      expect(enabled(tester, '추가하기'), isTrue);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(remote.calls, contains('create 2026-12-15 2026-12-28'));
      expect(remote.calls.last, 'fetch');
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(toast('학기를 추가했어요.'), findsOneWidget);
    });

    testWidgets('저장하면 홈의 학기 정보와 오늘 활동을 다시 받는다', (tester) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(
        activities.loadCalls.where((silent) => silent),
        hasLength(1),
        reason: '오늘 활동을 조용히 다시 받는다',
      );
    });

    testWidgets('실패하면 홈을 다시 받지 않는다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          semesters: onlyUpcoming().semesters,
          createErrors: [http(500, 'X')],
        ),
      );
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(activities.loadCalls, isEmpty);
    });

    testWidgets('종강일이 시작일보다 앞이면 그 자리에서 알리고 "추가하기"가 꺼진다', (tester) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      await pick(tester, '시작일', 28, monthsAhead: 0);
      await pick(tester, '종강일', 5, monthsAhead: 0);
      // 시작 2025-1-28, 종강 2026-12-5 → 앞서지 않는다. 시작을 종강 뒤로 옮긴다
      await pick(tester, '시작일', 20, monthsAhead: 23);
      expect(inSheet(find.text('종강일은 시작일 이후로 골라 주세요.')), findsOneWidget);
      expect(enabled(tester, '추가하기'), isFalse);
    });

    testWidgets('다른 학기와 겹치면 어느 학기와 겹치는지 알리고 "추가하기"가 꺼진다', (tester) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28, monthsAhead: 3);
      expect(
        inSheet(find.textContaining('이미 있는 학기(2027년 3월 2일')),
        findsOneWidget,
      );
      expect(enabled(tester, '추가하기'), isFalse);
    });

    testWidgets('시작일은 과거도 고를 수 있다 (이미 시작한 학기를 늦게 등록)', (tester) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      expect(enabled(tester, '추가하기'), isTrue);
    });

    testWidgets('시트를 바꾼 채 닫으려 하면 확인을 묻고, "계속 고르기"로 돌아온다', (tester) async {
      await open(tester, r: onlyUpcoming());
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(find.text('바꾼 날짜가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 고르기'));
      await tester.pumpAndSettle();
      expect(inSheet(button('추가하기')), findsOneWidget);
    });
  });

  group('수정', () {
    testWidgets('진행 중 학기를 열면 "이미 만든 활동은 그대로" 안내가 있고, 예정 학기에는 없다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^9월 1일.*진행 중\$')));
      await tester.pumpAndSettle();
      expect(
        inSheet(find.text('이미 만든 활동은 그대로 남고 앞으로 만들 활동에만 적용돼요.')),
        findsOneWidget,
      );
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      expect(
        inSheet(find.text('이미 만든 활동은 그대로 남고 앞으로 만들 활동에만 적용돼요.')),
        findsNothing,
      );
    });

    testWidgets('예정 학기의 종강일을 바꾸면 PUT이 가고 저장 토스트가 뜨고 홈을 다시 받는다', (tester) async {
      await open(tester);
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      expect(enabled(tester, '저장하기'), isFalse, reason: '바꾼 것이 없으면 꺼져 있다');
      await pick(tester, '종강일', 25, monthsAhead: 6);
      expect(enabled(tester, '저장하기'), isTrue);
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(
        remote.calls.any((c) => c.startsWith('update 3 2027-3-2 ')),
        isTrue,
      );
      expect(toast('저장했어요.'), findsOneWidget);
      expect(activities.loadCalls.where((s) => s), hasLength(1));
    });

    testWidgets('수정 시트의 "이 학기 삭제하기"는 삭제 확인 시트로 이어진다', (tester) async {
      await open(tester);
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button('이 학기 삭제하기'));
      await tester.pumpAndSettle();
      expect(find.text('이 학기를 삭제할까요?'), findsOneWidget);
      expect(remote.calls.any((c) => c.startsWith('delete')), isFalse);
    });
  });

  group('홈이 떠 있으면 학기 정보를 다시 받는다 (invalidate)', () {
    /// 홈의 방학 안내가 보고 있는 것처럼 학기 정보를 붙들어 둔다
    ProviderContainer hold(WidgetTester tester) {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SemesterAdminPage)),
      );
      final sub = container.listen(semesterCurrentProvider, (_, _) {});
      addTearDown(sub.close);
      return container;
    }

    testWidgets('저장하면 다시 받고, 삭제해도 다시 받는다', (tester) async {
      await open(tester, r: onlyUpcoming());
      hold(tester);
      await tester.pumpAndSettle();
      expect(current.calls, 1, reason: '붙들 때 한 번');
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(current.calls, 2, reason: '저장 뒤');
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button('이 학기 삭제하기'));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(current.calls, 3, reason: '삭제 뒤');
    });

    testWidgets('실패하면 다시 받지 않는다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          semesters: onlyUpcoming().semesters,
          createErrors: [http(500, 'X')],
        ),
      );
      hold(tester);
      await tester.pumpAndSettle();
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(current.calls, 1);
    });
  });

  group('삭제 확인', () {
    Future<void> openDelete(WidgetTester tester) async {
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button('이 학기 삭제하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('확인 없이는 지워지지 않고, "삭제하기"를 눌러야 DELETE가 간다', (tester) async {
      await open(tester);
      await openDelete(tester);
      expect(remote.calls.any((c) => c.startsWith('delete')), isFalse);
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(remote.calls, contains('delete 3'));
      expect(toast('삭제했어요.'), findsOneWidget);
    });

    testWidgets('"돌아가기"는 지우지 않는다', (tester) async {
      await open(tester);
      await openDelete(tester);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(remote.calls.any((c) => c.startsWith('delete')), isFalse);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('학기가 여럿이면 마지막 학기 경고가 없다', (tester) async {
      await open(tester);
      await openDelete(tester);
      expect(find.text('등록된 학기가 없으면 방학에도 투표가 올라와요.'), findsNothing);
    });

    testWidgets('등록된 학기가 이것 하나뿐이면 "등록된 학기가 없으면 방학에도 투표가 올라와요" 경고가 있다', (
      tester,
    ) async {
      await open(tester, r: onlyUpcoming());
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button('이 학기 삭제하기'));
      await tester.pumpAndSettle();
      expect(find.text('등록된 학기가 없으면 방학에도 투표가 올라와요.'), findsOneWidget);
    });

    testWidgets('삭제는 오늘 활동을 다시 받지는 않고 홈 학기 정보만 다시 받는다', (tester) async {
      await open(tester);
      await openDelete(tester);
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(activities.loadCalls, isEmpty);
    });
  });

  group('오류 문구 (코드별, 서버 문구는 보이지 않는다)', () {
    Future<void> tryAdd(WidgetTester tester, Object error) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          semesters: onlyUpcoming().semesters,
          createErrors: [error],
        ),
      );
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
    }

    for (final (name, error, text) in [
      (
        '400 INVALID_INPUT',
        http(400, 'INVALID_INPUT'),
        '날짜를 확인해 주세요. 종강일은 시작일 이후, 오늘 이후여야 해요.',
      ),
      (
        '409 OVERLAPPING_PERIOD',
        http(409, 'OVERLAPPING_PERIOD'),
        '이미 있는 학기와 겹쳐요.',
      ),
      (
        '409 CONCURRENT_REQUEST',
        http(409, 'CONCURRENT_REQUEST'),
        '다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.',
      ),
      ('500', http(500, 'SERVER_ERROR'), '저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
      ('연결 끊김 (서버에 없음)', network, '저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
    ]) {
      testWidgets('추가 $name: 시트 안 문구와 토스트가 함께 보이고 시트가 열려 있다', (tester) async {
        await tryAdd(tester, error);
        expect(inSheet(button('추가하기')), findsOneWidget);
        expect(inSheet(find.text(text)), findsOneWidget);
        expect(toast(text), findsOneWidget);
        expect(find.textContaining('서버 문구'), findsNothing);
      });
    }

    testWidgets(
      '409: 화면이 모르던 학기(다른 임원이 방금 추가)와 겹치면 목록을 다시 받아 그 학기의 날짜를 알려 준다',
      (tester) async {
        await open(
          tester,
          r: FakeSemesterAdminRemote(
            semesters: onlyUpcoming().semesters,
            createErrors: [http(409, 'OVERLAPPING_PERIOD')],
          ),
        );
        // 시트를 연 뒤, 서버에만 12월 10일 ~ 12월 20일 학기가 생긴다
        await openAdd(tester);
        remote.semesters = [
          ...remote.semesters,
          AdminSemester(
            id: 9,
            start: d(2026, 12, 10),
            end: d(2026, 12, 20),
            status: SemesterStatus.ongoing,
          ),
        ];
        await pick(tester, '시작일', 15);
        await pick(tester, '종강일', 28);
        await tester.tap(button('추가하기'));
        await tester.pumpAndSettle();
        expect(
          inSheet(find.textContaining('이미 있는 학기(12월 10일')),
          findsOneWidget,
          reason: '겹치는 학기의 날짜가 시트 안에 보인다',
        );
        expect(remote.calls.where((c) => c == 'fetch').length, 2);
      },
    );

    testWidgets(
      '409는 서버가 겹친다고 했는데 화면에 겹치는 학기가 없으면 일반 문구이다 (이미 화면 목록과 서버가 다른 경우)',
      (tester) async {
        await tryAdd(tester, http(409, 'OVERLAPPING_PERIOD'));
        expect(toast('이미 있는 학기와 겹쳐요.'), findsOneWidget);
      },
    );

    testWidgets('수정 중 409: 겹치는 학기의 날짜를 알려 준다 (목록이 서버와 다를 때)', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          updateErrors: [http(409, 'OVERLAPPING_PERIOD')],
        ),
      );
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await pick(tester, '종강일', 25, monthsAhead: 6);
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(toast('이미 있는 학기와 겹쳐요.'), findsOneWidget);
    });

    testWidgets('404이면 안내 문구와 함께 목록을 다시 받는다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          updateErrors: [http(404, 'RESOURCE_NOT_FOUND')],
        ),
      );
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await pick(tester, '종강일', 25, monthsAhead: 6);
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(toast('학기를 찾을 수 없어요. 새로고침해 주세요.'), findsOneWidget);
      expect(remote.calls.where((c) => c == 'fetch').length, 2);
    });

    testWidgets('결과를 알 수 없고 서버에 반영돼 있으면 성공이다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(
          semesters: onlyUpcoming().semesters,
          createErrors: [network],
          applyOnError: true,
        ),
      );
      await openAdd(tester);
      await pick(tester, '시작일', 15);
      await pick(tester, '종강일', 28);
      await tester.tap(button('추가하기'));
      await tester.pumpAndSettle();
      expect(toast('학기를 추가했어요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(activities.loadCalls.where((s) => s), hasLength(1));
    });

    testWidgets('삭제 실패는 시트 안과 토스트에 삭제 문구가 보이고 시트가 닫히지 않는다', (tester) async {
      await open(
        tester,
        r: FakeSemesterAdminRemote(deleteErrors: [http(500, 'X')]),
      );
      await tester.tap(
        find.bySemanticsLabel(RegExp('^2027년 3월 2일.*일\$')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button('이 학기 삭제하기'));
      await tester.pumpAndSettle();
      await tester.tap(button('삭제하기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('삭제하지 못했어요. 잠시 후 다시 시도해 주세요.')), findsOneWidget);
      expect(toast('삭제하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('다시 고르면 시트 안 오류 문구가 지워진다', (tester) async {
      await tryAdd(tester, http(500, 'SERVER_ERROR'));
      const text = '저장하지 못했어요. 잠시 후 다시 시도해 주세요.';
      expect(inSheet(find.text(text)), findsOneWidget);
      await pick(tester, '종강일', 27);
      expect(inSheet(find.text(text)), findsNothing);
    });
  });

  testWidgets('당겨서 새로고침하면 목록을 다시 받는다', (tester) async {
    await open(tester);
    // 화면 높이의 4분의 1보다 더 당겨야 새로고침이 시작된다
    await tester.drag(find.byType(ListView).first, const Offset(0, 800));
    await tester.pumpAndSettle();
    expect(remote.calls.where((c) => c == 'fetch').length, 2);
  });
}
