import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/members/member_detail_provider.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/groups/group_detail_page.dart';
import 'package:app/features/groups/groups_page.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/dev/screens/fake_groups.dart';
import 'package:app/dev/screens/fake_semester.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/groups/semester_page.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/groups/semester_provider.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';

/// 실제 `routerProvider`로 운영 탭 → 조 관리 → 조 상세 → 뒤로
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  late FakeSemesterRemote remote;

  Future<void> start(WidgetTester tester) async {
    remote = FakeSemesterRemote(previewValue: samplePreview());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 홈의 방학 안내가 학기를 받는 요청은 이 시험이 보는 것이 아니다 (학기 중으로 고정)
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          semesterCurrentRemoteProvider.overrideWithValue(
            FakeSemesterCurrentRemote.inSemester(),
          ),
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          membersProvider.overrideWith(
            (r) => FakeMembersNotifier(
              initial: const MembersState(
                phase: MembersPhase.ready,
                groups: [MemberGroup(id: 1, label: '월요일 오후 조')],
                members: [
                  MemberSummary(
                    id: 4,
                    name: '김서연',
                    studentNo: '2026102002',
                    status: 'ACTIVE',
                    isAdmin: false,
                    groupId: 1,
                  ),
                ],
              ),
            ),
          ),
          groupActionsProvider.overrideWithValue(FakeGroupActions()),
          semesterRemoteProvider.overrideWithValue(remote),
          memberDetailProvider.overrideWith(
            (r, id) => FakeMemberDetailNotifier(
              id,
              initial: MemberDetailState(
                phase: MemberDetailPhase.ready,
                detail: MemberDetail(
                  id: id,
                  name: '김서연',
                  studentNo: '2026102002',
                  isAdmin: false,
                  status: 'ACTIVE',
                  department: '디지털보안학과',
                  groupId: 1,
                  groupLabel: '월요일 오후 조',
                ),
              ),
            ),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) =>
              MaterialApp.router(routerConfig: r.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String label) async {
    final tile = find.widgetWithText(SmashMenuTile, label);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // 만들어지기만 한 줄이 아니라 눈에 보이는 자리로 (아래 탭 막대 뒤에 가려지지 않게)
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  testWidgets('운영 탭 → 조 관리 → 조 상세 → 뒤로 → 뒤로', (tester) async {
    await start(tester);
    await openMenu(tester, '조 관리');
    expect(find.byType(GroupsPage), findsOneWidget);
    expect(find.text('전체 1명'), findsOneWidget);

    await tester.tap(find.widgetWithText(SmashPanel, '월요일 오후 조'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupDetailPage), findsOneWidget);
    expect(find.text('김서연'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupDetailPage), findsNothing);
    expect(find.byType(GroupsPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupsPage), findsNothing);
  });

  testWidgets('운영 탭 → 새 학기 조 편성 → 미리보기 만들기 → 뒤로', (tester) async {
    await start(tester);
    await openMenu(tester, '새 학기 조 편성');
    expect(find.byType(SemesterPage), findsOneWidget);
    expect(find.text('1. 지난 학기 정리'), findsOneWidget);

    await tester.tap(find.widgetWithText(SmashButton, '미리보기 만들기'));
    await tester.pumpAndSettle();
    expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(SemesterPage), findsNothing);
  });

  testWidgets('운영 탭 → 조 관리 → 조 편성표 → 조원 이름 → 부원 상세 → 뒤로 → 뒤로 → 뒤로', (
    tester,
  ) async {
    await start(tester);
    await openMenu(tester, '조 관리');
    await tester.tap(find.bySemanticsLabel('조 편성표 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupRosterPage), findsOneWidget);
    expect(find.text('전체 1명'), findsOneWidget);
    expect(find.text('월요일 오후 조'), findsOneWidget);
    expect(find.text('1명'), findsOneWidget, reason: '머리글의 총원');

    await tester.tap(
      find.descendant(
        of: find.byType(GroupRosterPage),
        matching: find.text('김서연'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MemberDetailPage), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupRosterPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupsPage), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupsPage), findsNothing);
  });

  testWidgets('운영 탭 → 새 학기 조 편성 → 미리보기 → 표로 보기 → 읽기 전용 표 → 뒤로', (tester) async {
    await start(tester);
    await openMenu(tester, '새 학기 조 편성');
    await tester.tap(find.widgetWithText(SmashButton, '미리보기 만들기'));
    await tester.pumpAndSettle();
    final open = find.widgetWithText(SmashButton, '표로 보기');
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byType(GroupRosterPage), findsOneWidget);
    expect(find.text(rosterLegend), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('김서연'));
    await tester.pumpAndSettle();
    expect(
      find.byType(MemberDetailPage),
      findsNothing,
      reason: '미리보기 표는 읽기 전용',
    );

    await tester.tap(find.bySemanticsLabel('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(SemesterPage), findsOneWidget);
    expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
  });

  testWidgets('운영 탭 → 새 학기 조 편성 → 직접 정하기 → 확정 → 확정 요청 뒤에 PATCH → 완료 화면', (
    tester,
  ) async {
    await start(tester);
    await openMenu(tester, '새 학기 조 편성');
    await tester.tap(find.widgetWithText(SmashButton, '미리보기 만들기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('배정 못 한 부원 2명'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SmashButton, '조 정하기').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.text('월요일 오후 조'),
      ),
    );
    await tester.pumpAndSettle();
    expect(remote.calls, ['preview'], reason: '고르기만 해서는 저장하지 않는다');

    await tester.tap(find.widgetWithText(SmashButton, '6명 배정 확정하기'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(SmashSheetFrame),
        matching: find.widgetWithText(SmashButton, '6명 배정 확정하기'),
      ),
    );
    await tester.pumpAndSettle();
    expect(remote.calls, ['preview', 'confirm', 'assignMember 16 1']);
    expect(remote.lastBasedOn, [11, 12, 13, 14, 15, 16, 17]);
    expect(remote.lastPayload!.map((a) => a.userId), [11, 12, 13, 14, 15]);
    expect(find.text('6명의 조가 정해졌어요.'), findsWidgets);
    expect(find.text('자동 배정 5명 · 직접 정함 1명'), findsOneWidget);
  });

  testWidgets(
    '운영 탭 → 새 학기 조 편성 → 제출 현황 → 미제출 부원 시트 → 이름 → 부원 상세 → 뒤로(제출 현황을 다시 받음)',
    (tester) async {
      await start(tester);
      await openMenu(tester, '새 학기 조 편성');
      expect(find.text('제출 5명 · 미제출 2명'), findsOneWidget);
      expect(remote.statusCalls.length, 1);

      await tester.tap(find.widgetWithText(SmashButton, '미제출 부원 보기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: find.text('이도윤'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MemberDetailPage), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(SemesterPage), findsOneWidget);
      expect(remote.statusCalls.length, 2, reason: '돌아오면 조용히 다시 받는다');
    },
  );

  testWidgets('제출 현황 서버가 아직 없어도(404) 새 학기 조 편성의 나머지는 그대로 쓴다', (tester) async {
    await start(tester);
    remote.statusError = DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: 404,
      ),
    );
    await openMenu(tester, '새 학기 조 편성');
    expect(find.text('가능 요일 제출 현황을 불러오지 못했어요.'), findsOneWidget);
    await tester.tap(find.widgetWithText(SmashButton, '미리보기 만들기'));
    await tester.pumpAndSettle();
    expect(find.text('대상 7명 · 배정 5명 · 배정 못 함 2명'), findsOneWidget);
  });
}
