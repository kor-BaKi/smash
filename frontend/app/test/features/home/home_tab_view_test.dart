import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/features/dues_admin/dues_admin_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:app/features/availability/availability_remote.dart';
import 'package:app/dev/screens/fake_availability.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:app/features/home/model/activity_model.dart';
import 'package:app/features/home/model/carryover_candidate_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/page/participation_sheet.dart';
import 'package:app/features/home/page/home_need_group_notice.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/home/widget/home_activity_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';
import '../../support/text_lines.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';

/// 홈 탭 내용: 머리말, 활동 카드 흐름, 마감은 서버 값으로만, 앱 복귀와 당겨서 새로고침, 실패 알림, 시간대 순서와 모두 보임, 조 미배정, 진행 중인 투표.
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter originalAdapter;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    originalAdapter = ApiClient.instance.httpClientAdapter;
    // 옛 대화상자(이월 후보 등)가 부르는 서버는 실패로 둔다
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(500),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = originalAdapter);

  late FakeActivityNotifier fake;
  late FakeAuthNotifier authFake;
  late FakeAvailabilityRemote avail;

  Future<void> open(
    WidgetTester tester, {
    List<TodayActivity> activities = const [],
    UserInfo? user,
    bool loaded = true,
    Object? loadError,
    Set<int> busy = const {},
    List<PollInfo> polls = const [],
    DateTime? now,
    FakeActivityNotifier? notifier,
    double width = 360,
    double scale = 1.0,
    FakeAvailabilityRemote? availability,
  }) async {
    avail = availability ?? FakeAvailabilityRemote();
    authFake = FakeAuthNotifier(
      initial: AuthState(user: user ?? galleryMemberWithGroup),
    );
    fake =
        notifier ??
        FakeActivityNotifier(
          activities: activities,
          loaded: loaded,
          loadError: loadError,
          busy: busy,
        );
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 홈의 방학 안내가 학기를 받는 요청은 이 시험이 보는 것이 아니다 (학기 중으로 고정)
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          // 임원 홈의 다음 회비 기간 카드가 회차와 학기를 받는 요청은 이 시험이 보는 것이 아니다 (알릴 것 없음으로 고정)
          duesNextRoundProvider.overrideWith((ref) async => null),
          semesterCurrentRemoteProvider.overrideWithValue(
            FakeSemesterCurrentRemote.inSemester(),
          ),
          authProvider.overrideWith((ref) => authFake),
          availabilityRemoteProvider.overrideWithValue(avail),
          activityProvider.overrideWith((ref) => fake),
          pollProvider.overrideWith(
            (ref) => FakePollNotifier(PollState(polls: polls)),
          ),
          transportByActivityProvider.overrideWith(
            (ref, id) => FakeTransportNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: SmashTheme.light(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(
            body: HomeTabView(clock: () => now ?? DateTime(2026, 11, 26)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder text(String t) => find.text(t);
  Finder button(String label) => find.bySemanticsLabel(RegExp('^$label, '));

  group('머리말', () {
    testWidgets('날짜와 인사: 이름 첫 글자 상자는 없다', (tester) async {
      await open(tester, now: DateTime(2026, 11, 26));
      expect(text('11월 26일 목요일'), findsOneWidget);
      expect(text('안녕하세요, 테스트 님'), findsOneWidget);
      expect(find.byType(SmashAvatar), findsNothing);
      expect(text('테'), findsNothing, reason: '이름 첫 글자 상자');
    });

    test('요일 이름: 월요일부터 일요일까지', () {
      const names = ['월', '화', '수', '목', '금', '토', '일'];
      for (var i = 0; i < 7; i++) {
        expect(
          homeDateLabel(DateTime(2026, 11, 23 + i)),
          '11월 ${23 + i}일 ${names[i]}요일',
        );
      }
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('긴 이름의 인사말은 폭 $width, 글자 2.0배에서도 잘리지 않고 끝까지 보인다', (
        tester,
      ) async {
        const name = '아주아주긴이름을가진부원';
        await open(
          tester,
          user: UserInfo(
            id: 9,
            name: name,
            role: 'MEMBER',
            studentNo: '9',
            groupId: 1,
          ),
          width: width,
          scale: 2.0,
        );
        final greeting = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text('안녕하세요, $name 님'),
            matching: find.byType(RichText),
          ),
        );
        expect(greeting.didExceedMaxLines, isFalse);
        expect(
          tester.widget<Text>(find.text('안녕하세요, $name 님')).maxLines,
          isNull,
          reason: '이름은 줄 수를 제한하지 않는다 (홈은 스크롤된다)',
        );
        expect(tester.takeException(), isNull);
      });
    }

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('인사말은 폭 $width, 글자 2.0배에서 낱말 중간에서 끊기지 않는다', (tester) async {
        await open(tester, width: width, scale: 2.0);
        final greeting = text('안녕하세요, 테스트 님');
        expect(midWordBreaks(tester, greeting), 0);
        final scaler = tester.widget<Text>(greeting).textScaler!;
        expect(scaler.scale(10), greaterThan(18), reason: '꼭 필요한 만큼만 줄인다');
        expect(scaler.scale(10), lessThanOrEqualTo(20));
      });
    }

    testWidgets('인사말은 글자 1.0배에서 크기를 바꾸지 않는다', (tester) async {
      await open(tester, width: 320);
      final scaler = tester.widget<Text>(text('안녕하세요, 테스트 님')).textScaler!;
      expect(scaler.scale(10), 10);
    });

    testWidgets('한 낱말이 줄보다 훨씬 길어도 글자를 원래 크기(1.0배)보다 작게 하지 않는다', (tester) async {
      final name = '긴이름' * 12;
      await open(
        tester,
        user: UserInfo(
          id: 9,
          name: name,
          role: 'MEMBER',
          studentNo: '9',
          groupId: 1,
        ),
        width: 320,
        scale: 2.0,
      );
      final scaler = tester.widget<Text>(text('안녕하세요, $name 님')).textScaler!;
      expect(scaler.scale(10), 10);
      expect(tester.takeException(), isNull);
    });

    testWidgets('이름이 아주 길어도 폭 320, 글자 2.0배에서 넘치지 않는다', (tester) async {
      await open(
        tester,
        user: UserInfo(
          id: 9,
          name: '아주아주긴이름을가진부원',
          role: 'MEMBER',
          studentNo: '9',
          groupId: 1,
        ),
        width: 320,
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('불러오기', () {
    testWidgets('화면이 열리면 활동을 한 번 불러온다 (조용하지 않게)', (tester) async {
      await open(tester);
      expect(fake.loadCalls, [false]);
    });

    testWidgets('처음 불러오는 중에는 자리 표시와 안내가 보이고 카드와 빈 안내는 없다', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, loaded: false);
      expect(find.bySemanticsLabel('오늘 활동을 불러오고 있어요'), findsOneWidget);
      expect(find.byType(HomeActivityCard), findsNothing);
      expect(text('오늘은 활동이 없어요'), findsNothing);
      handle.dispose();
    });

    testWidgets('활동이 없으면 "오늘은 활동이 없어요"', (tester) async {
      await open(tester);
      expect(text('오늘은 활동이 없어요'), findsOneWidget);
      expect(text('일정 탭에서 다음 활동을 확인해 보세요.'), findsOneWidget);
      expect(find.byType(HomeActivityCard), findsNothing);
    });

    testWidgets('처음 불러오기가 실패하면 안내와 다시 시도가 보이고, 누르면 다시 불러온다', (tester) async {
      await open(
        tester,
        loaded: false,
        loadError: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: '/x'),
            statusCode: 500,
          ),
        ),
      );
      expect(text('불러오지 못했어요'), findsOneWidget);
      expect(find.textContaining('서버에 문제가 생겼어요'), findsOneWidget);
      fake.loadCalls.clear();
      await tester.tap(text('다시 시도'));
      await tester.pump();
      expect(fake.loadCalls, [false]);
    });

    testWidgets('인터넷이 끊겼으면 오프라인 안내다', (tester) async {
      await open(
        tester,
        loaded: false,
        loadError: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(text('인터넷에 연결되지 않았어요'), findsWidgets);
    });

    testWidgets('새로고침이 실패해도 보이던 활동은 그대로이고 위에 안내가 붙는다', (tester) async {
      await open(
        tester,
        activities: [galleryActivity()],
        loadError: DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(find.byType(HomeActivityCard), findsOneWidget);
      expect(find.byType(SmashErrorBanner), findsOneWidget);
      fake.loadCalls.clear();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashErrorBanner),
          matching: find.byType(SmashButton),
        ),
      );
      await tester.pump();
      expect(fake.loadCalls, [false]);
    });

    testWidgets('앱으로 돌아오면(복귀) 화면은 그대로 두고 조용히 다시 불러온다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      fake.loadCalls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.loadCalls, [true], reason: '복귀할 때만, 조용히');
      expect(find.byType(HomeActivityCard), findsOneWidget);
    });

    testWidgets('당겨서 새로고침하면 다시 불러온다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      fake.loadCalls.clear();
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(fake.loadCalls, [false]);
    });

    testWidgets('화면이 사라진 뒤에는 앱 복귀에도 불러오지 않는다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      await tester.pumpWidget(const SizedBox());
      fake.loadCalls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.loadCalls, isEmpty);
    });
  });

  group('내 정보(조 번호) 다시 받기', () {
    testWidgets('당겨서 새로고침하면 내 정보를 다시 받고, 조가 없으면 안내 카드의 값도 다시 받는다', (
      tester,
    ) async {
      await open(tester, user: FakeAuthNotifier.fakeUser);
      await tester.pump();
      expect(authFake.refreshUserCalls, 0);
      avail.calls.clear();
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(authFake.refreshUserCalls, 1);
      expect(avail.calls, contains('mine'));
    });

    testWidgets('조가 있으면 당겨서 새로고침해도 가능 요일을 받지 않는다 (내 정보만)', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      avail.calls.clear();
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(authFake.refreshUserCalls, 1);
      expect(avail.calls, isEmpty);
    });

    testWidgets(
      '앱 복귀: 간격 규칙(refreshUserIfStale)을 거쳐 내 정보를 받고, 조가 없으면 카드 값도 받는다',
      (tester) async {
        await open(tester, user: FakeAuthNotifier.fakeUser);
        await tester.pump();
        avail.calls.clear();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump();
        expect(authFake.refreshIfStaleCalls, 1);
        expect(authFake.refreshUserCalls, 1);
        expect(avail.calls, contains('mine'));
      },
    );

    testWidgets('앱 복귀가 최소 간격 안이면 받지 않고 카드 값도 다시 받지 않는다', (tester) async {
      await open(tester, user: FakeAuthNotifier.fakeUser);
      await tester.pump();
      authFake.staleRuns = false;
      avail.calls.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(authFake.refreshIfStaleCalls, 1);
      expect(authFake.refreshUserCalls, 0);
      expect(avail.calls, isEmpty);
    });

    testWidgets('조가 정해졌다는 것을 받으면 안내 카드가 사라지고 이월 버튼이 맞춰진다', (tester) async {
      await open(
        tester,
        user: FakeAuthNotifier.fakeUser,
        activities: [
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      );
      await tester.pump();
      expect(find.byType(NeedGroupNotice), findsOneWidget);
      expect(text('이월'), findsNothing, reason: '조가 없으면 이월 버튼이 없다');
      authFake.nextUser = galleryMemberWithGroup;
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(NeedGroupNotice), findsNothing);
      expect(text('이월'), findsOneWidget, reason: '조가 생기면 이월 버튼이 보인다');
    });

    testWidgets('조가 없어졌다는 것을 받으면(초기화) 안내 카드가 나타난다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      expect(find.byType(NeedGroupNotice), findsNothing);
      authFake.nextUser = UserInfo(
        id: galleryMemberWithGroup.id,
        name: galleryMemberWithGroup.name,
        role: 'MEMBER',
        studentNo: galleryMemberWithGroup.studentNo,
      );
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(NeedGroupNotice), findsOneWidget);
      expect(text('가능 요일을 내 주세요'), findsOneWidget);
    });
  });

  group('마감은 서버 값으로만', () {
    testWidgets('앱 시계가 한참 뒤여도 서버가 마감 전이라고 하면 버튼이 열려 있다', (tester) async {
      await open(
        tester,
        activities: [galleryActivity()],
        now: DateTime(2099, 1, 1, 23, 59),
      );
      expect(text('마감 전'), findsOneWidget);
      expect(button('참여'), findsOneWidget);
      expect(text('마감됐어요'), findsNothing);
    });

    testWidgets('앱 시계가 이른 시각이어도 서버가 마감이라고 하면 마감이다', (tester) async {
      await open(
        tester,
        activities: [galleryActivity(closed: true)],
        now: DateTime(2000, 1, 1, 0, 1),
      );
      expect(text('마감됐어요'), findsWidgets);
      expect(button('참여'), findsNothing);
    });

    testWidgets('서버 값이 바뀌면(다시 불러오기 결과) 카드가 마감으로 바뀐다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      expect(button('참여'), findsOneWidget);
      fake.setActivities([galleryActivity(closed: true)]);
      await tester.pump();
      expect(button('참여'), findsNothing);
      expect(text('응답 시간이 지났어요'), findsOneWidget);
    });
  });

  group('응답 흐름', () {
    testWidgets('참여: 정규활동은 REGULAR로 보내고 이어서 이동 방법을 묻는다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      await tester.tap(button('참여'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'REGULAR', null)]);
      expect(find.text('이동 방법을 골라 주세요'), findsOneWidget);
    });

    testWidgets('자유활동의 참여는 FREE_ATTEND로 보내고 이동 방법을 묻지 않는다', (tester) async {
      await open(
        tester,
        activities: [
          galleryActivity(
            type: 'FREE',
            buttons: const ['FREE_ATTEND', 'ABSENT'],
          ),
        ],
      );
      await tester.tap(button('참여'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'FREE_ATTEND', null)]);
      expect(find.text('이동 방법을 골라 주세요'), findsNothing);
    });

    testWidgets('불참은 ABSENT로 보내고 이동 방법을 묻지 않는다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      await tester.tap(button('불참'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'ABSENT', null)]);
      expect(find.text('이동 방법을 골라 주세요'), findsNothing);
    });

    testWidgets('타조참은 OTHER_GROUP으로 보내고 이동 방법을 묻는다', (tester) async {
      await open(
        tester,
        activities: [
          galleryActivity(
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      );
      await tester.tap(button('타조참'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'OTHER_GROUP', null)]);
      expect(find.text('이동 방법을 골라 주세요'), findsOneWidget);
    });

    testWidgets('이월은 응답을 보내지 않고 날짜 고르는 시트를 연다', (tester) async {
      await open(
        tester,
        activities: [
          galleryActivity(buttons: const ['CARRYOVER', 'OTHER_GROUP']),
        ],
      );
      await tester.tap(button('이월'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, isEmpty);
      expect(find.text('이월할 날짜를 골라 주세요'), findsOneWidget);
    });

    testWidgets('응답이 실패하면 이동 방법을 묻지 않고 실패 문구가 스낵바로 뜬다', (tester) async {
      await open(
        tester,
        notifier: FakeActivityNotifier(
          activities: [galleryActivity()],
          onParticipate: (self, id, type, target) async {
            const f = ActivityFailure(
              code: 'VOTE_CLOSED',
              message: '마감됐어요. 응답은 바꿀 수 없어요.',
              reload: true,
            );
            self.emitFailure(f);
            return f;
          },
        ),
      );
      await tester.tap(button('참여'));
      await tester.pumpAndSettle();
      expect(find.text('이동 방법을 골라 주세요'), findsNothing);
      expect(find.text('마감됐어요. 응답은 바꿀 수 없어요.'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('서버가 알린 실패는 처음 한 번만 스낵바를 띄운다 (다시 그려도 반복하지 않는다)', (
      tester,
    ) async {
      await open(tester, activities: [galleryActivity()]);
      fake.emitFailure(const ActivityFailure(message: '지금은 응답할 수 없어요.'));
      await tester.pump();
      expect(find.text('지금은 응답할 수 없어요.'), findsOneWidget);
      fake.setActivities([galleryActivity()]);
      await tester.pump();
      expect(find.text('지금은 응답할 수 없어요.'), findsOneWidget);
    });

    testWidgets('다시 선택은 응답을 취소하고, 이동 방법 정하기는 시트를 연다', (tester) async {
      await open(tester, activities: [galleryActivity(response: 'REGULAR')]);
      await tester.tap(text('다시 선택'));
      await tester.pump();
      expect(fake.cancelCalls, [1]);
      await tester.tap(text('정하기'));
      await tester.pumpAndSettle();
      expect(find.text('이동 방법을 골라 주세요'), findsOneWidget);
    });

    testWidgets('참여 현황 보기는 참여 현황 시트를 연다 (옛 대화상자가 아니다)', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      await tester.tap(text('참여 현황 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(ParticipationSheetBody), findsOneWidget);
      expect(find.text('참여 현황'), findsOneWidget);
    });

    testWidgets('처리 중인 활동은 버튼이 눌러지지 않고 다른 활동은 눌러진다', (tester) async {
      await open(
        tester,
        activities: [
          galleryActivity(),
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
        busy: const {1},
      );
      await tester.tap(button('참여'), warnIfMissed: false);
      await tester.pump();
      expect(fake.participateCalls, isEmpty);
    });
  });

  group('이월 날짜 고르기 (시트)', () {
    FakeActivityNotifier withCandidate({required bool fails}) =>
        FakeActivityNotifier(
          activities: [
            galleryActivity(buttons: const ['CARRYOVER', 'OTHER_GROUP']),
          ],
          candidates: [
            CarryoverCandidate(
              targetActivityId: 7,
              date: '2026-11-19',
              status: 'PAST_ABSENT',
            ),
          ],
          onParticipate: (self, id, type, target) async {
            if (!fails) return null;
            const f = ActivityFailure(
              code: 'INVALID_CARRYOVER_TARGET',
              message: '이월할 수 없는 날짜예요. 다시 골라 주세요.',
            );
            return f;
          },
        );

    testWidgets('날짜를 고르고 "이월하기"를 누르면 CARRYOVER와 대상 id를 보내고 이어서 이동 방법을 묻는다', (
      tester,
    ) async {
      await open(tester, notifier: withCandidate(fails: false));
      await tester.tap(button('이월'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, isEmpty, reason: '고르기만 해서는 보내지 않는다');
      await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(1, 'CARRYOVER', 7)]);
      expect(find.text('이동 방법을 골라 주세요'), findsOneWidget);
    });

    testWidgets('이월이 실패하면 시트가 남고 시트 안에 알리며 이동 방법을 묻지 않는다', (tester) async {
      await open(tester, notifier: withCandidate(fails: true));
      await tester.tap(button('이월'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('11월 19일 (목)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '이월하기'));
      await tester.pumpAndSettle();
      expect(find.text('이동 방법을 골라 주세요'), findsNothing);
      expect(find.text('이월할 날짜를 골라 주세요'), findsOneWidget, reason: '시트가 남는다');
      expect(find.text('이월할 수 없는 날짜예요. 다시 골라 주세요.'), findsOneWidget);
    });
  });

  group('오늘 활동은 시간대 순으로 모두 보인다', () {
    final slot1 = galleryActivity(id: 1, group: '수 1-3시');
    final slot2 = galleryActivity(
      id: 2,
      group: '수 3-5시',
      mine: false,
      buttons: const ['CARRYOVER', 'OTHER_GROUP'],
    );

    testWidgets('서버가 거꾸로 줘도 1-3시 조 카드 아래에 3-5시 조 카드가 있다 (접지 않는다)', (
      tester,
    ) async {
      await open(tester, activities: [slot2, slot1]);
      expect(find.byType(HomeActivityCard), findsNWidgets(2));
      expect(text('수 1-3시 정규활동'), findsOneWidget);
      expect(text('수 3-5시 정규활동'), findsOneWidget);
      expect(
        tester.getTopLeft(text('수 1-3시 정규활동')).dy,
        lessThan(tester.getTopLeft(text('수 3-5시 정규활동')).dy),
      );
      expect(find.textContaining('다른 조 활동 '), findsNothing, reason: '접기 줄이 없다');
      expect(button('이월'), findsOneWidget);
      expect(button('타조참'), findsOneWidget);
    });

    testWidgets('내 조 활동이 3-5시이면 다른 조 1-3시 카드가 위에 온다 (내 조를 위로 올리지 않는다)', (
      tester,
    ) async {
      final mineLate = galleryActivity(id: 1, group: '수 3-5시');
      final otherEarly = galleryActivity(
        id: 2,
        group: '수 1-3시',
        mine: false,
        buttons: const ['CARRYOVER', 'OTHER_GROUP'],
      );
      await open(tester, activities: [mineLate, otherEarly]);
      expect(
        tester.getTopLeft(text('수 1-3시 정규활동')).dy,
        lessThan(tester.getTopLeft(text('수 3-5시 정규활동')).dy),
      );
    });

    testWidgets('"내 조" 배지는 내 조 활동에만 붙는다', (tester) async {
      await open(tester, activities: [slot1, slot2]);
      expect(text('내 조'), findsOneWidget);
      final badgeTop = tester.getTopLeft(text('내 조')).dy;
      expect(
        badgeTop,
        lessThan(tester.getTopLeft(text('수 1-3시 정규활동')).dy),
        reason: '배지는 첫 카드(내 조) 제목 위에 있다',
      );
    });

    testWidgets('내 조 활동이 없어도 다른 조 활동이 바로 카드로 보인다', (tester) async {
      await open(tester, activities: [slot2]);
      expect(find.byType(HomeActivityCard), findsOneWidget);
      expect(text('수 3-5시 정규활동'), findsOneWidget);
      expect(text('내 조'), findsNothing);
    });

    testWidgets('다른 조 활동에도 타조참을 바로 응답할 수 있다', (tester) async {
      await open(tester, activities: [slot2]);
      await tester.tap(button('타조참'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(2, 'OTHER_GROUP', null)]);
    });
  });

  group('조 미배정', () {
    testWidgets('부원: 안내 카드(가능 요일을 내 주세요)와 제출 버튼이 맨 위에 붙고 오늘 활동은 이어서 보인다', (
      tester,
    ) async {
      await open(
        tester,
        user: FakeAuthNotifier.fakeUser,
        activities: [
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      );
      await tester.pump();
      expect(find.byType(NeedGroupNotice), findsOneWidget);
      expect(text('가능 요일을 내 주세요'), findsOneWidget);
      expect(
        text('조는 학기마다 새로 정해요. 참여할 수 있는 조를 모두 골라 제출해 주세요.'),
        findsOneWidget,
      );
      expect(text('가능 요일 제출하기'), findsOneWidget);
      expect(find.byType(HomeActivityCard), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(NeedGroupNotice)).dy,
        lessThan(tester.getTopLeft(find.byType(HomeActivityCard)).dy),
      );
    });

    testWidgets('임원도 같은 카드와 제출 버튼을 본다 ("운영 탭에서…" 안내는 없어졌다)', (tester) async {
      await open(tester, user: FakeAuthNotifier.fakeAdmin);
      await tester.pump();
      expect(text('가능 요일을 내 주세요'), findsOneWidget);
      expect(text('가능 요일 제출하기'), findsOneWidget);
      expect(text('운영 탭에서 운영 기능을 쓸 수 있어요.'), findsNothing);
    });

    testWidgets('확인 중에는 단추 없이 조용한 자리 표시만 있다 (움직이는 깜빡임이 없다)', (tester) async {
      await open(
        tester,
        user: FakeAuthNotifier.fakeUser,
        availability: FakeAvailabilityRemote(hangMine: true),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('가능 요일을 확인하고 있어요'), findsOneWidget);
      expect(text('가능 요일 제출하기'), findsNothing);
      expect(text('수정하기'), findsNothing);
      expect(find.byType(SmashSkeletonPulse), findsNothing);
    });

    testWidgets('이미 냈으면 "가능 요일을 냈어요"와 고른 조 수, "수정하기"가 보인다', (tester) async {
      await open(
        tester,
        user: FakeAuthNotifier.fakeUser,
        availability: FakeAvailabilityRemote()..mineValue = [1, 3, 6],
      );
      await tester.pump();
      await tester.pump();
      expect(text('가능 요일을 냈어요'), findsOneWidget);
      expect(text('3개 조를 골랐어요. 조가 정해질 때까지 수정할 수 있어요.'), findsOneWidget);
      expect(text('수정하기'), findsOneWidget);
      expect(text('가능 요일 제출하기'), findsNothing);
    });

    testWidgets('확인하지 못하면 안 냈다고 단정하지 않고 "냈는지 확인하지 못했어요."와 다시 시도가 보인다', (
      tester,
    ) async {
      final remote = FakeAvailabilityRemote()
        ..mineError = DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        );
      await open(tester, user: FakeAuthNotifier.fakeUser, availability: remote);
      await tester.pump();
      await tester.pump();
      expect(text('냈는지 확인하지 못했어요.'), findsOneWidget);
      expect(text('가능 요일 제출하기'), findsOneWidget);
      expect(text('다시 시도'), findsOneWidget);
      expect(find.textContaining('안 냈'), findsNothing);
      remote.mineError = null;
      remote.mineValue = [2];
      await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
      await tester.pump();
      await tester.pump();
      expect(text('가능 요일을 냈어요'), findsOneWidget);
    });

    testWidgets('조가 있으면 안내가 없다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      expect(find.byType(NeedGroupNotice), findsNothing);
    });

    testWidgets('조 미배정 부원은 이월 버튼이 없고 타조참은 서버 규칙대로 보낸다', (tester) async {
      await open(
        tester,
        user: FakeAuthNotifier.fakeUser,
        activities: [
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
      );
      expect(
        button('이월'),
        findsNothing,
        reason: '조가 없는 부원은 이월할 곳이 없어서 서버가 버튼을 줘도 숨긴다 (앱에서만)',
      );
      // 버튼이 하나뿐이면 스크린리더 라벨이 "참여 방법"과 합쳐지므로 글자로 찾는다
      expect(find.byType(SmashParticipationButtons), findsOneWidget);
      await tester.tap(text('타조참'));
      await tester.pumpAndSettle();
      expect(fake.participateCalls, [(2, 'OTHER_GROUP', null)]);
    });
  });

  group('투표 카드(옛 디자인)', () {
    PollInfo poll() => PollInfo(
      id: 1,
      title: 'MT 날짜 정하기',
      isAnonymous: false,
      isClosed: false,
      isExpired: false,
      createdAt: '2026-11-20T10:00:00',
      options: [
        PollOptionResult(
          id: 1,
          content: '토요일',
          orderIndex: 0,
          voteCount: 0,
          voters: const [],
        ),
        PollOptionResult(
          id: 2,
          content: '일요일',
          orderIndex: 1,
          voteCount: 0,
          voters: const [],
        ),
      ],
    );

    testWidgets('진행 중인 투표가 있으면 활동 아래에 이어진다', (tester) async {
      await open(tester, activities: [galleryActivity()], polls: [poll()]);
      expect(text('MT 날짜 정하기'), findsOneWidget);
      expect(
        tester.getTopLeft(text('MT 날짜 정하기')).dy,
        greaterThan(tester.getTopLeft(find.byType(HomeActivityCard)).dy),
      );
    });

    testWidgets('투표가 없으면 아무것도 그리지 않는다', (tester) async {
      await open(tester, activities: [galleryActivity()]);
      expect(text('MT 날짜 정하기'), findsNothing);
    });
  });

  group('폭과 글자 크기', () {
    testWidgets('상태가 많은 홈도 폭 320, 글자 2.0배에서 넘치지 않고 스크롤로 끝까지 닿는다', (
      tester,
    ) async {
      await open(
        tester,
        activities: [
          galleryActivity(response: 'REGULAR', travel: 'TOGETHER'),
          galleryActivity(
            id: 2,
            group: '화 15:30 조',
            mine: false,
            buttons: const ['CARRYOVER', 'OTHER_GROUP'],
          ),
        ],
        width: 320,
        scale: 2.0,
      );
      // 활동이 길어서 목록이 길다: 글자가 아주 커서 카드마다 화면을 넘는다
      final scrollable = find.byType(Scrollable).first;
      Future<void> reveal(Finder target) async {
        await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }

      await reveal(button('타조참'));
      expect(tester.getRect(button('타조참')).bottom, lessThanOrEqualTo(800));
      expect(tester.takeException(), isNull);
    });
  });
}
