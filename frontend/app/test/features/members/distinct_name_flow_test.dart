import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/groups/roster_page.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/poll_provider.dart';
import 'package:app/features/members/member_detail_page.dart';
import 'package:app/features/members/member_messages.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/member_sheets.dart';
import 'package:app/features/members/members_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 구분 이름을 정하는 흐름 (실제 `routerProvider`, 진짜 부원 notifier, 상태를 가진 가짜 서버):
/// 부원 관리의 안내 → 그 부원들만 보기 → 상세에서 정하기(겹치면 안내) → 목록과 조 편성표에 반영 → 고치기와 지우기
void main() {
  setUpAll(loadPretendard);

  late HttpClientAdapter original;
  late FakeHttpAdapter http;

  /// 서버가 가진 부원: id → (이름, 정한 구분 이름)
  late Map<int, (String, String?)> members;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    members = {
      2: ('임원', null),
      3: ('강하준', null),
      4: ('김민준', '키 큰'),
      5: ('김민준', null),
    };
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  bool same(int id) =>
      members.values.where((m) => m.$1 == members[id]!.$1).length > 1;

  Map<String, Object?> json(int id, {bool detail = false}) => {
    'id': id,
    'name': members[id]!.$1,
    'distinctName': same(id) ? members[id]!.$2 : null,
    'hasSameName': same(id),
    'studentNo': '202610200$id',
    'status': 'ACTIVE',
    'role': id == 2 ? 'ADMIN' : 'MEMBER',
    'groupId': 1,
    if (detail) ...{
      'savedDistinctName': members[id]!.$2,
      'department': '디지털보안학과',
      'phone': null,
      'notes': <Object>[],
    },
  };

  Future<ResponseBody> server(RequestOptions o) async {
    ResponseBody ok(Object? data) =>
        jsonResponse(200, {'success': true, 'data': data});
    final path = o.path.split('/api/v1').last;
    final distinct = RegExp(
      r'^/admin/members/(\d+)/distinct-name$',
    ).firstMatch(path);
    if (distinct != null) {
      final id = int.parse(distinct.group(1)!);
      final (name, _) = members[id]!;
      if (o.method == 'DELETE') {
        members[id] = (name, null);
        return ok(null);
      }
      final value = (o.data as Map)['distinctName'] as String;
      final taken = members.entries.any(
        (e) => e.key != id && e.value == (name, value),
      );
      if (taken) {
        return jsonResponse(409, {
          'success': false,
          'error': {'code': 'DUPLICATE_DISTINCT_NAME', 'message': '서버 문구'},
        });
      }
      members[id] = (name, value);
      return ok(null);
    }
    if (path == '/admin/members') {
      return ok([for (final id in members.keys) json(id)]);
    }
    final one = RegExp(r'^/admin/members/(\d+)$').firstMatch(path);
    if (one != null) return ok(json(int.parse(one.group(1)!), detail: true));
    if (path == '/groups' || path == '/admin/groups') {
      return ok([
        {
          'id': 1,
          'label': '월 1-3시',
          'dayOfWeek': 'MON',
          'timeSlot': 'SLOT_13_15',
          'leaderUserId': 2,
          'viceLeaderUserId': null,
        },
      ]);
    }
    return jsonResponse(500);
  }

  Finder text(String t) => find.text(t);
  Finder button(String label) => find.widgetWithText(SmashButton, label);

  Future<void> openMenu(WidgetTester tester, String label) async {
    final tile = find.widgetWithText(SmashMenuTile, label);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    http = FakeHttpAdapter(server);
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(user: galleryAdminWithGroup),
            ),
          ),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          pollProvider.overrideWith((r) => FakePollNotifier()),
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
    await tester.tap(find.bySemanticsLabel(RegExp('^운영, ')));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('뒤로').last);
    await tester.pumpAndSettle();
  }

  testWidgets('안내 → 그 부원만 보기 → 상세에서 정하기 → 목록과 조 편성표에 반영', (tester) async {
    await start(tester);
    await openMenu(tester, '부원 관리');
    expect(text('이름이 같은 부원 1명의 구분 이름을 정해 주세요'), findsOneWidget);
    expect(text('강하준'), findsOneWidget);
    expect(text('김민준 (키 큰)'), findsOneWidget);

    await tester.tap(text('이 부원들만 보기'));
    await tester.pumpAndSettle();
    expect(text('강하준'), findsNothing);
    expect(text('김민준 (키 큰)'), findsNothing, reason: '이미 정한 부원');
    await tester.tap(find.widgetWithText(SmashPanel, '김민준'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberDetailPage), findsOneWidget);
    expect(text(MemberMessages.distinctNameUnset), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('구분 이름 정하기'));
    await tester.pumpAndSettle();
    expect(text(MemberMessages.distinctNameNotice), findsOneWidget);
    expect(button('구분 이름 지우기'), findsNothing, reason: '지울 것이 없다');

    // 빈 값과 11자는 서버로 가지 않는다
    int puts() => http.requests.where((r) => r.method == 'PUT').length;
    await tester.tap(button('저장'));
    await tester.pumpAndSettle();
    expect(text(MemberMessages.distinctNameRequired), findsOneWidget);
    final field = find.descendant(
      of: find.byType(SmashSheetFrame),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, '가나다라마바사아자차카');
    await tester.tap(button('저장'));
    await tester.pumpAndSettle();
    expect(text(MemberMessages.distinctNameTooLong), findsOneWidget);
    expect(puts(), 0);

    // 이미 쓰는 구분 이름: 시트에 남아 알리고 입력은 그대로다
    await tester.enterText(field, '키 큰');
    await tester.tap(button('저장'));
    await tester.pumpAndSettle();
    expect(puts(), 1);
    expect(text(MemberMessages.distinctNameTaken), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '키 큰');

    await tester.enterText(field, ' 26학번 ');
    await tester.tap(button('저장'));
    await tester.pumpAndSettle();
    expect(http.requests.lastWhere((r) => r.method == 'PUT').data, {
      'distinctName': '26학번',
    });
    expect(text('구분 이름을 저장했어요.'), findsOneWidget);
    expect(text('김민준 (26학번)'), findsOneWidget);

    await back(tester);
    expect(find.byType(MembersPage), findsOneWidget);
    expect(find.textContaining('구분 이름을 정해 주세요'), findsNothing);
    expect(text('김민준 (26학번)'), findsOneWidget);
    expect(text('강하준'), findsOneWidget, reason: '정할 부원이 없으면 전체로 돌아온다');
    await back(tester);

    await openMenu(tester, '조 관리');
    await tester.tap(find.bySemanticsLabel('조 편성표 보기').last);
    await tester.pumpAndSettle();
    expect(find.byType(GroupRosterPage), findsOneWidget);
    expect(text('김민준 (26학번)'), findsOneWidget);
    expect(text('김민준 (키 큰)'), findsOneWidget);
  });

  testWidgets('정한 구분 이름을 지우면 DELETE를 보내고 안내가 다시 보인다', (tester) async {
    await start(tester);
    await openMenu(tester, '부원 관리');
    await tester.tap(find.widgetWithText(SmashPanel, '김민준 (키 큰)'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('구분 이름 고치기'));
    await tester.pumpAndSettle();
    await tester.tap(button('구분 이름 지우기'));
    await tester.pumpAndSettle();
    final sent = http.requests.lastWhere((r) => r.method == 'DELETE');
    expect(sent.path, endsWith('/admin/members/4/distinct-name'));
    expect(members[4], ('김민준', null));
    expect(text('구분 이름을 지웠어요.'), findsOneWidget);
    await back(tester);
    expect(text('이름이 같은 부원 2명의 구분 이름을 정해 주세요'), findsOneWidget);
  });

  testWidgets('이름이 겹치지 않는 부원에게는 "구분 이름" 항목이 없다', (tester) async {
    await start(tester);
    await openMenu(tester, '부원 관리');
    await tester.tap(find.widgetWithText(SmashPanel, '강하준'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberDetailPage), findsOneWidget);
    expect(text('구분 이름'), findsNothing);
  });

  testWidgets('지금은 겹치지 않아도 정한 값이 남아 있으면 항목이 있고, 화면의 이름에는 붙지 않는다', (
    tester,
  ) async {
    members.remove(5);
    await start(tester);
    await openMenu(tester, '부원 관리');
    expect(find.textContaining('구분 이름을 정해 주세요'), findsNothing);
    await tester.tap(find.widgetWithText(SmashPanel, '김민준'));
    await tester.pumpAndSettle();
    expect(text('구분 이름'), findsOneWidget);
    expect(text('키 큰'), findsOneWidget);
    expect(text(MemberMessages.distinctNameHidden), findsOneWidget);
    expect(find.textContaining('김민준 ('), findsNothing);
  });

  group('규칙', () {
    test('앞뒤 공백을 뺀 1~10자', () {
      expect(
        DistinctNameRules.error('  '),
        MemberMessages.distinctNameRequired,
      );
      expect(DistinctNameRules.error(' 가나다라마바사아자차 '), isNull);
      expect(
        DistinctNameRules.error('가나다라마바사아자차카'),
        MemberMessages.distinctNameTooLong,
      );
    });

    test('구분 이름이 필요한 부원: 이름이 겹치는데 정하지 않았을 때만', () {
      MemberSummary m({bool same = false, String? distinct}) => MemberSummary(
        id: 1,
        name: '김민준',
        distinctName: distinct,
        hasSameName: same,
        studentNo: '1',
        status: 'ACTIVE',
        isAdmin: false,
      );
      expect(m(same: true).needsDistinctName, isTrue);
      expect(m(same: true, distinct: '키 큰').needsDistinctName, isFalse);
      expect(m().needsDistinctName, isFalse);
    });
  });
}
