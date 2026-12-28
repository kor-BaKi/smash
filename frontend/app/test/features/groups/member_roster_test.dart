import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/dev/screens/roster_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/groups/member_roster_page.dart';
import 'package:app/features/groups/roster_models.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 부원용 조 편성표: 서버 응답으로 표 만들기, 실제 `routerProvider`로 내 정보 → 조 편성표, 읽기 전용, 내 조가 보이는 처음 위치,
/// 조 없음과 빈 상태와 오류와 새로고침
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  late List<Map<String, Object?>> groups;
  bool fail = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    groups = sampleMemberRoster(mine: 5);
    fail = false;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Future<void> start(
    WidgetTester tester, {
    UserInfo? user,
    Size size = const Size(390, 844),
  }) async {
    http = FakeHttpAdapter((o) async {
      if (o.path.endsWith('/groups/roster') && !fail) {
        return jsonResponse(200, {'success': true, 'data': groups});
      }
      return jsonResponse(500);
    });
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: user ?? galleryMemberWithGroup),
            ),
          ),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: Consumer(
          builder: (context, r, _) => MaterialApp.router(
            routerConfig: r.watch(routerProvider),
            locale: const Locale('ko', 'KR'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^내 정보, ')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('조 편성표'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberRosterPage), findsOneWidget);
  }

  Finder inTable(String text) =>
      find.descendant(of: find.byType(RosterTable), matching: find.text(text));

  group('서버 응답으로 표 만들기', () {
    test('직책, 구분 이름, 나, 내 조, 인원', () {
      final data = buildMemberRoster([
        {
          'groupId': 2,
          'dayOfWeek': 'TUE',
          'timeSlot': 'SLOT_13_15',
          'label': '화 1-3시',
          'members': [
            {
              'name': '김민준',
              'distinctName': '키 큰',
              'position': 'LEADER',
              'isMe': false,
            },
            {
              'name': '김민준',
              'distinctName': null,
              'position': 'MEMBER',
              'isMe': true,
            },
          ],
        },
        {
          'groupId': 1,
          'dayOfWeek': 'MON',
          'timeSlot': 'SLOT_13_15',
          'label': '월 1-3시',
          'members': <Object>[],
        },
      ]);
      expect(data.columns.map((c) => c.title), ['월 1-3시', '화 1-3시']);
      expect(data.columns.map((c) => c.total), [0, 2]);
      expect(data.columns.map((c) => c.isMine), [false, true]);
      expect(data.totalCount, 2);
      final tue = data.columns.last;
      expect(tue.leader!.shownName, '김민준 (키 큰)');
      expect(tue.leader!.isMe, isFalse, reason: '이름이 같아도 내가 아니다');
      expect(tue.vice!.shownName, RosterLeader.unsetName);
      expect(tue.members.single.name, '김민준');
      expect(tue.members.single.isMe, isTrue);
      expect(tue.members.single.id, isNull);
    });
  });

  group('서버의 leader, viceLeader', () {
    Map<String, Object?> person(
      String name, {
      String? position,
      String? distinct,
      bool me = false,
    }) => {
      'name': name,
      'distinctName': distinct,
      'isMe': me,
      'position': ?position,
    };
    Map<String, Object?> group(
      int id,
      String day, {
      Object? leader,
      Object? vice,
      List<Object> members = const [],
    }) => {
      'groupId': id,
      'dayOfWeek': day,
      'timeSlot': 'SLOT_13_15',
      'label': '$day 조',
      'leader': leader,
      'viceLeader': vice,
      'members': members,
    };

    test('다른 조 소속인 조장도 이름이 보이고, 그 조에는 일반 조원으로 나온다. 인원은 members만 센다', () {
      final d = buildMemberRoster([
        group(1, 'MON', leader: person('최임원', me: true)),
        group(2, 'TUE', members: [person('최임원', position: 'MEMBER', me: true)]),
      ]);
      expect(d.columns[0].leader!.shownName, '최임원');
      expect(d.columns[0].leader!.isMe, isTrue);
      expect(d.columns[0].total, 0);
      expect(d.columns[0].isMine, isFalse, reason: '조장이어도 내 조는 소속된 조이다');
      expect(d.columns[1].members.single.name, '최임원');
      expect(d.columns[1].isMine, isTrue);
      expect(d.totalCount, 1);
    });

    test('같은 조의 조장과 부조장은 조원 칸에 또 나오지 않고, 이름이 같은 조원은 남는다 (직책으로 뺀다)', () {
      final d = buildMemberRoster([
        group(
          1,
          'MON',
          leader: person('김민준'),
          vice: person('이임원', distinct: '키 큰'),
          members: [
            person('김민준', position: 'LEADER'),
            person('이임원', position: 'VICE_LEADER', distinct: '키 큰'),
            person('김민준', position: 'MEMBER'),
          ],
        ),
      ]);
      final c = d.columns.single;
      expect(c.members.map((p) => p.name), ['김민준']);
      expect(c.vice!.shownName, '이임원 (키 큰)');
      expect(c.total, 3);
    });

    test('null이면 "미지정"', () {
      final c = buildMemberRoster([group(1, 'MON')]).columns.single;
      expect(c.leader!.shownName, '미지정');
      expect(c.vice!.shownName, '미지정');
    });
  });

  testWidgets('다른 조 소속인 조장은 이름만, 정하지 않은 자리는 "미지정"으로 보이고 읽힌다', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    expect(find.bySemanticsLabel('조장, 임원 라'), findsOneWidget);
    expect(find.bySemanticsLabel('조장, 미지정'), findsWidgets);
    expect(find.textContaining('이 조에 없어요'), findsNothing);
    expect(find.textContaining('소속'), findsNothing);
    handle.dispose();
  });

  for (final (role, user) in [
    ('부원', galleryMemberWithGroup),
    ('임원', galleryAdminWithGroup),
  ]) {
    testWidgets('$role: 내 정보 → 조 편성표 → 내 조가 화면 안에 보이고 글자로 표시된다 → 뒤로', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await start(tester, user: user);
      expect(http.count('/groups/roster'), 1);
      expect(inTable(RosterTable.myGroupLabel), findsOneWidget);
      expect(inTable(RosterTable.meLabel), findsOneWidget);
      for (final label in [RosterTable.myGroupLabel, RosterTable.meLabel]) {
        final rect = tester.getRect(inTable(label));
        expect(rect.left, greaterThanOrEqualTo(0), reason: label);
        expect(rect.right, lessThanOrEqualTo(390), reason: label);
      }
      expect(find.bySemanticsLabel('테스트, 나'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^내 조, 수 3-5시, ')), findsOneWidget);
      // 학번, 전화번호, 조 없음 열은 없다
      expect(find.textContaining('2026'), findsNothing);
      expect(inTable(noGroupTitle), findsNothing);
      await tester.tap(find.bySemanticsLabel('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(MemberRosterPage), findsNothing);
      handle.dispose();
    });
  }

  testWidgets('이름을 눌러도 아무 일이 없다 (임원도)', (tester) async {
    await start(tester, user: galleryAdminWithGroup);
    final requests = http.requests.length;
    expect(
      find.descendant(
        of: find.byType(RosterTable),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tester.tap(inTable('테스트'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberRosterPage), findsOneWidget);
    expect(http.requests.length, requests);
  });

  testWidgets('조가 없는 부원은 첫 조부터 보이고 "내 조"가 없다', (tester) async {
    groups = sampleMemberRoster();
    await start(tester, user: FakeAuthNotifier.fakeUser);
    expect(find.text(RosterTable.myGroupLabel), findsNothing);
    expect(find.text(RosterTable.meLabel), findsNothing);
    expect(tester.getRect(inTable('월 1-3시')).left, greaterThanOrEqualTo(0));
  });

  testWidgets('조가 하나도 없으면 안내한다', (tester) async {
    groups = [];
    await start(tester);
    expect(find.text('아직 만든 조가 없어요'), findsOneWidget);
  });

  testWidgets('받지 못하면 이유와 "다시 시도"가 있고, 다시 받으면 표가 보인다', (tester) async {
    fail = true;
    await start(tester);
    expect(find.text('조 편성표를 불러오지 못했어요'), findsOneWidget);
    fail = false;
    await tester.tap(find.widgetWithText(SmashButton, '다시 시도'));
    await tester.pumpAndSettle();
    expect(find.byType(RosterTable), findsOneWidget);
  });

  testWidgets('당겨서 새로고침하면 새 표가 보이고, 실패하면 보이던 표를 두고 알린다', (tester) async {
    await start(tester);
    Future<void> pull() async {
      await tester.fling(inTable('테스트'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
    }

    groups = sampleMemberRoster(mine: 5, perGroup: 0);
    await pull();
    expect(http.count('/groups/roster'), 2);
    expect(inTable('강하준'), findsNothing);
    fail = true;
    await pull();
    expect(http.count('/groups/roster'), 3);
    expect(inTable('테스트'), findsOneWidget);
    expect(find.textContaining('새로고침하지 못했어요'), findsOneWidget);
  });
}
