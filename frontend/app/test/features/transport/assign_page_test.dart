import 'dart:io';

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_transport_assign.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/transport/assign_model.dart';
import 'package:app/features/transport/assign_page.dart';
import 'package:app/features/transport/assign_provider.dart';
import 'package:app/features/transport/assign_sheets.dart';
import 'package:app/features/transport/assign_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

AssignPerson person(int id, String name, {String? no}) => AssignPerson(
  userId: id,
  name: name,
  studentNo: no ?? '20260${(100 + id).toString().padLeft(3, '0')}',
);

/// 임원(나) id 2와 함께 이동하는 후보 n명
List<AssignPerson> candidates([int n = 16]) => [
  person(2, '임원'),
  for (var i = 3; i < 2 + n; i++) person(i, '부원$i'),
];

AssignState ready({
  List<AssignPerson>? people,
  AssignPool? pool,
  List<List<int>> draft = const [[]],
  List<List<int>> server = const [],
  int active = 0,
  bool conflict = false,
  bool serverChanged = false,
  bool saving = false,
  List<AssignPerson> extra = const [],
  List<AssignActivity> activities = const [
    AssignActivity(
      activityId: 1,
      label: '목 1-3시',
      dateText: '12월 10일',
      isMine: true,
    ),
  ],
}) {
  final p = pool ?? AssignPool(candidates: people ?? candidates());
  return AssignState(
    phase: AssignPhase.ready,
    activities: activities,
    activityId: 1,
    pool: p,
    known: {
      for (final x in [...p.candidates, ...p.undecided, ...p.alone, ...extra])
        x.userId: x,
    },
    server: AssignDraft(server),
    draft: AssignDraft(draft),
    activeGroup: active,
    conflict: conflict,
    conflictMessage: conflict
        ? '정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.'
        : null,
    serverChanged: serverChanged,
    saving: saving,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  late FakeTransportAssignNotifier fake;

  Future<void> open(
    WidgetTester tester,
    AssignState state, {
    Size size = const Size(390, 1800),
    double scale = 1.0,
    Future<AssignSaveResult> Function(FakeTransportAssignNotifier)? onSave,
    Future<AssignResetResult> Function(FakeTransportAssignNotifier)? onReset,
    TransportAssignPreset? preset,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith(
            (r) => FakeAuthNotifier(
              initial: AuthState(
                user: UserInfo(
                  id: 2,
                  name: '임원',
                  role: 'ADMIN',
                  studentNo: '1',
                  groupId: 1,
                ),
              ),
            ),
          ),
          transportAssignProvider.overrideWith(
            (r) => fake = FakeTransportAssignNotifier(
              initial: state,
              onSave: onSave,
              onReset: onReset,
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => TransportAssignPage(preset: preset),
                    ),
                  ),
                  child: const Text('열기'),
                ),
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
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
  }

  Finder text(String t) => find.text(t);
  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder tile(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(AssignPersonTile),
  );
  Finder chip(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(AssignMemberChip),
  );

  Future<void> tapPerson(WidgetTester tester, String name) async {
    await tester.ensureVisible(tile(name));
    await tester.tap(tile(name));
    await tester.pump();
  }

  group('후보와 사람 줄', () {
    testWidgets('이름이 같으면 구분 이름을 보이고, 구분 이름이 없는 사람만 학번 끝 4자리를 보인다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          people: [
            person(2, '임원'),
            const AssignPerson(
              userId: 3,
              name: '김민준',
              distinctName: '키 큰',
              studentNo: '20260103',
            ),
            person(4, '김민준'),
          ],
        ),
      );
      expect(tile('김민준 (키 큰)'), findsOneWidget);
      expect(tile('김민준'), findsOneWidget);
      expect(text('학번 끝 0104'), findsOneWidget);
      expect(find.textContaining('0103'), findsNothing);
      expect(find.textContaining('0102'), findsNothing);
    });

    for (final today in [true, false]) {
      testWidgets(
        '${today ? '오늘' : '다른 날짜의'} 활동: 알림이 ${today ? '간다고 알린다' : '간다는 안내가 없다'}',
        (tester) async {
          await open(
            tester,
            ready(
              draft: const [
                [2],
              ],
              activities: [
                AssignActivity(
                  activityId: 1,
                  label: '목 1-3시',
                  isMine: true,
                  isToday: today,
                ),
              ],
            ),
          );
          expect(
            text(assignNotifiesText),
            today ? findsOneWidget : findsNothing,
          );
          await tester.tap(button('저장하기'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(SmashSheetFrame),
              matching: text(assignNotifiesText),
            ),
            today ? findsOneWidget : findsNothing,
          );
        },
      );
    }

    testWidgets('16명이 후보로 보이고 임원 본인은 "나"로 표시되며 이름이 겹치지 않으면 학번은 보이지 않는다', (
      tester,
    ) async {
      await open(tester, ready());
      expect(find.byType(AssignPersonTile), findsNWidgets(16));
      expect(
        find.descendant(of: tile('임원'), matching: text('나')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile('부원3'), matching: text('나')),
        findsNothing,
      );
      expect(
        find.descendant(of: tile('부원3'), matching: find.textContaining('학번')),
        findsNothing,
      );
      expect(text('남은 사람 16명'), findsWidgets);
      expect(text('배정 안 된 사람 16명'), findsOneWidget);
      expect(find.textContaining('0103'), findsNothing);
    });

    testWidgets(
      '이동 방법을 안 고른 사람은 따로 안내되고 후보 타일이 없다. 혼자 이동하는 사람은 호차에 넣지 않는다고만 알린다',
      (tester) async {
        await open(
          tester,
          ready(
            pool: AssignPool(
              candidates: [person(2, '임원'), person(3, '가가')],
              undecided: [person(4, '나나')],
              alone: [person(5, '다다'), person(6, '라라')],
            ),
          ),
        );
        expect(find.byType(AssignPersonTile), findsNWidgets(2));
        expect(text('이동 방법을 아직 고르지 않았어요 1명'), findsOneWidget);
        expect(find.textContaining('나나'), findsOneWidget);
        expect(tile('나나'), findsNothing);
        expect(
          find.textContaining('혼자 이동하는 사람 2명은 호차에 넣지 않아요.'),
          findsOneWidget,
        );
        expect(tile('다다'), findsNothing);
      },
    );

    testWidgets('후보가 없으면 안내한다', (tester) async {
      await open(tester, ready(pool: const AssignPool(alone: [])));
      expect(text('함께 이동하는 사람이 없어요'), findsWidgets);
    });
  });

  group('넣고 빼기', () {
    testWidgets('사람을 누르면 넣을 호차에 들어가고 배정 안 된 사람에서 빠지며 남은 사람이 줄어든다', (
      tester,
    ) async {
      await open(tester, ready());
      await tapPerson(tester, '부원3');
      expect(fake.state.draft.groups, [
        [3],
      ]);
      expect(tile('부원3'), findsNothing);
      expect(chip('부원3'), findsOneWidget);
      expect(text('남은 사람 15명'), findsWidgets);
      expect(text('1/4명'), findsOneWidget);
    });

    testWidgets('호차 안의 사람을 누르면 빠져서 다시 배정 안 된 사람이 된다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4],
          ],
        ),
      );
      await tester.tap(chip('부원3'));
      await tester.pump();
      expect(fake.state.draft.groups, [
        [4],
      ]);
      expect(tile('부원3'), findsOneWidget);
    });

    testWidgets('호차 카드를 누르면 넣을 호차가 바뀌고 사람이 그 호차에 들어간다', (tester) async {
      await open(tester, ready(draft: const [[], []]));
      expect(text('넣을 호차 1호차 (0/4명)'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^2호차, 0명')));
      await tester.pump();
      expect(fake.state.activeGroup, 1);
      expect(text('넣을 호차 2호차 (0/4명)'), findsOneWidget);
      await tapPerson(tester, '부원3');
      expect(fake.state.draft.groups, [
        [],
        [3],
      ]);
    });

    testWidgets('4명이 되면 가득 찼다고 아이콘과 글자로 알리고 넣을 호차가 다음 호차로 옮겨 간다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4, 5],
            [],
          ],
        ),
      );
      await tapPerson(tester, '부원6');
      expect(text('4/4명'), findsOneWidget);
      expect(text('가득 찼어요'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(fake.state.activeGroup, 1);
      expect(text('넣을 호차 2호차 (0/4명)'), findsOneWidget);
    });

    testWidgets('가득 찬 호차에 넣으려 하면(5번째) 들어가지 않고 이유를 알린다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4, 5, 6],
            [],
          ],
          active: 0,
        ),
      );
      await tapPerson(tester, '부원7');
      expect(fake.state.draft.groups, [
        [3, 4, 5, 6],
        <int>[],
      ]);
      expect(text('1호차는 이미 4명이에요. 다른 호차를 골라 주세요.'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
    });

    testWidgets('호차를 더하면 맨 뒤에 번호가 이어지고, 빈 호차만 지울 수 있다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
        ),
      );
      expect(
        button('호차 지우기'),
        findsNothing,
        reason: '사람이 있는 호차와 하나뿐인 호차는 지울 수 없다',
      );
      await tester.tap(button('호차 추가'));
      await tester.pump();
      expect(fake.state.draft.groupCount, 2);
      expect(text('2호차'), findsOneWidget);
      expect(button('호차 지우기'), findsOneWidget);
      await tester.tap(button('호차 지우기'));
      await tester.pump();
      expect(fake.state.draft.groupCount, 1);
    });

    testWidgets('남은 사람 순서대로 채우기', (tester) async {
      await open(tester, ready());
      await tester.ensureVisible(button('남은 사람 순서대로 채우기'));
      await tester.tap(button('남은 사람 순서대로 채우기'));
      await tester.pump();
      expect(fake.state.draft.groups.map((g) => g.length), [4, 4, 4, 4]);
      expect(text('모두 배정했어요'), findsWidgets);
      expect(button('남은 사람 순서대로 채우기'), findsNothing);
    });
  });

  group('저장하지 못하는 이유와 저장 확인', () {
    testWidgets('바뀐 것이 없으면 저장 단추가 막혀 있고 이유가 보인다', (tester) async {
      await open(tester, ready());
      expect(tester.widget<SmashButton>(button('저장하기')).onPressed, isNull);
      expect(text('바뀐 내용이 없어요.'), findsOneWidget);
    });

    testWidgets('빈 호차가 있으면 이유를 알리고 막는다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
            [],
          ],
        ),
      );
      expect(tester.widget<SmashButton>(button('저장하기')).onPressed, isNull);
      expect(text('빈 호차가 있어요. 사람을 넣거나 호차를 지워 주세요.'), findsOneWidget);
    });

    testWidgets('서버에 배정이 있는데 모두 비우면 배정된 사람이 없다고 알린다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [[]],
          server: const [
            [3, 4],
          ],
        ),
      );
      expect(text('배정된 사람이 없어요. 사람을 눌러 호차에 넣어 주세요.'), findsOneWidget);
    });

    testWidgets('저장하면 확인 시트가 호차별 인원과 배정 안 된 사람 경고, 알림이 가지 않는다는 안내를 보인다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4, 5, 6],
            [7, 8],
          ],
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(text('이대로 저장할까요?'), findsOneWidget);
      expect(text('1호차'), findsWidgets);
      expect(text('4명'), findsWidgets);
      expect(text('2명'), findsWidgets);
      expect(text('배정 안 된 사람이 10명 있어요'), findsOneWidget);
      expect(text('기존 배정이 바뀌어요'), findsNothing, reason: '서버에 배정이 없었다');
      expect(find.textContaining('부원에게 알림은 가지 않아요'), findsOneWidget);
    });

    testWidgets('서버에 배정이 있었으면 "기존 배정이 바뀌어요"가 보이고, 응답이 바뀐 사람이 남았으면 경고한다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          pool: AssignPool(candidates: candidates(4)),
          server: const [
            [3, 4, 9],
          ],
          draft: const [
            [3, 4, 9, 2],
          ],
          extra: [person(9, '떠난이')],
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(text('기존 배정이 바뀌어요'), findsOneWidget);
      expect(text('응답이 바뀐 사람이나 탈퇴한 부원이 1명 있어요'), findsOneWidget);
    });

    testWidgets('모두 배정했으면 배정 안 된 사람 경고가 없다', (tester) async {
      await open(
        tester,
        ready(
          pool: AssignPool(candidates: candidates(4)),
          draft: const [
            [2, 3, 4, 5],
          ],
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('배정 안 된 사람이'), findsNothing);
    });

    testWidgets('돌아가기를 누르면 저장하지 않고 배정이 그대로이다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4],
          ],
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('돌아가기'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.saveCalls, isEmpty);
      expect(fake.state.draft.groups, [
        [3, 4],
      ]);
    });

    Future<void> saveWith(WidgetTester tester) async {
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('저장하기'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('저장하기를 확인하면 호차 순서와 멤버 id 목록 그대로 한 번 보낸다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4],
            [5],
          ],
        ),
      );
      await saveWith(tester);
      expect(fake.saveCalls.single, [
        [3, 4],
        [5],
      ]);
      expect(text('호차 배정을 저장했어요.'), findsOneWidget);
      expect(
        tester.widget<SmashButton>(button('저장하기')).onPressed,
        isNull,
        reason: '저장하고 나면 바뀐 것이 없다',
      );
    });

    for (final c in <(String, AssignSaveResult, String)>[
      (
        '서버에는 저장됨',
        AssignSaveResult.savedDespiteError,
        '응답이 늦었지만 서버를 다시 확인했어요. 배정이 저장돼 있어요.',
      ),
      (
        '저장되지 않음',
        AssignSaveResult.notSaved,
        '저장하지 못했어요. 서버의 배정은 그대로예요. 다시 저장해 주세요.',
      ),
      (
        '서버 확인도 못 함',
        AssignSaveResult.unverified,
        '저장하지 못했어요. 서버 상태를 확인하지 못했으니 당겨서 새로고침해 주세요.',
      ),
    ]) {
      testWidgets('저장 결과 안내: ${c.$1}', (tester) async {
        await open(
          tester,
          ready(
            draft: const [
              [3],
            ],
          ),
          onSave: (self) async => c.$2,
        );
        await saveWith(tester);
        expect(text(c.$3), findsOneWidget);
      });
    }

    testWidgets('서버가 값을 거절하면(400, 404) 서버 문구를 그대로 보여 준다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
        ),
        onSave: (self) async {
          self.setState(self.state.copyWith(lastMessage: '존재하지 않는 부원입니다.'));
          return AssignSaveResult.rejected;
        },
      );
      await saveWith(tester);
      expect(text('존재하지 않는 부원입니다.'), findsOneWidget);
    });

    testWidgets('정산이 있어서 막히면(409) 이유와 다음 행동을 안내하고 배정은 그대로 남는다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3, 4],
          ],
        ),
        onSave: (self) async {
          self.setState(
            self.state.copyWith(
              conflict: true,
              conflictMessage:
                  '정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에 바꿀 수 있어요.',
            ),
          );
          return AssignSaveResult.conflict;
        },
      );
      await saveWith(tester);
      expect(text('정산이 있어서 바꿀 수 없어요'), findsWidgets);
      expect(
        find.textContaining('결제자에게 정산 삭제를 요청한 뒤 다시 저장해 주세요'),
        findsWidgets,
      );
      expect(
        find.textContaining('정산이 등록된 호차가 있어서 바꿀 수 없어요. 결제자가 정산을 삭제한 뒤에'),
        findsWidgets,
      );
      await tester.tap(button('확인'));
      await tester.pumpAndSettle();
      // 안내 영역은 남고 내가 정한 배정도 그대로이다
      expect(find.byType(SmashInlineNotice), findsOneWidget);
      expect(fake.state.draft.groups, [
        [3, 4],
      ]);
      expect(find.byType(AssignMemberChip), findsNWidgets(2));
    });

    testWidgets('저장 중에는 사람, 호차, 저장 단추가 잠긴다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
          saving: true,
        ),
        settle: false,
      );
      expect(tester.widget<SmashButton>(button('저장하기')).isLoading, isTrue);
      expect(tester.widget<SmashButton>(button('저장하기')).onPressed, isNull);
      await tester.tap(tile('부원4'), warnIfMissed: false);
      await tester.pump();
      expect(fake.state.draft.groups, [
        [3],
      ]);
    });
  });

  group('응답이 바뀐 사람과 탈퇴한 회원', () {
    AssignState withStale() => ready(
      pool: AssignPool(candidates: candidates(4)),
      server: const [
        [2, 3, 9, 10],
      ],
      draft: const [
        [2, 3, 9, 10],
      ],
      extra: [
        person(9, '바뀐이'),
        const AssignPerson(userId: 10, name: AssignPerson.withdrawnName),
      ],
    );

    testWidgets('눈에 띄게 표시되고 안내 영역이 빼기를 권한다', (tester) async {
      await open(tester, withStale());
      expect(text('응답이 바뀐 사람'), findsOneWidget);
      expect(find.text('탈퇴한 부원'), findsOneWidget);
      expect(find.text('탈퇴했어요'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AssignMemberChip),
          matching: find.byIcon(Icons.warning_amber_outlined),
        ),
        findsNWidgets(2),
      );
      expect(text('호차에 응답이 바뀐 사람이 있어요'), findsOneWidget);
      // 후보인 사람에는 경고가 없다
      expect(
        find.descendant(
          of: chip('임원'),
          matching: find.byIcon(Icons.warning_amber_outlined),
        ),
        findsNothing,
      );
    });

    testWidgets('빼면 후보가 아니라서 배정 안 된 사람 목록에 나타나지 않는다', (tester) async {
      await open(tester, withStale());
      await tester.tap(chip('바뀐이'));
      await tester.pump();
      expect(fake.state.draft.groups, [
        [2, 3, 10],
      ]);
      expect(tile('바뀐이'), findsNothing, reason: '후보가 아니다');
    });

    testWidgets('그대로 두고 저장하려 하면 확인 시트가 경고한다', (tester) async {
      await open(
        tester,
        withStale().copyWith(
          draft: const AssignDraft([
            [2, 3, 9, 10],
            [4],
          ]),
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      expect(text('응답이 바뀐 사람이나 탈퇴한 부원이 2명 있어요'), findsOneWidget);
    });
  });

  group('초기화', () {
    testWidgets('서버에 배정이 없으면 초기화 단추가 없다', (tester) async {
      await open(tester, ready());
      expect(button('호차 배정 전체 초기화'), findsNothing);
    });

    testWidgets('확인창이 되돌릴 수 없음과 부원 화면의 호차 표시가 사라진다는 점을 알리고, 취소하면 아무것도 하지 않는다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          server: const [
            [3, 4],
          ],
          draft: const [
            [3, 4],
          ],
        ),
      );
      await tester.ensureVisible(button('호차 배정 전체 초기화'));
      await tester.tap(button('호차 배정 전체 초기화'));
      await tester.pumpAndSettle();
      expect(text('호차 배정을 모두 지울까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsOneWidget);
      expect(find.textContaining('부원 화면의 호차 표시도 사라져요'), findsOneWidget);
      await tester.tap(button('취소'));
      await tester.pumpAndSettle();
      expect(fake.resetCalls, 0);
    });

    testWidgets('저장하지 않은 변경이 있으면 확인창이 함께 사라진다고 알린다', (tester) async {
      await open(
        tester,
        ready(
          server: const [
            [3, 4],
          ],
          draft: const [
            [3, 4, 5],
          ],
        ),
      );
      await tester.ensureVisible(button('호차 배정 전체 초기화'));
      await tester.tap(button('호차 배정 전체 초기화'));
      await tester.pumpAndSettle();
      expect(find.textContaining('저장하지 않은 변경도 함께 사라져요'), findsOneWidget);
    });

    testWidgets('확인하면 초기화하고 안내한다', (tester) async {
      await open(
        tester,
        ready(
          server: const [
            [3, 4],
          ],
          draft: const [
            [3, 4],
          ],
        ),
      );
      await tester.ensureVisible(button('호차 배정 전체 초기화'));
      await tester.tap(button('호차 배정 전체 초기화'));
      await tester.pumpAndSettle();
      await tester.tap(button('모두 지우기'));
      await tester.pumpAndSettle();
      expect(fake.resetCalls, 1);
      expect(text('호차 배정을 모두 지웠어요.'), findsOneWidget);
      expect(button('호차 배정 전체 초기화'), findsNothing);
    });

    testWidgets('초기화도 정산 때문에 막히면(409) 안내한다', (tester) async {
      await open(
        tester,
        ready(
          server: const [
            [3, 4],
          ],
          draft: const [
            [3, 4],
          ],
        ),
        onReset: (self) async {
          self.setState(
            self.state.copyWith(
              conflict: true,
              conflictMessage: '정산이 등록된 호차가 있어서 바꿀 수 없어요.',
            ),
          );
          return AssignResetResult.conflict;
        },
      );
      await tester.ensureVisible(button('호차 배정 전체 초기화'));
      await tester.tap(button('호차 배정 전체 초기화'));
      await tester.pumpAndSettle();
      await tester.tap(button('모두 지우기'));
      await tester.pumpAndSettle();
      expect(text('정산이 있어서 바꿀 수 없어요'), findsWidgets);
      expect(fake.state.draft.groups, [
        [3, 4],
      ]);
    });
  });

  group('나가기 보호', () {
    testWidgets('저장하지 않은 변경이 있으면 뒤로 가기에서 확인을 받고, 계속하면 남는다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
        ),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(text('나갈까요?'), findsOneWidget);
      expect(find.textContaining('저장하지 않은 배정이 사라져요'), findsOneWidget);
      await tester.tap(button('계속 배정하기'));
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(button('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsNothing);
    });

    testWidgets('바뀐 것이 없으면 확인 없이 나간다', (tester) async {
      await open(tester, ready());
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsNothing);
      expect(text('나갈까요?'), findsNothing);
    });

    testWidgets('저장하고 나면 확인 없이 나간다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
        ),
      );
      await tester.tap(button('저장하기'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SmashSheetFrame),
          matching: button('저장하기'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsNothing);
      expect(text('나갈까요?'), findsNothing);
    });

    testWidgets('저장 중에는 나갈 수 없고 안내만 보인다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
          saving: true,
        ),
        settle: false,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(TransportAssignPage), findsOneWidget);
      expect(text('배정을 저장하는 중이에요. 잠시만 기다려 주세요.'), findsOneWidget);
    });
  });

  group('활동 고르기와 상태 안내', () {
    testWidgets('활동 이름이 보이고, 오늘 활동이 둘이면 고를 수 있으며 변경이 있으면 확인을 받는다', (
      tester,
    ) async {
      await open(
        tester,
        ready(
          draft: const [
            [3],
          ],
          activities: const [
            AssignActivity(
              activityId: 1,
              label: '목 1-3시',
              dateText: '12월 10일',
              isMine: true,
            ),
            AssignActivity(activityId: 2, label: '목 3-5시', dateText: '12월 10일'),
          ],
        ),
      );
      expect(text('12월 10일 목 1-3시'), findsOneWidget);
      await tester.tap(find.widgetWithText(SmashChip, '목 3-5시'));
      await tester.pumpAndSettle();
      expect(text('다른 활동으로 바꿀까요?'), findsOneWidget);
      await tester.tap(button('계속 배정하기'));
      await tester.pumpAndSettle();
      expect(fake.selectActivityCalls, isEmpty);
      await tester.tap(find.widgetWithText(SmashChip, '목 3-5시'));
      await tester.pumpAndSettle();
      await tester.tap(button('바꾸기'));
      await tester.pumpAndSettle();
      expect(fake.selectActivityCalls, [2]);
    });

    testWidgets('오늘 활동이 없으면 안내하고 다시 확인할 수 있다', (tester) async {
      await open(tester, const AssignState(phase: AssignPhase.noActivity));
      expect(text('오늘은 활동이 없어요'), findsOneWidget);
      await tester.tap(button('다시 확인'));
      await tester.pump();
      expect(fake.retryCalls, 1);
    });

    testWidgets('불러오지 못하면 다시 시도할 수 있고, 활동이 없으면(404) 돌아가기가 있다', (tester) async {
      await open(
        tester,
        AssignState(phase: AssignPhase.failed, loadError: Exception('x')),
      );
      expect(text('호차 배정을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(button('다시 시도'));
      await tester.pump();
      expect(fake.retryCalls, 1);

      await open(tester, const AssignState(phase: AssignPhase.gone));
      expect(text('활동을 찾을 수 없어요'), findsOneWidget);
      await tester.tap(button('돌아가기'));
      await tester.pumpAndSettle();
      expect(find.byType(TransportAssignPage), findsNothing);
    });

    testWidgets('열 때 한 번 불러오고, 당겨서 새로고침하면 다시 받는다', (tester) async {
      await open(tester, ready());
      expect(fake.loadCalls, hasLength(1));
      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(fake.refreshCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('앱이 돌아오면 다시 받는다', (tester) async {
      await open(tester, ready());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.refreshCalls, 1);
    });

    testWidgets('서버의 배정이 다른 곳에서 바뀌었다고 알리고 서버 배정으로 바꿀 수 있다', (tester) async {
      await open(
        tester,
        ready(
          server: const [
            [3],
          ],
          draft: const [
            [3, 4],
          ],
          serverChanged: true,
        ),
      );
      expect(text('다른 곳에서 배정이 바뀌었어요'), findsOneWidget);
      expect(fake.state.draft.groups, [
        [3, 4],
      ]);
    });
  });

  group('스크린리더와 큰 글자', () {
    testWidgets('호차 카드는 번호, 인원, 가득 참, 넣을 호차 여부를 읽고 사람은 배정 상태와 누르면 되는 일을 읽는다', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        ready(
          draft: const [
            [3, 4, 5, 6],
            [7],
          ],
          active: 1,
        ),
      );
      expect(
        find.bySemanticsLabel('1호차, 4명, 최대 4명, 가득 찼어요, 누르면 사람을 넣을 호차로 골라요'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('2호차, 1명, 최대 4명, 지금 사람을 넣을 호차예요'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('임원, 나, 배정 안 됨. 누르면 2호차에 넣어요'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('부원3, 1호차. 누르면 호차에서 빼요'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('글자 2.0배, 폭 320에서도 넘치지 않는다', (tester) async {
      await open(
        tester,
        ready(
          draft: const [
            [2, 3, 4, 5],
            [6],
          ],
        ),
        size: const Size(320, 900),
        scale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('디자인 규칙 (소스 확인)', () {
    final files = Directory(
      'lib/features/transport',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));

    test('호차 화면은 투표 청록과 성공 초록을 쓰지 않는다', () {
      for (final f in files) {
        final source = f.readAsStringSync();
        for (final banned in [
          'SmashColors.poll',
          'SmashColors.pollTint',
          'SmashColors.pollBar',
          'SmashColors.success',
          'SmashColors.successBg',
          'SmashBadgeTone.success',
          'SmashBadgeTone.poll',
          'SmashNoticeTone.success',
          'SmashSnackTone.success',
        ]) {
          expect(
            source.contains(banned),
            isFalse,
            reason: '${f.path}: $banned',
          );
        }
      }
    });

    test('SUITE가 못 그리는 글자와 이모지가 없다', () {
      final glyphs = RegExp('[–—•～✔✕›‹▾]|[\u{1F000}-\u{1FFFF}]', unicode: true);
      for (final f in files) {
        expect(glyphs.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
      }
    });

    test('서버 호출 경로는 기존 API 함수를 그대로 쓴다 (새 경로가 없다)', () {
      final provider = File(
        'lib/features/transport/assign_provider.dart',
      ).readAsStringSync();
      expect(provider.contains("'/admin"), isFalse);
      expect(provider.contains('ApiClient'), isFalse);
      expect(provider, contains('TransportApi.assign('));
      expect(provider, contains('TransportApi.reset('));
      expect(provider, contains('TransportApi.getGroups('));
      expect(provider, contains('ActivityApi.getParticipants('));
      expect(provider, contains('ActivityApi.getTodayActivities('));
    });
  });
}
