import 'dart:ui' show Tristate;

import '../../support/typing.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_applications.dart';
import 'package:app/features/applications/application_detail_page.dart';
import 'package:app/features/applications/application_detail_provider.dart';
import 'package:app/features/applications/application_models.dart';
import 'package:app/features/applications/applications_page.dart';
import 'package:app/features/applications/applications_provider.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:flutter_file_saver/flutter_file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 목록과 상세: 확인 없이는 호출이 가지 않음, 전체 합격의 N과 M, 이미 부원 표시와 합격 막힘, 검색, 메모, 나가기 보호, 오류 안내, 실제 라우터
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  ApplicationRecord rec(
    int id,
    String name, {
    ApplicationStatus status = ApplicationStatus.pending,
    bool member = false,
    String? memo,
    List<ApplicationMemoItem> memos = const [],
    List<ApplicationAnswerItem> answers = const [],
  }) => ApplicationRecord(
    id: id,
    name: name,
    studentNo: '20261000$id',
    department: '체육교육과',
    phone: '010-9999-000$id',
    availabilities: 'MON:SLOT_13_15',
    status: status,
    createdAt: '2026-12-03T15:00:00',
    memo: memo,
    alreadyMember: member,
    memos: memos,
    answers: answers,
  );

  /// 처리 대기 7명(이미 부원 2명), 합격 1명, 불합격 1명
  List<ApplicationRecord> items() => [
    rec(1, '김서연', memo: '면접 잘 봄'),
    rec(2, '이도윤', member: true),
    rec(3, '박지후'),
    rec(4, '최하린'),
    rec(5, '정우진', member: true),
    rec(6, '한예준'),
    rec(7, '오서윤'),
    rec(8, '강민준', status: ApplicationStatus.accepted, member: true),
    rec(9, '임수아', status: ApplicationStatus.rejected),
  ];

  ApplicationsState listState(
    List<ApplicationRecord> list, {
    bool needsRecheck = false,
  }) => ApplicationsState(
    phase: ListPhase.ready,
    items: list,
    formOpen: true,
    formStatus: FormStatus.ready,
    needsRecheck: needsRecheck,
  );

  Future<FakeApplicationsNotifier> openList(
    WidgetTester tester,
    ApplicationsState state, {
    Future<AcceptAllOutcome> Function()? onAcceptAll,
    ApplicationExcelFetcher? fetch,
    ApplicationExcelSaver? save,
    double height = 2400,
    FormAvailability? availabilityAfterToggle,
    FormToggleResult saveResult = FormToggleResult.done,
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeApplicationsNotifier(
      initial: state,
      onAcceptAll: onAcceptAll,
      availabilityAfterToggle: availabilityAfterToggle,
      saveResult: saveResult,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          applicationsProvider.overrideWith((r) => fake),
          applicationExcelFetcherProvider.overrideWithValue(
            fetch ?? () async => const [1],
          ),
          applicationExcelSaverProvider.overrideWithValue(save ?? (b) async {}),
        ],
        child: MaterialApp(home: const ApplicationsPage()),
      ),
    );
    await tester.pumpAndSettle();
    fake.calls.clear();
    return fake;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  group('목록', () {
    testWidgets('상태 전환에 전체 수가 보이고 처리 대기 요약에 이미 부원 수가 보인다', (tester) async {
      await openList(tester, listState(items()));
      expect(find.text('대기 7'), findsOneWidget);
      expect(find.text('합격 1'), findsOneWidget);
      expect(find.text('불합격 1'), findsOneWidget);
      expect(find.text('처리 대기 7명'), findsWidgets);
      expect(find.text('이미 부원인 지원서 2명이 들어 있어요.'), findsOneWidget);
    });

    testWidgets('이미 부원이에요 표시는 처리 대기 지원서에만 아이콘과 글자로 붙는다', (tester) async {
      await openList(tester, listState(items()));
      expect(find.text('이미 부원이에요'), findsNWidgets(2));
      expect(find.byIcon(Icons.how_to_reg_outlined), findsNWidgets(2));
      await tester.tap(find.text('합격 1'));
      await tester.pumpAndSettle();
      expect(find.text('강민준'), findsOneWidget);
      expect(
        find.text('이미 부원이에요'),
        findsNothing,
        reason: '합격한 지원서는 이미 부원이어도 표시하지 않는다',
      );
    });

    testWidgets('상태 전환은 한 줄 세 칸이고 스크린리더는 "처리 대기 7건"처럼 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      await openList(tester, listState(items()));
      final tops = {
        for (final t in ['대기 7', '합격 1', '불합격 1'])
          tester.getCenter(find.text(t)).dy,
      };
      expect(tops, hasLength(1));
      for (final (label, selected) in [
        ('처리 대기 7건', true),
        ('합격 1건', false),
        ('불합격 1건', false),
      ]) {
        final data = tester
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue, reason: label);
        expect(
          data.flagsCollection.isSelected,
          selected ? Tristate.isTrue : Tristate.isFalse,
          reason: label,
        );
      }
      expect(find.bySemanticsLabel('대기 7'), findsNothing);
      handle.dispose();
    });

    testWidgets('카드에는 연락처가 보이지 않는다 (학번과 학과만)', (tester) async {
      await openList(tester, listState(items()));
      expect(find.textContaining('010-'), findsNothing);
      expect(find.textContaining('202610001'), findsWidgets);
    });

    testWidgets('상태 전환으로 합격과 불합격 목록을 본다', (tester) async {
      await openList(tester, listState(items()));
      expect(find.text('김서연'), findsOneWidget);
      await tester.tap(find.text('불합격 1'));
      await tester.pumpAndSettle();
      expect(find.text('임수아'), findsOneWidget);
      expect(find.text('김서연'), findsNothing);
    });

    testWidgets('검색은 이름이나 학번으로 찾고, 없으면 검색 결과 없음과 지우기가 나온다', (tester) async {
      await openList(tester, listState(items()));
      await tester.enterText(find.byType(TextField).first, '서연');
      await tester.pumpAndSettle();
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('박지후'), findsNothing);
      expect(find.text('검색 결과 1명'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '202610003');
      await tester.pumpAndSettle();
      expect(find.text('박지후'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '없는이름');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요'), findsOneWidget);
      await tester.tap(button('검색어 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('김서연'), findsOneWidget);
    });

    testWidgets('지원서가 하나도 없으면 아직 지원서가 없다고 안내한다', (tester) async {
      await openList(tester, listState(const []));
      expect(find.text('아직 지원서가 없어요'), findsOneWidget);
    });

    testWidgets('고른 상태에 지원서가 없으면 그 상태로 안내한다', (tester) async {
      await openList(
        tester,
        listState([rec(8, '강민준', status: ApplicationStatus.accepted)]),
      );
      expect(find.text('처리 대기 지원서가 없어요'), findsWidgets);
    });

    testWidgets('불러오기 실패는 다시 시도로 서버를 다시 부른다', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final fake = FakeApplicationsNotifier(
        initial: const ApplicationsState(phase: ListPhase.failed),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [applicationsProvider.overrideWith((r) => fake)],
          child: MaterialApp(home: const ApplicationsPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('지원서를 불러오지 못했어요'), findsOneWidget);
      fake.calls.clear();
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load']);
    });

    testWidgets('앱으로 돌아오면 조용히 다시 받는다 (검색어는 그대로)', (tester) async {
      final fake = await openList(tester, listState(items()));
      await tester.enterText(find.byType(TextField).first, '서연');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fake.calls, ['load silent']);
      expect(find.text('검색 결과 1명'), findsOneWidget);
    });
  });

  group('전체 합격', () {
    testWidgets('확인 시트가 N과 M을 처리 대기 지원서 중 이미 부원 기준으로 알리고, 확인 전에는 호출하지 않는다', (
      tester,
    ) async {
      final fake = await openList(tester, listState(items()));
      await tester.tap(button('전체 합격'));
      await tester.pumpAndSettle();
      expect(
        find.text('5명이 합격하고, 2명은 이미 부원이라 건너뛰어요. 건너뛴 지원서는 처리 대기에 남아요.'),
        findsOneWidget,
        reason: '처리 대기 7명 중 이미 부원 2명 (합격한 강민준은 세지 않는다)',
      );
      expect(inSheet(find.textContaining('되돌릴 수 없어요')), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
    });

    testWidgets('건너뜀이 없으면 "N명이 합격해요"만 알린다', (tester) async {
      await openList(tester, listState([rec(1, '김서연'), rec(3, '박지후')]));
      await tester.tap(button('전체 합격'));
      await tester.pumpAndSettle();
      expect(find.text('2명이 합격해요.'), findsOneWidget);
      expect(find.textContaining('건너뛰어요'), findsNothing);
    });

    testWidgets('확인하면 한 번 호출하고, 결과 숫자는 서버 응답을 쓴다 (확인할 때와 다르면 알린다)', (
      tester,
    ) async {
      final fake = await openList(
        tester,
        listState(items()),
        onAcceptAll: () async => const AcceptAllOutcome(
          AcceptAllKind.done,
          result: AcceptAllResult(
            accepted: 4,
            skipped: 3,
            skippedAlreadyMember: 3,
          ),
          previewAccept: 5,
        ),
      );
      await tester.tap(button('전체 합격'));
      await tester.pumpAndSettle();
      await tester.tap(button('전체 합격하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['acceptAll']);
      expect(find.text('4명을 합격 처리했어요.'), findsOneWidget);
      expect(find.textContaining('이미 부원인 3명은 건너뛰었어요'), findsOneWidget);
      expect(find.textContaining('확인할 때와 숫자가 달라요'), findsOneWidget);
    });

    Future<void> runAcceptAll(
      WidgetTester tester,
      AcceptAllResult result,
    ) async {
      await openList(
        tester,
        listState(items()),
        onAcceptAll: () async => AcceptAllOutcome(
          AcceptAllKind.done,
          result: result,
          previewAccept: result.accepted,
        ),
      );
      await tester.tap(button('전체 합격'));
      await tester.pumpAndSettle();
      await tester.tap(button('전체 합격하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('결과: 이미 부원만 건너뛰면 탈퇴한 지원자 말은 없다', (tester) async {
      await runAcceptAll(
        tester,
        const AcceptAllResult(accepted: 5, skipped: 2, skippedAlreadyMember: 2),
      );
      expect(find.text('5명을 합격 처리했어요.'), findsOneWidget);
      expect(find.textContaining('이미 부원인 2명은 건너뛰었어요'), findsOneWidget);
      expect(find.textContaining('탈퇴한 지원자'), findsNothing);
    });

    testWidgets('결과: 탈퇴한 지원자만 건너뛰면 이미 부원 말은 없다', (tester) async {
      await runAcceptAll(
        tester,
        const AcceptAllResult(
          accepted: 4,
          skipped: 2,
          skippedAlreadyMember: 0,
          skippedAnonymized: 2,
        ),
      );
      expect(find.textContaining('탈퇴한 지원자 2명은 건너뛰었어요'), findsOneWidget);
      expect(inSheet(find.textContaining('이미 부원')), findsNothing);
    });

    testWidgets('결과: 둘 다 있으면 한 문장으로 이유별 건수를 알린다', (tester) async {
      await runAcceptAll(
        tester,
        const AcceptAllResult(
          accepted: 5,
          skipped: 3,
          skippedAlreadyMember: 2,
          skippedAnonymized: 1,
        ),
      );
      expect(
        find.text('이미 부원인 2명과 탈퇴한 지원자 1명은 건너뛰었어요. 건너뛴 지원서는 처리 대기에 남아 있어요.'),
        findsOneWidget,
      );
      expect(find.textContaining('다른 이유'), findsNothing);
    });

    testWidgets('결과: 건너뜀이 없으면 건너뜀 문구가 없다', (tester) async {
      await runAcceptAll(
        tester,
        const AcceptAllResult(accepted: 7, skipped: 0, skippedAlreadyMember: 0),
      );
      expect(find.text('7명을 합격 처리했어요.'), findsOneWidget);
      expect(find.textContaining('건너뛰었어요'), findsNothing);
    });

    testWidgets('결과: 이전 서버 응답(skippedAnonymized 없음)은 이미 부원만 보인다', (
      tester,
    ) async {
      await runAcceptAll(
        tester,
        AcceptAllResult.fromJson({'accepted': 3, 'skipped': 2}),
      );
      expect(find.textContaining('이미 부원인 2명은 건너뛰었어요'), findsOneWidget);
      expect(find.textContaining('탈퇴한 지원자'), findsNothing);
    });

    testWidgets('결과: 알 수 없는 이유로 건너뛴 수는 따로 알린다', (tester) async {
      await runAcceptAll(
        tester,
        const AcceptAllResult(
          accepted: 1,
          skipped: 4,
          skippedAlreadyMember: 1,
          skippedAnonymized: 1,
        ),
      );
      expect(find.textContaining('2명은 다른 이유로 건너뛰었어요'), findsOneWidget);
    });

    test('건너뛴 이유 문구 함수: 0건인 이유는 빼고, 둘 다 0이면 null', () {
      expect(
        acceptAllSkipText(
          const AcceptAllResult(
            accepted: 1,
            skipped: 0,
            skippedAlreadyMember: 0,
          ),
        ),
        isNull,
      );
      expect(
        acceptAllSkipText(
          const AcceptAllResult(
            accepted: 1,
            skipped: 1,
            skippedAlreadyMember: 0,
            skippedAnonymized: 1,
          ),
        ),
        '탈퇴한 지원자 1명은 건너뛰었어요. 건너뛴 지원서는 처리 대기에 남아 있어요.',
      );
      expect(
        acceptAllOtherSkipped(
          const AcceptAllResult(
            accepted: 1,
            skipped: 1,
            skippedAlreadyMember: 1,
            skippedAnonymized: 1,
          ),
        ),
        0,
        reason: '음수가 되지 않는다',
      );
    });

    testWidgets('숫자가 같으면 다르다는 말을 하지 않는다', (tester) async {
      await openList(
        tester,
        listState(items()),
        onAcceptAll: () async => const AcceptAllOutcome(
          AcceptAllKind.done,
          result: AcceptAllResult(
            accepted: 5,
            skipped: 2,
            skippedAlreadyMember: 2,
          ),
          previewAccept: 5,
        ),
      );
      await tester.tap(button('전체 합격'));
      await tester.pumpAndSettle();
      await tester.tap(button('전체 합격하기'));
      await tester.pumpAndSettle();
      expect(find.text('5명을 합격 처리했어요.'), findsOneWidget);
      expect(find.textContaining('숫자가 달라요'), findsNothing);
    });

    testWidgets('합격시킬 지원서가 없으면 누를 수 없고 이유가 보인다', (tester) async {
      await openList(
        tester,
        listState([rec(2, '이도윤', member: true), rec(5, '정우진', member: true)]),
      );
      expect(tester.widget<SmashButton>(button('전체 합격')).onPressed, isNull);
      expect(find.text('처리 대기 지원서가 모두 이미 부원이라 합격시킬 수 없어요.'), findsOneWidget);
    });

    testWidgets('처리 대기가 없으면 이유가 다르다', (tester) async {
      await openList(
        tester,
        listState([rec(8, '강민준', status: ApplicationStatus.accepted)]),
      );
      expect(tester.widget<SmashButton>(button('전체 합격')).onPressed, isNull);
      expect(find.text('처리 대기 지원서가 없어요.'), findsWidgets);
    });

    testWidgets('처리됐는지 모르면 다시 실행할 수 없고 새로고침을 안내한다', (tester) async {
      await openList(tester, listState(items(), needsRecheck: true));
      expect(tester.widget<SmashButton>(button('전체 합격')).onPressed, isNull);
      expect(find.textContaining('당겨서 새로고침'), findsOneWidget);
    });

    for (final (kind, text) in [
      (AcceptAllKind.failedRechecked, '서버의 현재 목록을 다시 받았어요'),
      (AcceptAllKind.failedUnverified, '처리됐는지 확인하지 못했어요'),
    ]) {
      testWidgets('실패 안내: $kind', (tester) async {
        await openList(
          tester,
          listState(items()),
          onAcceptAll: () async => AcceptAllOutcome(kind),
        );
        await tester.tap(button('전체 합격'));
        await tester.pumpAndSettle();
        await tester.tap(button('전체 합격하기'));
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
      });
    }
  });

  group('지원 접수와 내보내기', () {
    testWidgets('접수 끄기는 확인 시트를 거쳐야 호출한다', (tester) async {
      final fake = await openList(tester, listState(items()));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('접수를 멈출까요?'), findsOneWidget);
      expect(find.text('지금부터 새 지원서를 받지 않아요.'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('접수 멈추기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['form false']);
      expect(find.text('접수를 멈췄어요.'), findsOneWidget);
    });

    testWidgets('엑셀 내보내기 성공', (tester) async {
      var saved = 0;
      await openList(tester, listState(items()), save: (b) async => saved++);
      await tester.tap(find.bySemanticsLabel('엑셀로 내보내기'));
      await tester.pumpAndSettle();
      expect(saved, 1);
      expect(find.text('엑셀 파일을 저장했어요.'), findsOneWidget);
    });

    testWidgets('엑셀 받기 실패 안내 (예외 글자와 개인정보는 보이지 않는다)', (tester) async {
      await openList(
        tester,
        listState(items()),
        fetch: () async => throw StateError('내부 오류 2026101001'),
      );
      await tester.tap(find.bySemanticsLabel('엑셀로 내보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('엑셀 파일을 받지 못했어요.'), findsOneWidget);
      expect(find.textContaining('내부 오류'), findsNothing);
      expect(find.textContaining('2026101001'), findsNothing);
    });

    testWidgets('엑셀 저장을 취소하면 준비 안내가 사라지고 아무 안내도 하지 않는다', (tester) async {
      await openList(
        tester,
        listState(items()),
        save: (b) async => throw FileSaverCancelledException(),
      );
      await tester.tap(find.bySemanticsLabel('엑셀로 내보내기'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('엑셀 파일을'), findsNothing);
    });

    testWidgets('엑셀 저장 실패는 받기 실패와 다르게 안내한다', (tester) async {
      await openList(
        tester,
        listState(items()),
        save: (b) async => throw StateError('권한'),
      );
      await tester.tap(find.bySemanticsLabel('엑셀로 내보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('저장하지 못했어요. 저장 위치와 저장 권한'), findsOneWidget);
      expect(find.textContaining('받지 못했어요'), findsNothing);
    });
  });

  // ------------------------------------------------------------ 상세

  Future<FakeApplicationDetailNotifier> openDetail(
    WidgetTester tester,
    ApplicationDetailState state, {
    ApplicationActionResult Function(String)? onAction,
    bool viaPush = false,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeApplicationDetailNotifier(
      1,
      initial: state,
      onAction: onAction,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [applicationDetailProvider.overrideWith((r, id) => fake)],
        child: MaterialApp(
          home: viaPush
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              const ApplicationReviewPage(applicationId: 1),
                        ),
                      ),
                      child: const Text('열기'),
                    ),
                  ),
                )
              : const ApplicationReviewPage(applicationId: 1),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    if (viaPush) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }
    fake.calls.clear();
    return fake;
  }

  ApplicationDetailState detail(ApplicationRecord r) =>
      ApplicationDetailState(phase: DetailPhase.ready, record: r);

  const memo = ApplicationMemoItem(
    id: 5,
    adminName: '김하늘',
    content: '면접 좋았어요',
    createdAt: '2026-12-05T10:30',
  );

  group('상세: 상태별 단추', () {
    testWidgets('처리 대기: 합격과 불합격', (tester) async {
      await openDetail(tester, detail(rec(1, '김서연')));
      expect(button('합격 처리'), findsOneWidget);
      expect(button('불합격 처리'), findsOneWidget);
      expect(button('불합격 취소'), findsNothing);
      expect(tester.widget<SmashButton>(button('합격 처리')).onPressed, isNotNull);
      expect(
        find.text('010-9999-0001'),
        findsOneWidget,
        reason: '상세에는 연락처가 보인다',
      );
    });

    for (final (raw, shown) in [
      ('01099990001', '010-9999-0001'),
      ('010-99990001', '010-9999-0001'),
      ('+82 10-9999-0001', '+82 10-9999-0001'),
    ]) {
      testWidgets('전화번호 "$raw"는 "$shown"로 보인다 (공용 규칙, 맞지 않는 값은 그대로)', (
        tester,
      ) async {
        await openDetail(
          tester,
          detail(
            ApplicationRecord(
              id: 1,
              name: '김서연',
              studentNo: '20261001',
              department: '체육교육과',
              phone: raw,
              availabilities: 'MON:SLOT_13_15',
              status: ApplicationStatus.pending,
              createdAt: '2026-12-03T15:00:00',
              alreadyMember: false,
              memos: const [],
              answers: const [],
            ),
          ),
        );
        expect(find.text(shown), findsOneWidget);
      });
    }

    testWidgets('합격: 처리 단추가 없고 가입 안내가 있다', (tester) async {
      await openDetail(
        tester,
        detail(rec(8, '강민준', status: ApplicationStatus.accepted, member: true)),
      );
      expect(button('합격 처리'), findsNothing);
      expect(button('불합격 처리'), findsNothing);
      expect(button('불합격 취소'), findsNothing);
      expect(find.textContaining('지원자가 앱에서 가입하면 부원이 돼요'), findsOneWidget);
    });

    testWidgets('불합격: 불합격 취소만', (tester) async {
      await openDetail(
        tester,
        detail(rec(9, '임수아', status: ApplicationStatus.rejected)),
      );
      expect(button('불합격 취소'), findsOneWidget);
      expect(button('합격 처리'), findsNothing);
      expect(button('불합격 처리'), findsNothing);
    });

    testWidgets('이미 부원이면 합격이 막히고 이유가 보이며 불합격은 된다', (tester) async {
      final fake = await openDetail(
        tester,
        detail(rec(2, '이도윤', member: true)),
      );
      expect(tester.widget<SmashButton>(button('합격 처리')).onPressed, isNull);
      expect(find.text('이미 부원이라 합격시킬 수 없어요.'), findsOneWidget);
      expect(find.textContaining('같은 학번의 계정이 있어서'), findsOneWidget);
      expect(find.text('이미 부원이에요'), findsOneWidget);
      expect(tester.widget<SmashButton>(button('불합격 처리')).onPressed, isNotNull);
      await tester.tap(button('합격 처리'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
    });

    testWidgets('처리 중에는 단추가 잠긴다', (tester) async {
      await openDetail(
        tester,
        ApplicationDetailState(
          phase: DetailPhase.ready,
          record: rec(1, '김서연'),
          acting: true,
        ),
        settle: false,
      );
      expect(tester.widget<SmashButton>(button('불합격 처리')).onPressed, isNull);
      expect(tester.widget<SmashButton>(button('합격 처리')).isLoading, isTrue);
    });
  });

  group('상세: 확인 시트와 호출', () {
    testWidgets('합격: 영향을 알리고 확인해야 호출한다', (tester) async {
      final fake = await openDetail(tester, detail(rec(1, '김서연')));
      await tester.tap(button('합격 처리'));
      await tester.pumpAndSettle();
      expect(find.text('김서연님을 합격 처리할까요?'), findsOneWidget);
      expect(find.textContaining('부원 계정이 만들어져요'), findsOneWidget);
      expect(find.textContaining('가능 요일로 함께 등록돼요'), findsOneWidget);
      expect(find.textContaining('알림은 가지 않아요'), findsOneWidget);
      expect(find.textContaining('되돌리는 버튼은 없어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      await tester.tap(button('합격 처리'));
      await tester.pumpAndSettle();
      await tester.tap(button('합격 처리하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['accept']);
      expect(find.text('합격 처리했어요.'), findsOneWidget);
    });

    testWidgets('불합격: 취소할 수 있다고 알리고 확인해야 호출한다', (tester) async {
      final fake = await openDetail(tester, detail(rec(1, '김서연')));
      await tester.tap(button('불합격 처리'));
      await tester.pumpAndSettle();
      expect(find.text('김서연님을 불합격 처리할까요?'), findsOneWidget);
      expect(find.textContaining('언제든 취소할 수 있어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('불합격 처리하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['reject']);
    });

    testWidgets('불합격 취소도 확인 시트를 거친다', (tester) async {
      final fake = await openDetail(
        tester,
        detail(rec(9, '임수아', status: ApplicationStatus.rejected)),
      );
      await tester.tap(button('불합격 취소'));
      await tester.pumpAndSettle();
      expect(find.text('임수아님의 불합격을 취소할까요?'), findsOneWidget);
      expect(find.textContaining('처리 대기로 돌아와요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('불합격 취소하기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['cancelReject']);
    });

    testWidgets('탈퇴한 지원자의 지원서(409 APPLICATION_ANONYMIZED)는 그렇게 안내한다', (
      tester,
    ) async {
      await openDetail(
        tester,
        detail(rec(1, '탈퇴한 지원자')),
        onAction: (_) => ApplicationActionResult.anonymized,
      );
      await tester.tap(button('합격 처리'));
      await tester.pumpAndSettle();
      await tester.tap(button('합격 처리하기'));
      await tester.pumpAndSettle();
      expect(find.text('탈퇴한 지원자의 지원서는 합격 처리할 수 없어요.'), findsOneWidget);
      expect(find.textContaining('이미 부원'), findsNothing);
      expect(find.textContaining('APPLICATION_ANONYMIZED'), findsNothing);
    });

    testWidgets('서버가 409로 막으면 이미 부원이라고 안내한다', (tester) async {
      await openDetail(
        tester,
        detail(rec(1, '김서연')),
        onAction: (_) => ApplicationActionResult.alreadyMember,
      );
      await tester.tap(button('합격 처리'));
      await tester.pumpAndSettle();
      await tester.tap(button('합격 처리하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('이미 부원이라 합격시킬 수 없어요.'), findsOneWidget);
    });

    testWidgets('실패는 서버를 다시 확인했는지 못했는지 구분해 안내한다', (tester) async {
      await openDetail(
        tester,
        detail(rec(1, '김서연')),
        onAction: (_) => ApplicationActionResult.failedUnverified,
      );
      await tester.tap(button('불합격 처리'));
      await tester.pumpAndSettle();
      await tester.tap(button('불합격 처리하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('불합격 처리하지 못했어요.'), findsOneWidget);
      expect(find.textContaining('상태를 확인하지 못했어요'), findsOneWidget);
    });
  });

  group('상세: 메모와 나가기 보호', () {
    testWidgets('메모 추가는 쓴 글이 있을 때만 되고 성공하면 입력이 비워진다', (tester) async {
      final fake = await openDetail(
        tester,
        detail(rec(1, '김서연', memos: const [memo])),
      );
      expect(tester.widget<SmashButton>(button('메모 추가')).onPressed, isNull);
      expect(find.text('면접 좋았어요'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '라켓을 가져온대요');
      await tester.pump();
      expect(tester.widget<SmashButton>(button('메모 추가')).onPressed, isNotNull);
      await tester.tap(button('메모 추가'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['addMemo 라켓을 가져온대요']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('메모 삭제는 확인 시트를 거친다', (tester) async {
      final fake = await openDetail(
        tester,
        detail(rec(1, '김서연', memos: const [memo])),
      );
      await tester.tap(find.bySemanticsLabel('김하늘님이 쓴 메모 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('메모를 지울까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(button('메모 지우기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['deleteMemo 5']);
    });

    testWidgets('메모를 쓰는 중에 나가면 확인을 받고, 계속 쓰기와 나가기가 된다', (tester) async {
      await openDetail(tester, detail(rec(1, '김서연')), viaPush: true);
      await tester.enterText(find.byType(TextField), '쓰던 메모');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      expect(find.text('쓰던 메모가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationReviewPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(ApplicationReviewPage), findsNothing);
    });

    testWidgets('쓴 글이 없으면 확인 없이 나간다', (tester) async {
      await openDetail(tester, detail(rec(1, '김서연')), viaPush: true);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(ApplicationReviewPage), findsNothing);
    });

    testWidgets('메모를 저장한 뒤에는 확인 없이 나간다', (tester) async {
      await openDetail(tester, detail(rec(1, '김서연')), viaPush: true);
      await tester.enterText(find.byType(TextField), '저장할 메모');
      await tester.pump();
      await tester.tap(button('메모 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(ApplicationReviewPage), findsNothing);
    });
  });

  group('상세: 오류 상태', () {
    testWidgets('불러오기 실패는 다시 시도로 서버를 다시 부른다', (tester) async {
      final fake = await openDetail(
        tester,
        const ApplicationDetailState(phase: DetailPhase.failed),
      );
      expect(find.text('지원서를 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['load']);
    });

    testWidgets('404는 지원서를 찾을 수 없다고 안내한다', (tester) async {
      await openDetail(
        tester,
        const ApplicationDetailState(phase: DetailPhase.gone),
      );
      expect(find.text('지원서를 찾을 수 없어요'), findsOneWidget);
    });
  });

  group('지원 접수 상태 네 가지', () {
    ApplicationsState withForm({
      required bool open,
      FormAvailability? availability,
      FormPeriod? period,
    }) => ApplicationsState(
      phase: ListPhase.ready,
      items: items(),
      formOpen: open,
      formAvailability: availability,
      formPeriod: period,
      formStatus: FormStatus.ready,
    );

    final period = FormPeriod(
      start: DateTime(2026, 12, 20),
      end: DateTime(2026, 12, 26),
    );

    testWidgets('OPEN: 접수 중, 토글 켜짐', (tester) async {
      await openList(
        tester,
        withForm(open: true, availability: FormAvailability.open),
      );
      expect(find.text('접수 중'), findsOneWidget);
      expect(find.text('지금 지원서를 받고 있어요.'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('INACTIVE: 접수 꺼짐, 토글 꺼짐, 기간은 사실만 보인다', (tester) async {
      await openList(
        tester,
        withForm(
          open: false,
          availability: FormAvailability.inactive,
          period: period,
        ),
      );
      expect(find.text('접수 꺼짐'), findsOneWidget);
      expect(find.text('지금은 접수를 꺼 뒀어요.'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('접수 기간 12/20(일) 시작 ~ 12/25(금) 끝까지'), findsOneWidget);
    });

    testWidgets('INACTIVE에 기간이 없으면 기간 줄이 없다', (tester) async {
      await openList(
        tester,
        withForm(open: false, availability: FormAvailability.inactive),
      );
      expect(find.textContaining('접수 기간 '), findsNothing);
    });

    testWidgets('NOT_STARTED: 접수 예정과 시작 시각, 토글 켜짐', (tester) async {
      await openList(
        tester,
        withForm(
          open: true,
          availability: FormAvailability.notStarted,
          period: period,
        ),
      );
      expect(find.text('접수 예정 · 12/20 00:00부터'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsWidgets);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('ENDED: 접수 종료, isActive가 true여도 토글은 꺼진 모양', (tester) async {
      await openList(
        tester,
        withForm(
          open: true,
          availability: FormAvailability.ended,
          period: period,
        ),
      );
      expect(find.text('접수 종료'), findsOneWidget);
      expect(find.text('접수 기간이 끝났어요.'), findsOneWidget);
      expect(find.byIcon(Icons.event_busy_outlined), findsWidgets);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('availability를 모르면(이전 서버) isActive로 보인다', (tester) async {
      await openList(tester, withForm(open: true));
      expect(find.text('접수 중'), findsOneWidget);
    });

    testWidgets('availability를 모르고 꺼져 있으면 접수 꺼짐', (tester) async {
      await openList(tester, withForm(open: false));
      expect(find.text('접수 꺼짐'), findsOneWidget);
    });

    testWidgets('옛 "기간 때문에 받지 않음" 문구는 없다', (tester) async {
      await openList(
        tester,
        withForm(open: true, availability: FormAvailability.ended),
      );
      expect(find.textContaining('기간 때문에'), findsNothing);
    });
  });

  group('지원 접수 스위치 흐름 (지원서 양식 관리와 같은 흐름)', () {
    final period = FormPeriod(
      start: DateTime(2026, 12, 1, 9),
      end: DateTime(2026, 12, 10),
    );

    ApplicationsState with_({
      required bool open,
      required FormAvailability availability,
      FormPeriod? p,
      DateTime? today,
    }) => ApplicationsState(
      phase: ListPhase.ready,
      items: items(),
      formOpen: open,
      formAvailability: availability,
      formPeriod: p,
      formServerToday: today,
      formStatus: FormStatus.ready,
    );

    testWidgets('OPEN에서 끄기: 기간이 있으면 기간 안내 한 줄', (tester) async {
      await openList(
        tester,
        with_(open: true, availability: FormAvailability.open, p: period),
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('접수를 멈출까요?'), findsOneWidget);
      expect(find.text('다시 켜기 전까지는 접수 기간이 되어도 받지 않아요.'), findsOneWidget);
    });

    testWidgets('NOT_STARTED에서 끄기: 접수 예정을 끌까요?', (tester) async {
      final fake = await openList(
        tester,
        with_(
          open: true,
          availability: FormAvailability.notStarted,
          p: FormPeriod(
            start: DateTime(2026, 12, 20),
            end: DateTime(2026, 12, 26),
          ),
        ),
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('접수 예정을 끌까요?'), findsOneWidget);
      await tester.tap(button('접수 예정 끄기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['form false']);
    });

    testWidgets('INACTIVE에서 켰더니 ENDED이면 곧바로 언제까지 더 받을까요? 시트, 취소하면 그대로', (
      tester,
    ) async {
      final fake = await openList(
        tester,
        with_(
          open: false,
          availability: FormAvailability.inactive,
          p: period,
          today: DateTime(2026, 12, 16),
        ),
        availabilityAfterToggle: FormAvailability.ended,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('지원을 다시 받을까요?'), findsOneWidget);
      await tester.tap(button('지원 받기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['form true']);
      expect(inSheet(find.text('언제까지 더 받을까요?')), findsOneWidget);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['form true']);
      expect(find.text('접수 종료'), findsOneWidget);
    });

    testWidgets('ENDED에서 누르면 확인 없이 시트가 열리고 접수 켜기는 기간 저장과 함께 간다', (
      tester,
    ) async {
      final fake = await openList(
        tester,
        with_(
          open: true,
          availability: FormAvailability.ended,
          p: period,
          today: DateTime(2026, 12, 16),
        ),
        availabilityAfterToggle: FormAvailability.open,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('지원을 다시 받을까요?'), findsNothing);
      expect(inSheet(find.text('12/23(수) 끝까지')), findsOneWidget);
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-01T09:00:00.000 2026-12-24T00:00:00.000 true',
      ]);
      expect(find.text('기간을 저장하고 접수를 켰어요.'), findsOneWidget);
      expect(find.text('접수 중'), findsOneWidget);
    });

    testWidgets('다시 열기 시트에서 시각 직접 정하기를 켜면 그 시각을 그대로 보낸다 (요일 표시)', (
      tester,
    ) async {
      final fake = await openList(
        tester,
        with_(
          open: true,
          availability: FormAvailability.ended,
          p: period,
          today: DateTime(2026, 12, 16),
        ),
        availabilityAfterToggle: FormAvailability.open,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/23(수) 끝까지')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(SmashSwitchRow, '시각 직접 정하기'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/23(수) 18:00까지')), findsOneWidget);
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-01T09:00:00.000 2026-12-23T18:00:00.000 true',
      ]);
    });

    testWidgets('저장이 실패하면 시트에 이유를 알린다', (tester) async {
      await openList(
        tester,
        with_(
          open: true,
          availability: FormAvailability.ended,
          p: period,
          today: DateTime(2026, 12, 16),
        ),
        saveResult: FormToggleResult.failedRechecked,
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('기간을 저장하지 못했어요.')), findsOneWidget);
    });
  });

  group('iOS에서 첫 글자를 써도 키보드가 내려가지 않는다', () {
    testWidgets('지원서 상세: 메모 입력창', (tester) async {
      await asIOS(() async {
        await openDetail(tester, detail(rec(1, '김서연')));
        await expectTypingKeepsInput(tester, find.byType(TextField), '라켓 지참');
      });
    });
  });
}
