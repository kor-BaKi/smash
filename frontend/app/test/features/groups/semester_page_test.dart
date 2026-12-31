import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/fake_semester.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/semester_admin/semester_admin_page.dart';
import 'package:app/features/semester_admin/semester_admin_remote.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/groups/semester_confirm_bar.dart';
import 'package:app/features/groups/semester_models.dart';
import 'package:app/features/groups/semester_page.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

const _onlyUnassigned = AssignmentPreview(
  previewToken: 'token-2',
  basedOnMemberIds: [16, 17],
  assignments: [],
  unassigned: [
    PreviewUnassigned(userId: 16, name: '이도윤', reason: 'NO_AVAILABILITY'),
    PreviewUnassigned(userId: 17, name: '최하린', reason: 'NO_AVAILABILITY'),
  ],
  distribution: [
    PreviewDistribution(groupId: 1, label: '월 1-3시', count: 2),
    PreviewDistribution(groupId: 2, label: '화 3-5시', count: 0),
    PreviewDistribution(groupId: 3, label: '수 1-3시', count: 0),
  ],
);

/// 새 학기 조 편성: 세 단계, 초기화 시트(입력 확인, 요약 0, 오류), 미리보기(바꾸기, 분포, 못 한 부원), 확정(체크, payload, 오류 문구), 완료와 직접 정하기
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadAppFonts();
  });

  const groups = [
    MemberGroup(id: 1, label: '월 1-3시'),
    MemberGroup(id: 2, label: '화 3-5시'),
    MemberGroup(id: 3, label: '수 1-3시'),
  ];

  MemberSummary m(int id, String name, {int? group}) => MemberSummary(
    id: id,
    name: name,
    studentNo: '2026$id',
    status: 'ACTIVE',
    isAdmin: false,
    groupId: group,
  );

  MembersState membersState({List<MemberGroup> g = groups}) => MembersState(
    phase: MembersPhase.ready,
    groups: g,
    members: [m(1, '기존1', group: 1), m(2, '기존2', group: 1), m(16, '이도윤')],
  );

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

  late FakeSemesterRemote remote;
  late FakeMembersNotifier members;

  Future<void> open(
    WidgetTester tester, {
    FakeSemesterRemote? r,
    MembersState? state,
    bool viaPush = false,
    double height = 3200,
    double bottomInset = 0,
    double textScale = 1.0,
    bool settle = true,
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    remote = r ?? FakeSemesterRemote(previewValue: samplePreview());
    members = FakeMembersNotifier(initial: state ?? membersState());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith((x) => members),
          semesterRemoteProvider.overrideWithValue(remote),
          semesterAdminRemoteProvider.overrideWithValue(
            FakeSemesterAdminRemote(),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(bottom: bottomInset),
              viewPadding: EdgeInsets.only(bottom: bottomInset),
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: viaPush
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const SemesterPage()),
                      ),
                      child: const Text('열기'),
                    ),
                  ),
                )
              : const SemesterPage(),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    if (viaPush) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }
    members.calls.clear();
  }

  Finder changeIcon(String name) => find.byWidgetPredicate(
    (w) => w is SmashIconButton && w.semanticLabel == '$name님의 조 바꾸기',
  );

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder manualFirst() => find.widgetWithText(SmashButton, '조 정하기').first;

  /// 토스트(검정 알림)에 보이는 글자
  Finder toast(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  /// 화면 안 안내(SmashInlineNotice) 글자
  Finder notice(String text) => find.descendant(
    of: find.byType(SmashInlineNotice),
    matching: find.text(text),
  );
  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  Future<void> makePreview(WidgetTester tester) async {
    // 맨 위 제출 현황 카드와 두 단계가 있어서 작은 화면에서는 단추가 아래에 있다
    await tester.scrollUntilVisible(
      button('미리보기 만들기'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(button('미리보기 만들기'));
    await tester.pumpAndSettle();
    await tester.tap(button('미리보기 만들기'));
    await tester.pumpAndSettle();
  }

  testWidgets('이름을 검색하려고 키보드가 올라와도 스크롤 위치와 입력하던 칸이 그대로이다', (tester) async {
    await open(tester, height: 844);
    await makePreview(tester);
    final field = find.byType(TextField);
    await tester.scrollUntilVisible(
      field,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final offset = page.position.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(field);
    await tester.pump();
    final input = tester.state<EditableTextState>(find.byType(EditableText));
    for (final keyboard in [300.0, 0.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      expect(
        tester.state(find.byType(Scrollable).first),
        same(page),
        reason: '키보드 $keyboard',
      );
      expect(tester.state(find.byType(EditableText)), same(input));
      expect(input.widget.focusNode.hasFocus, isTrue);
    }
    // 칸이 보이게 조금 움직일 수는 있어도 맨 위로 돌아가지는 않는다
    expect(page.position.pixels, closeTo(offset, 150));
    tester.testTextInput.enterText('없는이름');
    await tester.pumpAndSettle();
    expect(find.text('찾는 부원이 없어요'), findsOneWidget);
  });

  Future<void> openReset(WidgetTester tester) async {
    await tester.tap(button('새 학기 시작하기'));
    await tester.pumpAndSettle();
  }

  group('세 단계', () {
    testWidgets('1 지난 학기 정리, 2 가능 요일 받기, 3 자동 배정이 순서대로 있고 가능 요일 숫자는 없다', (
      tester,
    ) async {
      await open(tester);
      double top(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(top('1. 지난 학기 정리'), lessThan(top('2. 가능 요일 받기')));
      expect(top('2. 가능 요일 받기'), lessThan(top('3. 자동 배정')));
      expect(find.textContaining('아직 내지 않은 부원은 자동 배정에서 제외돼요'), findsOneWidget);
      expect(find.textContaining('부원은 앱 홈의 안내 카드에서 낼 수 있어요'), findsOneWidget);
      expect(find.text('가능 요일 제출 현황'), findsOneWidget, reason: '맨 위 카드');
      expect(find.text('아직 저장되지 않아요. 확정해야 저장돼요.'), findsOneWidget);
    });

    testWidgets('조가 하나도 없으면 "조를 먼저 만들어 주세요"와 조 관리로 가는 단추가 있고 미리보기 단추는 없다', (
      tester,
    ) async {
      await open(tester, state: membersState(g: const []));
      expect(find.text('조를 먼저 만들어 주세요'), findsOneWidget);
      expect(button('미리보기 만들기'), findsNothing);
      await tester.tap(button('조 관리 열기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupsPage), findsOneWidget);
    });
  });

  group('새 학기 시작하기 시트', () {
    testWidgets('열면 서버 영향 요약을 불러와 지워지는 것과 남는 것을 보인다', (tester) async {
      await open(tester);
      await openReset(tester);
      expect(remote.calls, ['summary']);
      expect(find.text('조가 풀리는 부원 120명'), findsOneWidget);
      expect(find.text('부원이 낸 가능 요일 300건'), findsOneWidget);
      expect(find.text('조장 8명 · 부조장 6명 자리'), findsOneWidget);
      expect(find.text('조(요일과 시간대), 활동과 참석 기록'), findsOneWidget);
      expect(find.text('회비 (회비는 회비 관리에서 따로 초기화해요)'), findsOneWidget);
      expect(
        find.textContaining('되돌릴 수 없어요. 지난 기간 출석 현황의 조별 부원 목록도 비게 돼요.'),
        findsOneWidget,
      );
    });

    testWidgets('"초기화"를 정확히 입력해야 실행 단추가 켜진다 (체크박스는 없다)', (tester) async {
      await open(tester);
      await openReset(tester);
      expect(find.byType(Checkbox), findsNothing);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기화됨');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNotNull,
      );
      expect(remote.calls, ['summary'], reason: '입력만으로는 실행하지 않는다');
    });

    testWidgets('요약이 모두 0이면 "초기화할 내용이 없어요"이고 입력칸도 실행도 없다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          summaryValue: const ResetSummary(
            releasedMemberCount: 0,
            availabilityCount: 0,
            leaderCount: 0,
            viceLeaderCount: 0,
          ),
        ),
      );
      await openReset(tester);
      expect(find.text('초기화할 내용이 없어요.'), findsOneWidget);
      expect(inSheet(find.byType(TextField)), findsNothing);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
    });

    testWidgets('요약을 못 불러오면 실행할 수 없고 "다시 시도"가 있다', (tester) async {
      await open(tester, r: FakeSemesterRemote(summaryError: network));
      await openReset(tester);
      expect(find.text('영향을 불러오지 못했어요.'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(inSheet(button('초기화하기'))).onPressed,
        isNull,
      );
      remote.summaryError = null;
      await tester.tap(inSheet(button('다시 시도')));
      await tester.pumpAndSettle();
      expect(find.text('조가 풀리는 부원 120명'), findsOneWidget);
    });

    testWidgets('실행하면 reset을 한 번 부르고, 서버가 준 건수를 결과 카드에 그대로 보이고, 조를 다시 받는다', (
      tester,
    ) async {
      await open(tester);
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['summary', 'reset']);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('방금 정리했어요'), findsOneWidget);
      expect(find.textContaining('조가 풀린 부원 120명'), findsOneWidget);
      expect(find.textContaining('지운 가능 요일 300건'), findsOneWidget);
      expect(find.textContaining('비운 조장 자리 8개'), findsOneWidget);
      expect(find.textContaining('비운 부조장 자리 6개'), findsOneWidget);
      expect(find.text('지난 학기를 정리했어요.'), findsOneWidget);
      expect(members.calls, contains('refresh'));
    });

    testWidgets('서버가 오류로 거절하면 "초기화하지 못했어요"를 시트 안에 보이고, 영향을 다시 받는다', (
      tester,
    ) async {
      await open(tester, r: FakeSemesterRemote(resetError: http(500, 'X')));
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('초기화하지 못했어요.')), findsOneWidget);
      expect(
        toast('초기화하지 못했어요. 잠시 후 다시 시도해 주세요.'),
        findsOneWidget,
        reason: '화면 안 문구와 함께 토스트로도 보인다',
      );
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(remote.calls, ['summary', 'reset', 'summary']);
      expect(members.calls, contains('refresh'));
    });

    testWidgets('결과를 알 수 없는 네트워크 오류면 "결과를 확인하지 못했어요"를 보이고 조와 영향을 다시 받는다', (
      tester,
    ) async {
      await open(tester, r: FakeSemesterRemote(resetError: network));
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(
        inSheet(find.text('결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.')),
        findsOneWidget,
      );
      expect(toast('결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.'), findsOneWidget);
      expect(remote.calls.last, 'summary');
      expect(members.calls, contains('refresh'));
      expect(find.text('방금 정리했어요'), findsNothing);
    });

    testWidgets('쓰다가 취소하면 나갈까요 확인이 뜬다', (tester) async {
      await open(tester);
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초');
      await tester.pump();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
    });
  });

  group('미리보기', () {
    testWidgets('만들기 전에는 서버를 부르지 않는다. 만들면 요약, 조별 인원, 부원별 배정이 보인다', (
      tester,
    ) async {
      await open(tester);
      expect(remote.calls, isEmpty);
      await makePreview(tester);
      expect(remote.calls, ['preview']);
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(find.text('조별 인원'), findsOneWidget);
      expect(find.text('가장 적은 조 3명 · 가장 많은 조 3명'), findsOneWidget);
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('5명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('배정 못 함: 이름과 사유(알려진 사유와 모르는 사유), 조 정하기는 확정할 때 저장된다는 안내', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await tester.scrollUntilVisible(
        find.text('배정 못 한 부원 2명'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('가능 요일을 내지 않았어요'), findsOneWidget);
      expect(find.text('자동 배정을 할 수 없어요'), findsOneWidget);
      expect(find.textContaining('조 정하기는 확정할 때 저장돼요.'), findsOneWidget);
      expect(
        find.widgetWithText(SmashButton, '조 정하기'),
        findsNWidgets(2),
        reason: '확정 전에도 배정 못 한 부원의 조를 정할 수 있다',
      );
    });

    testWidgets('조 바꾸기: 그 부원이 가능한 조만 현재 인원과 함께 보이고, 고르면 분포와 "바꿨어요"가 갱신된다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('월 1-3시')), findsOneWidget);
      expect(inSheet(find.text('화 3-5시')), findsOneWidget);
      expect(inSheet(find.text('수 1-3시')), findsOneWidget);
      expect(inSheet(find.textContaining('이 조예요')), findsOneWidget);
      expect(inSheet(find.textContaining('3명')), findsWidgets);
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      expect(find.text('바꿨어요'), findsOneWidget);
      expect(find.text('내가 바꾼 조 1명'), findsOneWidget);
      expect(find.text('가장 적은 조 2명 · 가장 많은 조 4명'), findsOneWidget);
    });

    testWidgets('가능한 조가 하나뿐인 부원은 바꿀 수 없다고 안내한다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('박지후'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('고를 수 있는 조가 하나뿐이라 바꿀 수 없어요.')), findsOneWidget);
    });

    testWidgets('이름 검색과 조 칩 필터로 거른다 (결과가 없으면 안내)', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.enterText(find.widgetWithText(TextField, ''), '서연');
      await tester.pump();
      expect(find.text('김서연'), findsOneWidget);
      expect(find.text('강하준'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, '서연'), '없는이름');
      await tester.pump();
      expect(find.text('찾는 부원이 없어요'), findsOneWidget);
      await tester.tap(button('검색과 필터 지우기'));
      await tester.pump();
      expect(find.text('강하준'), findsOneWidget);
    });

    testWidgets('대상이 0명이면 "자동 배정할 부원이 없어요"이고 확정 단추가 없다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          previewValue: const AssignmentPreview(
            previewToken: 't',
            basedOnMemberIds: [],
            assignments: [],
            unassigned: [],
            distribution: [
              PreviewDistribution(groupId: 1, label: '월 1-3시', count: 3),
            ],
          ),
        ),
      );
      await makePreview(tester);
      expect(find.text('자동 배정할 부원이 없어요'), findsOneWidget);
      expect(find.textContaining('배정 확정하기'), findsNothing);
    });

    testWidgets('미리보기를 못 만들면 실패와 "다시 시도"가 있다', (tester) async {
      await open(tester, r: FakeSemesterRemote(previewError: http(500, 'X')));
      await makePreview(tester);
      expect(
        find.descendant(
          of: find.byType(SmashStateMessage),
          matching: find.text('미리보기를 만들지 못했어요.'),
        ),
        findsOneWidget,
      );
      expect(toast('미리보기를 만들지 못했어요.'), findsOneWidget);
      remote.previewError = null;
      remote.previewValue = samplePreview();
      await tester.tap(button('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
    });

    testWidgets('"미리보기 다시 만들기"는 항상 있다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.ensureVisible(button('미리보기 다시 만들기'));
      await tester.tap(button('미리보기 다시 만들기'));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview', 'preview']);
    });
  });

  group('확정', () {
    Future<void> openConfirm(WidgetTester tester) async {
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
    }

    testWidgets('확인 시트: 체크하기 전에는 확정 단추가 꺼져 있고, 돌아가기는 호출하지 않는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await openConfirm(tester);
      expect(find.text('5명의 조를 확정할까요?'), findsOneWidget);
      expect(find.textContaining('확정한 뒤에는 한꺼번에 되돌릴 수 없고'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(inSheet(button('5명 배정 확정하기'))).onPressed,
        isNull,
      );
      await tester.tap(inSheet(button('돌아가기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview']);
    });

    testWidgets('체크하고 확정하면 바꾼 조를 반영한 배정을 한 번 보내고 완료 화면이 된다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      await openConfirm(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      expect(remote.calls, ['preview', 'confirm']);
      expect(
        {for (final p in remote.lastPayload!) p.userId: p.groupId}[11],
        1,
        reason: '바꾼 조',
      );
      expect(remote.lastPayload!.length, 5);
      expect(remote.lastToken, 'token-1');
      expect(find.text('5명의 조가 정해졌어요.'), findsWidgets);
      expect(button('조 관리 열기'), findsOneWidget);
      expect(button('다시 미리보기'), findsOneWidget);
      expect(find.textContaining('배정 확정하기'), findsNothing);
      expect(members.calls, contains('refresh'));
    });

    for (final (error, text) in [
      (http(409, 'ASSIGNMENT_CONFLICT'), '미리보기를 만든 뒤 부원 상태가 바뀌었어요.'),
      (http(400, 'INVALID_REQUEST'), '배정 내용이 맞지 않아요.'),
      (http(404, 'RESOURCE_NOT_FOUND'), '부원이나 조를 찾을 수 없어요.'),
    ]) {
      testWidgets('오류: "$text"를 보이고 미리보기 다시 만들기 단추가 있다. 부원과 조를 다시 받는다', (
        tester,
      ) async {
        await open(
          tester,
          r: FakeSemesterRemote(
            previewValue: samplePreview(),
            confirmError: error,
          ),
        );
        await makePreview(tester);
        await openConfirm(tester);
        await tester.tap(inSheet(find.byType(Checkbox)));
        await tester.pump();
        await tester.tap(inSheet(button('5명 배정 확정하기')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          notice(text),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(notice(text), findsOneWidget);
        expect(toast(text), findsOneWidget, reason: '화면 안 문구와 함께 토스트로도 보인다');
        expect(
          find.textContaining('다시 만들어 주세요'),
          findsNothing,
          reason: '단추가 이미 있어서 문구에는 넣지 않는다',
        );
        expect(members.calls, contains('refresh'));
        remote.calls.clear();
        await tester.tap(find.text('미리보기 다시 만들기').first);
        await tester.pumpAndSettle();
        expect(remote.calls, ['preview']);
      });
    }

    testWidgets('결과를 알 수 없는 네트워크 오류: "결과를 확인하지 못했어요"', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          previewValue: samplePreview(),
          confirmError: network,
        ),
      );
      await makePreview(tester);
      await openConfirm(tester);
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        notice('결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(notice('결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.'), findsOneWidget);
      expect(toast('결과를 확인하지 못했어요. 새로고침해서 조 배정을 확인해 주세요.'), findsOneWidget);
    });
  });

  group('완료와 직접 정하기', () {
    Future<void> confirmAll(WidgetTester tester) async {
      await makePreview(tester);
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
    }

    testWidgets('배정 못 한 부원이 남으면 같은 화면에 목록과 "조 정하기"가 있다', (tester) async {
      await open(tester);
      await confirmAll(tester);
      expect(find.text('조가 없는 부원 2명'), findsOneWidget);
      expect(find.text('이도윤'), findsOneWidget);
      expect(find.widgetWithText(SmashButton, '조 정하기'), findsNWidgets(2));
    });

    testWidgets('조 정하기: 모든 조와 현재 인원이 보이고, 고르면 즉시 저장하고 목록에서 빠진다', (
      tester,
    ) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
      await tester.pumpAndSettle();
      expect(inSheet(find.text('월 1-3시')), findsOneWidget);
      expect(inSheet(find.text('2명')), findsOneWidget, reason: '부원 목록 기준 인원');
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      expect(remote.calls.last, 'assignMember 16 3');
      expect(find.text('조가 없는 부원 1명'), findsOneWidget);
      expect(find.text('이도윤님의 조를 정했어요.'), findsOneWidget);
    });

    testWidgets('활동 중이 아닌 부원은 "활동 중인 부원만 조에 넣을 수 있어요."로 안내하고 목록에 남는다', (
      tester,
    ) async {
      await open(tester);
      await confirmAll(tester);
      remote.assignError = http(409, 'MEMBER_NOT_ACTIVE');
      await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      expect(toast('활동 중인 부원만 조에 넣을 수 있어요.'), findsOneWidget);
      expect(
        notice('활동 중인 부원만 조에 넣을 수 있어요.'),
        findsOneWidget,
        reason: '화면 안 문구',
      );
      expect(find.text('조가 없는 부원 2명'), findsOneWidget);
    });

    testWidgets('"다시 미리보기"로 완료 화면에서 나올 수 있다 (옛 화면처럼 갇히지 않는다)', (tester) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(button('다시 미리보기'));
      await tester.pumpAndSettle();
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(find.text('5명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('"조 관리 열기"로 조 관리로 간다', (tester) async {
      await open(tester);
      await confirmAll(tester);
      await tester.tap(button('조 관리 열기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupsPage), findsOneWidget);
    });
  });

  group('나가기 보호', () {
    testWidgets('조를 바꾼 미리보기가 있으면 나가기 전에 확인한다 ("나가면 미리보기가 사라져요.")', (
      tester,
    ) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await tester.tap(changeIcon('김서연'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나가면 미리보기가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsOneWidget);
    });

    testWidgets('바꾼 것이 없으면 확인 없이 나간다', (tester) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsNothing);
      expect(find.text('나가면 미리보기가 사라져요.'), findsNothing);
    });
  });

  group('하단 확정 바: 떠 있는 바', () {
    Future<void> makeLong(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        button('미리보기 만들기'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(button('미리보기 만들기'));
      await tester.pumpAndSettle();
      await tester.tap(button('미리보기 만들기'));
      await tester.pumpAndSettle();
    }

    for (final inset in [0.0, 34.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('아래 안전 영역 $inset, 글자 $scale배: 바가 안전 영역 위에 떠 있고 단추는 온전하다', (
          tester,
        ) async {
          await open(tester, height: 844, bottomInset: inset, textScale: scale);
          await makeLong(tester);
          final bar = find.byKey(SemesterConfirmBar.barKey);
          expect(bar, findsOneWidget);
          expect(
            find.byType(SmashBottomBar),
            findsNothing,
            reason: '이 페이지는 공용 하단 막대를 쓰지 않는다',
          );
          final confirm = find.widgetWithText(SmashButton, '5명 배정 확정하기');
          expect(find.descendant(of: bar, matching: confirm), findsOneWidget);
          final barRect = tester.getRect(bar);
          final gap = inset > SemesterConfirmBar.minBottomGap
              ? inset
              : SemesterConfirmBar.minBottomGap;
          expect(
            barRect.bottom,
            closeTo(844 - gap, 0.5),
            reason: '안전 영역(최소 12) 위에 뜬다 (화면 맨 아래에 붙지 않는다)',
          );
          expect(barRect.left, closeTo(16, 0.5), reason: '좌우 여백');
          expect(barRect.right, closeTo(390 - 16, 0.5));
          final rect = tester.getRect(confirm);
          expect(rect.height, greaterThanOrEqualTo(43.5));
          expect(rect.left, greaterThanOrEqualTo(barRect.left));
          expect(rect.right, lessThanOrEqualTo(barRect.right));
          expect(find.byKey(SemesterConfirmBar.shadowKey), findsOneWidget);
        });
      }
    }

    testWidgets('목록 맨 아래 항목이 바 위로 스크롤되어 온전히 보인다', (tester) async {
      await open(tester, height: 600, bottomInset: 34);
      await makePreview(tester);
      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      final lastPanel = find.text('배정 못 한 부원 2명');
      expect(lastPanel, findsOneWidget);
      final lastRow = find.widgetWithText(SmashButton, '조 정하기').last;
      final bar = tester.getRect(find.byKey(SemesterConfirmBar.barKey));
      expect(
        tester.getRect(lastRow).bottom,
        lessThanOrEqualTo(bar.top + 0.5),
        reason: '마지막 항목은 바에 가려지지 않는다',
      );
    });

    testWidgets('검색창에 입력해 키보드가 올라오면 바를 숨기고, 내려가면 다시 보인다', (tester) async {
      await open(tester, height: 700);
      await makePreview(tester);
      expect(find.byKey(SemesterConfirmBar.barKey), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byKey(SemesterConfirmBar.barKey), findsNothing);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byKey(SemesterConfirmBar.barKey), findsOneWidget);
    });

    testWidgets('확정 중에는 단추가 처리 중이고 눌러도 다시 보내지 않는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      final c = tester.widget<SmashButton>(
        find.widgetWithText(SmashButton, '5명 배정 확정하기'),
      );
      expect(c.isLoading, isFalse);
      expect(c.onPressed, isNotNull);
    });
  });

  group('확정 전 직접 정하기 (확정 뒤에 저장)', () {
    Finder manualButtons() => find.widgetWithText(SmashButton, '조 정하기');

    Future<void> openManual(WidgetTester tester) async {
      await tester.tap(manualButtons().first);
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String group) async {
      await openManual(tester);
      await tester.tap(inSheet(find.text(group)));
      await tester.pumpAndSettle();
    }

    Future<void> confirmAll(WidgetTester tester, String label) async {
      await tester.tap(button(label));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button(label)));
      await tester.pumpAndSettle();
    }

    testWidgets('시트: 모든 조와 인원(배정 예정 포함)과 "확정할 때 저장돼요." 안내', (tester) async {
      await open(tester);
      await makePreview(tester);
      await openManual(tester);
      expect(find.text('이도윤님의 조 정하기'), findsOneWidget);
      expect(inSheet(find.text('확정할 때 저장돼요.')), findsOneWidget);
      expect(inSheet(find.textContaining('바로 저장')), findsNothing);
      expect(inSheet(find.text('3명')), findsNWidgets(3));
      expect(inSheet(find.textContaining('지금')), findsNothing);
      expect(inSheet(find.text('정한 조 취소')), findsNothing, reason: '아직 정하지 않았다');
    });

    testWidgets('고르면 서버를 부르지 않고 직접 정함 영역, 요약, 분포, 확정 단추 숫자에 반영한다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      remote.calls.clear();
      await pick(tester, '수 1-3시');
      expect(remote.calls, isEmpty, reason: '저장은 확정할 때');
      expect(find.text('대상 7명 · 배정 5명 · 직접 정함 1명 · 배정 못 함 1명'), findsOneWidget);
      expect(find.bySemanticsLabel('수 1-3시, 4명'), findsOneWidget);
      expect(find.text('6명 배정 확정하기'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('직접 정한 부원 1명'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('확정할 때 저장돼요. 정한 조는 바꾸거나 취소할 수 있어요.'), findsOneWidget);
      expect(find.text('배정 못 한 부원 1명'), findsOneWidget);
    });

    testWidgets('이미 정한 부원: 시트에 지금 조 표시와 "정한 조 취소", 취소하면 배정 못 함으로 돌아간다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      await tester.scrollUntilVisible(
        button('조 바꾸기'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button('조 바꾸기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('이 조예요 · 4명')), findsOneWidget);
      expect(inSheet(find.text('정한 조 취소')), findsOneWidget);
      await tester.tap(inSheet(find.text('정한 조 취소')));
      await tester.pumpAndSettle();
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(find.text('5명 배정 확정하기'), findsOneWidget);
      expect(find.textContaining('직접 정한 부원'), findsNothing);
      expect(remote.calls, ['preview']);
    });

    testWidgets('이미 정한 부원의 조를 다른 조로 바꿀 수 있다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      await tester.scrollUntilVisible(
        button('조 바꾸기'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('월 1-3시')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('월 1-3시, 4명'), findsOneWidget);
      expect(find.bySemanticsLabel('수 1-3시, 3명'), findsOneWidget);
    });

    testWidgets(
      '확정하면 확정 요청(basedOn은 모두, assignments는 자동 배정만)을 먼저 보내고 그 뒤에 PATCH한다',
      (tester) async {
        await open(tester);
        await makePreview(tester);
        await pick(tester, '수 1-3시');
        remote.calls.clear();
        await confirmAll(tester, '6명 배정 확정하기');
        expect(remote.calls, ['confirm', 'assignMember 16 3']);
        expect(remote.lastBasedOn, [11, 12, 13, 14, 15, 16, 17]);
        expect(remote.lastPayload!.map((a) => a.userId), [11, 12, 13, 14, 15]);
        expect(find.text('6명의 조가 정해졌어요.'), findsWidgets);
        expect(find.text('자동 배정 5명 · 직접 정함 1명'), findsOneWidget);
        expect(find.text('조가 없는 부원 1명'), findsOneWidget);
        expect(members.calls, contains('refresh'));
      },
    );

    testWidgets('확정이 실패하면 PATCH하지 않고 직접 정한 선택이 그대로 남는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      remote.confirmError = http(409, 'ASSIGNMENT_CONFLICT');
      remote.calls.clear();
      await confirmAll(tester, '6명 배정 확정하기');
      expect(remote.calls, ['confirm']);
      expect(toast('미리보기를 만든 뒤 부원 상태가 바뀌었어요.'), findsOneWidget);
      expect(find.text('직접 정한 부원 1명'), findsOneWidget);
      expect(find.text('6명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('확정이 다른 요청과 겹치면 정한 것이 남고, 미리보기를 다시 만들라고 하지 않는다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      remote.confirmError = http(409, 'CONCURRENT_REQUEST');
      await confirmAll(tester, '6명 배정 확정하기');
      expect(toast('다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      final notice = find.widgetWithText(
        SmashInlineNotice,
        '다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요.',
      );
      expect(notice, findsOneWidget);
      expect(
        find.descendant(of: notice, matching: find.text('미리보기 다시 만들기')),
        findsNothing,
      );
      expect(find.text('직접 정한 부원 1명'), findsOneWidget);
      expect(find.text('6명 배정 확정하기'), findsOneWidget);
    });

    testWidgets('PATCH가 일부 실패하면 완료 화면에 알리고 실패한 부원은 목록에 남으며 토스트도 보인다', (
      tester,
    ) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      remote.assignErrorByUser[16] = http(409, 'MEMBER_NOT_ACTIVE');
      await confirmAll(tester, '6명 배정 확정하기');
      expect(toast('활동 중인 부원만 조에 넣을 수 있어요.'), findsOneWidget);
      expect(find.text('1명은 저장하지 못했어요. 아래에서 조를 다시 정해 주세요.'), findsOneWidget);
      expect(find.text('5명의 조가 정해졌어요.'), findsWidgets);
      expect(find.text('조가 없는 부원 2명'), findsOneWidget);
      expect(find.text('이도윤'), findsOneWidget);
    });

    for (final (error, text) in [
      (http(404, 'RESOURCE_NOT_FOUND'), '부원이나 조를 찾을 수 없어요. 새로고침해 주세요.'),
      (http(500, 'X'), '저장하지 못했어요. 잠시 후 다시 시도해 주세요.'),
    ]) {
      testWidgets('PATCH 실패 "$text"', (tester) async {
        await open(tester);
        await makePreview(tester);
        await pick(tester, '수 1-3시');
        remote.assignErrorByUser[16] = error;
        await confirmAll(tester, '6명 배정 확정하기');
        expect(toast(text), findsOneWidget);
        expect(notice(text), findsOneWidget);
      });
    }

    testWidgets('결과를 알 수 없고 다시 받지도 못하면 "저장됐는지 확인하지 못했어요"', (tester) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      members.refreshResult = false;
      remote.assignErrorByUser[16] = network;
      await confirmAll(tester, '6명 배정 확정하기');
      expect(toast('저장됐는지 확인하지 못했어요. 새로고침해서 확인해 주세요.'), findsOneWidget);
    });

    testWidgets('결과를 알 수 없지만 다시 받아 보니 조가 생겼으면 저장된 것으로 센다', (tester) async {
      await open(
        tester,
        state: MembersState(
          phase: MembersPhase.ready,
          groups: groups,
          members: [m(1, '기존1', group: 1), m(16, '이도윤', group: 3)],
        ),
      );
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      remote.assignErrorByUser[16] = network;
      await confirmAll(tester, '6명 배정 확정하기');
      expect(find.text('6명의 조가 정해졌어요.'), findsWidgets);
      expect(find.textContaining('저장하지 못했어요'), findsNothing);
    });

    testWidgets('배정 0명이고 고른 부원이 없으면 확정 바를 숨기고 "배정할 부원이 없어요"를 보인다', (
      tester,
    ) async {
      await open(tester, r: FakeSemesterRemote(previewValue: _onlyUnassigned));
      await makePreview(tester);
      expect(find.text('배정할 부원이 없어요. 아래에서 조를 직접 정할 수 있어요.'), findsOneWidget);
      expect(find.byKey(SemesterConfirmBar.barKey), findsNothing);
    });

    testWidgets(
      '배정 0명이어도 직접 정하면 확정 바가 "1명 배정 확정하기"로 나타나고 확정하면 빈 assignments로 보낸 뒤 PATCH한다',
      (tester) async {
        await open(
          tester,
          r: FakeSemesterRemote(previewValue: _onlyUnassigned),
        );
        await makePreview(tester);
        await pick(tester, '화 3-5시');
        expect(find.text('배정할 부원이 없어요. 아래에서 조를 직접 정할 수 있어요.'), findsNothing);
        expect(
          find.text('대상 2명 · 배정 0명 · 직접 정함 1명 · 배정 못 함 1명'),
          findsOneWidget,
        );
        remote.calls.clear();
        await confirmAll(tester, '1명 배정 확정하기');
        expect(remote.calls, ['confirm', 'assignMember 16 2']);
        expect(remote.lastPayload, isEmpty);
        expect(remote.lastBasedOn, [16, 17]);
      },
    );

    testWidgets('새 미리보기를 만들면 여전히 배정 못 함인 부원의 선택만 남는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      remote.previewValue = _onlyUnassigned; // 16, 17 모두 배정 못 함
      await tester.scrollUntilVisible(
        button('미리보기 다시 만들기'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button('미리보기 다시 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('직접 정한 부원 1명'), findsOneWidget);
      remote.previewValue = const AssignmentPreview(
        previewToken: 't3',
        basedOnMemberIds: [16, 17],
        assignments: [
          PreviewAssignment(
            userId: 16,
            name: '이도윤',
            assignedGroupId: 1,
            availableGroupIds: [1],
          ),
        ],
        unassigned: [
          PreviewUnassigned(userId: 17, name: '최하린', reason: 'NO_AVAILABILITY'),
        ],
        distribution: [
          PreviewDistribution(groupId: 1, label: '월 1-3시', count: 0),
          PreviewDistribution(groupId: 2, label: '화 3-5시', count: 0),
          PreviewDistribution(groupId: 3, label: '수 1-3시', count: 0),
        ],
      );
      await tester.scrollUntilVisible(
        button('미리보기 다시 만들기'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button('미리보기 다시 만들기'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('직접 정한 부원'),
        findsNothing,
        reason: '16은 이제 자동 배정 대상이라 선택을 버린다',
      );
    });

    testWidgets('직접 정한 선택이 있으면 나갈 때 확인한다', (tester) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('나가면 미리보기가 사라져요.'), findsOneWidget);
      await tester.tap(find.text('계속 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsOneWidget);
    });

    testWidgets('선택을 취소해서 바꾼 것이 없어지면 확인 없이 나간다', (tester) async {
      await open(tester, viaPush: true);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      await tester.scrollUntilVisible(
        button('조 바꾸기'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button('조 바꾸기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('정한 조 취소')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsNothing);
    });

    testWidgets('조 편성표에도 배정 예정으로 반영된다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await pick(tester, '수 1-3시');
      await tester.tap(button('표로 보기'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('이도윤, 배정 예정'), findsOneWidget);
    });
  });

  group('확정 뒤 직접 정하기 (바로 저장)', () {
    testWidgets('완료 화면의 조 정하기는 바로 저장되고 안내도 "바로 저장돼요."이다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
      await tester.pumpAndSettle();
      expect(inSheet(find.text('바로 저장돼요.')), findsOneWidget);
      expect(inSheet(find.text('정한 조 취소')), findsNothing);
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      expect(remote.calls.last, 'assignMember 16 3');
    });
  });

  group('검색은 세 영역에 모두 걸린다', () {
    Finder label(String t) =>
        find.byWidgetPredicate((w) => w is SmashLabel && w.data == t);

    Future<void> search(WidgetTester tester, String q) async {
      await tester.enterText(find.byType(TextField).first, q);
      await tester.pumpAndSettle();
    }

    testWidgets('배정 못 한 부원 이름으로 검색하면 그 부원이 나온다 (배정 목록은 걸러진다)', (tester) async {
      await open(tester);
      await makePreview(tester);
      await search(tester, '이도윤');
      expect(label('이도윤'), findsOneWidget);
      expect(label('김서연'), findsNothing);
      expect(label('최하린'), findsNothing);
      expect(find.text('찾는 부원이 없어요'), findsNothing);
    });

    testWidgets('직접 정한 부원 이름으로도 걸러진다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(manualFirst());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.text('수 1-3시')));
      await tester.pumpAndSettle();
      await search(tester, '이도윤');
      expect(find.text('직접 정한 부원 1명'), findsOneWidget);
      expect(
        find.text('배정 못 한 부원 1명'),
        findsNothing,
        reason: '검색에 맞는 사람이 없으면 영역이 숨는다',
      );
      await search(tester, '김서연');
      expect(find.text('직접 정한 부원 1명'), findsNothing);
      expect(label('김서연'), findsOneWidget);
    });

    testWidgets('셋 다 없으면 "찾는 부원이 없어요"', (tester) async {
      await open(tester);
      await makePreview(tester);
      await search(tester, '없는이름');
      expect(find.text('찾는 부원이 없어요'), findsOneWidget);
      await tester.tap(find.text('검색과 필터 지우기'));
      await tester.pumpAndSettle();
      expect(label('김서연'), findsOneWidget);
    });

    testWidgets('조 칩은 배정 목록에만 걸리고 배정 못 한 부원 영역은 그대로 보인다', (tester) async {
      await open(tester);
      await makePreview(tester);
      await tester.tap(find.widgetWithText(SmashChip, '월 1-3시'));
      await tester.pumpAndSettle();
      expect(find.text('배정 못 한 부원 2명'), findsOneWidget);
      expect(label('이도윤'), findsOneWidget);
      expect(label('최하린'), findsOneWidget);
    });
  });

  group('조 편성표로 가기', () {
    testWidgets('미리보기 위쪽에 "표로 보기"가 있고 누르면 미리보기용 표가 열린다', (tester) async {
      await open(tester);
      await makePreview(tester);
      expect(button('표로 보기'), findsOneWidget);
      await tester.tap(button('표로 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(GroupRosterPage), findsOneWidget);
      expect(find.text('연한 배경은 배정 예정이에요. 아직 저장되지 않았어요.'), findsOneWidget);
    });

    testWidgets('미리보기 전에는 "표로 보기"가 없다', (tester) async {
      await open(tester);
      expect(button('표로 보기'), findsNothing);
    });
  });

  group('가능 요일 제출 현황 카드', () {
    testWidgets('맨 위에 "가능 요일 제출 현황", 제출 N명 · 미제출 M명, 대상 T명이 있다', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('가능 요일 제출 현황'), findsOneWidget);
      expect(find.text('제출 5명 · 미제출 2명'), findsOneWidget);
      expect(find.text('대상 7명'), findsOneWidget);
      double top(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(top('가능 요일 제출 현황'), lessThan(top('1. 지난 학기 정리')));
      expect(remote.statusCalls, ['availabilityStatus'], reason: '열 때 한 번');
    });

    testWidgets('불러오는 중에는 자리 표시만 있다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(hangStatus: true),
        settle: false,
      );
      expect(find.bySemanticsLabel('가능 요일 제출 현황을 불러오고 있어요'), findsOneWidget);
      expect(find.textContaining('미제출'), findsNothing);
    });

    testWidgets('미제출이 있으면 "미제출 부원 보기"가 있고, 눌러서 연 시트에 이름과 안내가 있다', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(button('미제출 부원 보기'));
      await tester.pumpAndSettle();
      expect(find.text('미제출 부원 2명'), findsOneWidget);
      expect(inSheet(find.text('이도윤')), findsOneWidget);
      expect(inSheet(find.text('최하린')), findsOneWidget);
      expect(
        inSheet(find.text('미제출 부원은 배정 못 함으로 남아요. 조 정하기로 직접 정할 수 있어요.')),
        findsOneWidget,
      );
      double top(String t) => tester.getTopLeft(inSheet(find.text(t))).dy;
      expect(top('이도윤'), lessThan(top('최하린')), reason: '서버가 준 순서 그대로');
    });

    testWidgets('미제출이 0명이면 단추가 없고 "모든 부원이 가능 요일을 냈어요."가 보인다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          statusValue: const AvailabilityStatus(
            targetCount: 4,
            submittedCount: 4,
            notSubmittedCount: 0,
            notSubmitted: [],
          ),
        ),
      );
      expect(find.text('제출 4명 · 미제출 0명'), findsOneWidget);
      expect(find.text('모든 부원이 가능 요일을 냈어요.'), findsOneWidget);
      expect(button('미제출 부원 보기'), findsNothing);
    });

    testWidgets('대상이 없으면 "모든 부원이 냈어요"라고 하지 않는다', (tester) async {
      await open(
        tester,
        r: FakeSemesterRemote(
          statusValue: const AvailabilityStatus(
            targetCount: 0,
            submittedCount: 0,
            notSubmittedCount: 0,
            notSubmitted: [],
          ),
        ),
      );
      expect(find.text('대상 0명'), findsOneWidget);
      expect(find.text('모든 부원이 가능 요일을 냈어요.'), findsNothing);
    });

    testWidgets('받지 못하면 작은 오류와 "다시 시도"만 보이고, 새 학기 조 편성의 나머지 기능은 그대로 쓴다', (
      tester,
    ) async {
      final r = FakeSemesterRemote(
        previewValue: samplePreview(),
        statusError: http(404, 'X'),
      );
      await open(tester, r: r);
      expect(find.text('가능 요일 제출 현황을 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      // 나머지 기능: 미리보기 만들기, 새 학기 시작하기가 그대로 된다
      await makePreview(tester);
      expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
      expect(button('새 학기 시작하기'), findsOneWidget);
      // 다시 시도하면 받는다 (서버가 배포된 뒤)
      r.statusError = null;
      await tester.scrollUntilVisible(
        find.text('다시 시도'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('제출 5명 · 미제출 2명'), findsOneWidget);
    });

    testWidgets('당겨서 새로고침하면 제출 현황도 다시 받는다', (tester) async {
      await open(tester);
      remote.statusCalls.clear();
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();
      expect(remote.statusCalls, ['availabilityStatus']);
    });

    testWidgets('초기화에 성공하면 제출 현황을 다시 받아 숫자가 바뀐다', (tester) async {
      await open(tester);
      remote.statusValue = const AvailabilityStatus(
        targetCount: 7,
        submittedCount: 0,
        notSubmittedCount: 7,
        notSubmitted: [],
      );
      remote.statusCalls.clear();
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
      expect(remote.statusCalls, ['availabilityStatus']);
      await tester.scrollUntilVisible(
        find.text('제출 0명 · 미제출 7명'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('제출 0명 · 미제출 7명'), findsOneWidget);
    });

    testWidgets('확정에 성공하면 제출 현황을 다시 받는다', (tester) async {
      await open(tester);
      await makePreview(tester);
      remote.statusCalls.clear();
      await tester.tap(button('5명 배정 확정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(inSheet(button('5명 배정 확정하기')));
      await tester.pumpAndSettle();
      expect(remote.statusCalls, ['availabilityStatus']);
    });
  });

  group('초기화 직후 "학기 일정도 등록했나요?" 안내', () {
    Future<void> reset(WidgetTester tester, {Object? error}) async {
      await openReset(tester);
      await tester.enterText(inSheet(find.byType(TextField)), '초기화');
      await tester.pump();
      await tester.tap(inSheet(button('초기화하기')));
      await tester.pumpAndSettle();
    }

    testWidgets('화면을 열었을 때는 보이지 않는다', (tester) async {
      await open(tester);
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
      expect(button('학기 일정 보기'), findsNothing);
    });

    testWidgets('시트를 열기만 하고 닫으면 보이지 않는다 (초기화하지 않았다)', (tester) async {
      await open(tester);
      await openReset(tester);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
    });

    testWidgets('초기화에 성공하면 1단계 카드 아래에 한 번 나타난다', (tester) async {
      await open(tester);
      await reset(tester);
      expect(find.text('학기 일정도 등록했나요?'), findsOneWidget);
      expect(button('학기 일정 보기'), findsOneWidget);
      expect(button('나중에'), findsOneWidget);
      final hint = tester.getTopLeft(find.text('학기 일정도 등록했나요?')).dy;
      expect(
        hint,
        greaterThan(tester.getTopLeft(find.text('1. 지난 학기 정리')).dy),
        reason: '1단계 아래',
      );
      expect(
        hint,
        lessThan(tester.getTopLeft(find.text('2. 가능 요일 받기')).dy),
        reason: '2단계 위',
      );
    });

    testWidgets('초기화가 실패하면 나타나지 않는다', (tester) async {
      await open(tester, r: FakeSemesterRemote(resetError: http(500, 'X')));
      await reset(tester);
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
    });

    testWidgets('"나중에"를 누르면 사라지고 다시 나타나지 않는다 (저장하지 않는다)', (tester) async {
      await open(tester);
      await reset(tester);
      await tester.ensureVisible(button('나중에'));
      await tester.tap(button('나중에'));
      await tester.pumpAndSettle();
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
      expect(remote.calls.where((c) => c == 'reset').length, 1);
    });

    testWidgets('"학기 일정 보기"는 학기 일정 화면을 열고, 돌아오면 안내는 사라져 있다', (tester) async {
      await open(tester, viaPush: true);
      await reset(tester);
      await tester.ensureVisible(button('학기 일정 보기'));
      await tester.tap(button('학기 일정 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterAdminPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SemesterAdminPage), findsNothing);
      expect(find.byType(SemesterPage), findsOneWidget);
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
    });

    testWidgets('화면을 닫았다가 다시 열면 보이지 않는다 (화면 안에서만 기억한다)', (tester) async {
      await open(tester, viaPush: true);
      await reset(tester);
      expect(find.text('학기 일정도 등록했나요?'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('학기 일정도 등록했나요?'), findsNothing);
    });

    testWidgets('초기화 흐름은 그대로다: reset 한 번, 결과 카드와 토스트', (tester) async {
      await open(tester);
      await reset(tester);
      expect(remote.calls, ['summary', 'reset']);
      expect(find.text('방금 정리했어요'), findsOneWidget);
      expect(find.text('지난 학기를 정리했어요.'), findsOneWidget);
    });
  });
}
