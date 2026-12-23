import 'package:app/core/design/components/components.dart';
import 'package:app/core/design/smash_theme.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_semester_admin.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/page/home_tab_view.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/semester_admin/semester_current.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/screen_pump.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';

/// 홈의 "오늘은 활동이 없어요" 자리의 방학 안내: 서버의 학기 정보(`/semesters/current`)로만 정하고,
/// 받지 못하거나 학기 중이면 지금 문구를 그대로 쓴다. 홈은 이 API 때문에 깨지지 않는다
void main() {
  setUpAll(loadPretendard);

  const normal = '일정 탭에서 다음 활동을 확인해 보세요.';
  const title = '오늘은 활동이 없어요';

  Future<FakeSemesterCurrentRemote> open(
    WidgetTester tester,
    FakeSemesterCurrentRemote remote, {
    double width = 360,
    double scale = 1.0,
    bool withActivity = false,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (ref) => FakeAuthNotifier(
              initial: AuthState(user: galleryMemberWithGroup),
            ),
          ),
          activityProvider.overrideWith(
            (ref) => FakeActivityNotifier(
              activities: [if (withActivity) galleryActivity(id: 1)],
            ),
          ),
          pollProvider.overrideWith(
            (ref) => FakePollNotifier(const PollState(polls: [])),
          ),
          transportByActivityProvider.overrideWith(
            (ref, id) => FakeTransportNotifier(),
          ),
          myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote()),
          semesterCurrentRemoteProvider.overrideWithValue(remote),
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
            body: HomeTabView(clock: () => DateTime(2026, 12, 22)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return remote;
  }

  Finder text(String t) => find.text(t);

  testWidgets('방학이고 다음 학기가 있으면 "지금은 방학이에요. 다음 학기는 M월 D일에 시작해요."이다', (
    tester,
  ) async {
    await open(tester, FakeSemesterCurrentRemote.vacationWithNext());
    expect(text(title), findsOneWidget);
    expect(text('지금은 방학이에요. 다음 학기는 3월 2일에 시작해요.'), findsOneWidget);
    expect(text(normal), findsNothing);
  });

  testWidgets('방학이고 다음 학기가 없으면 "다음 학기 일정은 아직 정해지지 않았어요."이다', (tester) async {
    await open(tester, FakeSemesterCurrentRemote.vacationNoNext());
    expect(text('지금은 방학이에요. 다음 학기 일정은 아직 정해지지 않았어요.'), findsOneWidget);
    expect(text(normal), findsNothing);
  });

  testWidgets('학기 중이면 지금 문구 그대로다', (tester) async {
    await open(tester, FakeSemesterCurrentRemote.inSemester());
    expect(text(normal), findsOneWidget);
    expect(find.textContaining('방학'), findsNothing);
  });

  testWidgets('학기가 하나도 등록되지 않았으면(매일 활동) 지금 문구 그대로다', (tester) async {
    await open(tester, FakeSemesterCurrentRemote.notRegistered());
    expect(text(normal), findsOneWidget);
    expect(find.textContaining('방학'), findsNothing);
  });

  testWidgets('학기 정보를 받지 못하면(서버 오류) 지금 문구 그대로이고 홈은 깨지지 않는다', (tester) async {
    await open(
      tester,
      FakeSemesterCurrentRemote(
        error: DioException(
          requestOptions: RequestOptions(path: '/semesters/current'),
          type: DioExceptionType.connectionError,
        ),
      ),
    );
    expect(text(title), findsOneWidget);
    expect(text(normal), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('모양이 어긋난 응답(null)도 지금 문구 그대로이다', (tester) async {
    await open(
      tester,
      FakeSemesterCurrentRemote(error: const FormatException('x')),
    );
    expect(text(normal), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('오늘 활동이 있으면 방학 안내를 보이지 않고 학기 정보도 받지 않는다', (tester) async {
    final remote = await open(
      tester,
      FakeSemesterCurrentRemote.vacationWithNext(),
      withActivity: true,
    );
    expect(text(title), findsNothing);
    expect(find.textContaining('방학'), findsNothing);
    expect(remote.calls, 0);
  });

  testWidgets('날짜는 서버가 준 값으로 쓴다 (앱 시계가 달라도 같다)', (tester) async {
    // HomeTabView의 시계는 2026-12-22로 두었고, 다음 학기 날짜는 서버 값(3월 2일)이다
    await open(tester, FakeSemesterCurrentRemote.vacationWithNext());
    expect(find.textContaining('3월 2일'), findsOneWidget);
  });

  for (final width in [320.0, 360.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('폭 $width, 글자 $scale배: 방학 문구가 잘리지 않고 넘치지 않는다', (
        tester,
      ) async {
        await open(
          tester,
          FakeSemesterCurrentRemote.vacationWithNext(),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        final box = tester.renderObject<RenderBox>(
          find.textContaining('다음 학기는 3월 2일'),
        );
        expect(box.size.width, lessThanOrEqualTo(width));
        expect(find.byType(SmashStateMessage), findsOneWidget);
      });
    }
  }
}
