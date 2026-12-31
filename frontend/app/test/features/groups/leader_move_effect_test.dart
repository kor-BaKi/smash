import 'dart:async';

import 'package:app/core/api/api_client.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_groups.dart';
import 'package:app/dev/screens/fake_members.dart';
import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/dues_member/dues_member_provider.dart';
import 'package:app/features/dues_member/dues_member_remote.dart';
import 'package:app/features/groups/group_detail_page.dart';
import 'package:app/features/groups/group_messages.dart';
import 'package:app/features/groups/groups_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/guarantee_revision.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/members/members_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 조장으로 지정하면서 조를 옮긴 뒤: 부원과 조를 다시 받고, 활동 횟수와 회비를 보이는 화면에 알린다
void main() {
  late HttpClientAdapter original;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => jsonResponse(200, {'success': true, 'data': null}),
    );
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  MembersState after(int userId, {bool moved = true, bool leader = true}) =>
      MembersState(
        phase: MembersPhase.ready,
        members: [
          MemberSummary(
            id: userId,
            name: '임원',
            studentNo: '1',
            status: 'ACTIVE',
            isAdmin: true,
            groupId: moved ? 3 : 5,
          ),
        ],
        groups: [
          MemberGroup(
            id: 3,
            label: '월 1-3시',
            leaderUserId: leader ? userId : null,
          ),
        ],
      );

  for (final (name, userId, moved, bumps, mine) in [
    ('다른 임원', 9, true, 1, 0),
    ('나 자신', galleryAdminWithGroup.id, true, 1, 1),
    ('옮겨지지 않음', galleryAdminWithGroup.id, false, 0, 0),
  ]) {
    test('$name: 횟수 신호 $bumps번, 내 정보와 내 회비 다시 받기 $mine번', () async {
      final auth = FakeAuthNotifier(
        initial: AuthState(user: galleryAdminWithGroup),
      );
      final members = FakeMembersNotifier(initial: after(userId, moved: moved));
      final dues = FakeMyDuesRemote();
      final c = ProviderContainer(
        overrides: [
          authProvider.overrideWith((r) => auth),
          membersProvider.overrideWith((r) => members),
          myDuesRemoteProvider.overrideWithValue(dues),
        ],
      );
      addTearDown(c.dispose);
      c.listen(myDuesProvider, (_, _) {});
      final r = await c
          .read(groupActionsProvider)
          .setLeaderAndMove(3, userId, vice: false);
      await Future<void>.delayed(Duration.zero);
      expect(r.ok, moved);
      expect(members.calls, ['refresh']);
      expect(c.read(guaranteeRevisionProvider), bumps);
      expect(auth.refreshUserCalls, mine);
      expect(c.read(myDuesProvider).loaded, mine == 1);
    });
  }

  testWidgets('저장하는 동안 시트를 닫아도 하나만 된 결과를 알린다', (tester) async {
    final gate = Completer<GroupActionResult>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          membersProvider.overrideWith(
            (r) => FakeMembersNotifier(
              initial: after(9, moved: false, leader: false),
            ),
          ),
          groupActionsProvider.overrideWithValue(_Slow(gate.future)),
        ],
        child: const MaterialApp(
          home: GroupDetailPage(
            groupId: 3,
            preset: GroupDetailPreset(
              openSheet: 'leader',
              pickedId: 9,
              submitOnOpen: true,
              moveOnOpen: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    Navigator.of(tester.element(find.byType(GroupDetailPage))).pop();
    await tester.pumpAndSettle();
    gate.complete(
      const GroupActionResult.partly(
        GroupErrorKind.failed,
        LeaderMoveDone.assigned,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('이 조로 옮기지 못했어요'), findsOneWidget);
  });
}

class _Slow extends FakeGroupActions {
  _Slow(this.wait);

  final Future<GroupActionResult> wait;

  @override
  Future<GroupActionResult> setLeaderAndMove(
    int groupId,
    int userId, {
    required bool vice,
  }) => wait;
}
