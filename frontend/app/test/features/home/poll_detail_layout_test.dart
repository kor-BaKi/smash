import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/page/poll_detail_page.dart';
import 'package:app/features/home/page/poll_widgets.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 투표 상세 아래쪽 단추의 순서와 간격 (실제 `routerProvider`, 진짜 PollNotifier, 가짜 서버):
/// [다시 투표] 8 [투표자 보기] 32 [투표 종료하기]. 역할 × 기명/익명 × 투표 전/후/바꾸는 중/마감을 모두 본다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late HttpClientAdapter original;
  late FakeHttpAdapter http;
  int? vote;
  bool anonymous = false;
  bool expired = false;
  bool ended = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    vote = null;
    anonymous = expired = ended = false;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  Map<String, Object?> poll() => {
    'id': 1,
    'title': 'MT 날짜 정하기',
    'description': null,
    'isAnonymous': anonymous,
    'isClosed': ended,
    'isExpired': expired || ended,
    'closedAt': '2026-12-20T14:00:00',
    'createdAt': '2026-12-01T10:00:00',
    'myVotedOptionId': vote,
    'options': [
      for (final (id, content) in [(10, '토요일'), (11, '일요일')])
        {
          'id': id,
          'content': content,
          'orderIndex': id - 10,
          'voteCount': 1,
          'voters': anonymous ? <String>[] : ['김하늘'],
          'voterDetails': [
            if (!anonymous) {'name': '김하늘', 'distinctName': null},
          ],
        },
    ],
  };

  Future<void> start(WidgetTester tester, UserInfo user) async {
    http = FakeHttpAdapter((o) async {
      ResponseBody ok(Object? data) =>
          jsonResponse(200, {'success': true, 'data': data});
      if (o.path.endsWith('/polls/1/vote')) {
        vote = o.method == 'DELETE' ? null : (o.data as Map)['optionId'] as int;
        return ok(poll());
      }
      if (o.path.endsWith('/polls/1/close')) {
        ended = true;
        return ok(poll());
      }
      if (o.path.endsWith('/polls/1')) return ok(poll());
      if (o.path.endsWith('/polls')) return ok([poll()]);
      return jsonResponse(404);
    });
    ApiClient.instance.httpClientAdapter = http;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(initial: AuthState(user: user)),
          ),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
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
    await tester.tap(find.bySemanticsLabel('투표 전체 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MT 날짜 정하기').last);
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailPage), findsOneWidget);
  }

  Finder button(String label) => find.descendant(
    of: find.byType(PollDetailPage),
    matching: label == '투표 종료하기'
        ? find.byType(PollCloseButton)
        : find.widgetWithText(SmashButton, label),
  );

  /// 두 요소 사이의 세로 간격
  double gap(WidgetTester tester, Finder above, Finder below) =>
      tester.getRect(below).top - tester.getRect(above).bottom;

  /// 보이는 단추의 순서 (위에서 아래로)
  List<String> labels(WidgetTester tester) {
    final found = <(double, String)>[
      for (final label in ['다시 투표', '투표 바꾸기', '취소', '투표자 보기', '투표 종료하기'])
        if (button(label).evaluate().isNotEmpty)
          (tester.getRect(button(label)).top, label),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  for (final admin in [true, false]) {
    for (final secret in [false, true]) {
      final who = '${admin ? '임원' : '부원'}, ${secret ? '익명' : '기명'}';
      final close = [if (admin) '투표 종료하기'];
      final voters = [if (!secret) '투표자 보기'];

      Future<void> open(WidgetTester tester) {
        anonymous = secret;
        return start(
          tester,
          admin ? galleryAdminWithGroup : galleryMemberWithGroup,
        );
      }

      /// 이웃한 두 단추의 간격: 종료하기 앞은 32, 나머지는 8
      void expectGaps(WidgetTester tester) {
        final shown = labels(tester);
        for (var i = 1; i < shown.length; i++) {
          expect(
            gap(tester, button(shown[i - 1]), button(shown[i])),
            shown[i] == '투표 종료하기' ? 32 : 8,
            reason: '${shown[i - 1]}와 ${shown[i]} 사이',
          );
        }
        expect(find.text('임원 기능'), findsNothing);
      }

      testWidgets('$who: 투표 전', (tester) async {
        await open(tester);
        expect(labels(tester), [...voters, ...close]);
        expectGaps(tester);
        if (labels(tester).isNotEmpty) {
          final first = labels(tester).first;
          expect(
            gap(tester, find.byType(SmashPollOptionRow).last, button(first)),
            first == '투표 종료하기' ? 32 : 8,
          );
        }
      });

      testWidgets('$who: 투표 후 → 다시 고르는 중 → 취소', (tester) async {
        vote = 10;
        await open(tester);
        expect(labels(tester), ['다시 투표', ...voters, ...close]);
        expectGaps(tester);

        await tester.tap(button('다시 투표'));
        await tester.pumpAndSettle();
        expect(labels(tester), ['투표 바꾸기', '취소', ...voters]);
        expectGaps(tester);

        await tester.tap(button('취소'));
        await tester.pumpAndSettle();
        expect(labels(tester), ['다시 투표', ...voters, ...close]);
      });

      testWidgets('$who: 마감', (tester) async {
        vote = 10;
        expired = true;
        await open(tester);
        expect(labels(tester), voters);
        if (!secret) {
          expect(
            gap(tester, find.byType(SmashPollOptionRow).last, button('투표자 보기')),
            8,
          );
        }
      });
    }
  }

  testWidgets('임원: 다시 투표로 바꾼 뒤 종료 단추가 돌아오고, 확인 창을 거쳐 종료한다', (tester) async {
    vote = 10;
    await start(tester, galleryAdminWithGroup);
    await tester.tap(button('다시 투표'));
    await tester.pumpAndSettle();
    expect(button('투표 종료하기'), findsNothing);
    await tester.tap(find.widgetWithText(SmashPollOptionRow, '일요일'));
    await tester.pumpAndSettle();
    await tester.tap(button('투표 바꾸기'));
    await tester.pumpAndSettle();
    expect(vote, 11);
    expect(button('투표 종료하기'), findsOneWidget);

    await tester.tap(button('투표 종료하기'));
    await tester.pumpAndSettle();
    expect(ended, isFalse, reason: '확인하기 전에는 종료하지 않는다');
    await tester.tap(find.widgetWithText(SmashButton, '종료').last);
    await tester.pumpAndSettle();
    expect(ended, isTrue);
    expect(button('투표 종료하기'), findsNothing);
    expect(button('투표자 보기'), findsOneWidget);
  });
}
