import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/smash_theme.dart';
import '../../core/design/spacing.dart';
import '../../core/theme/app_theme.dart';
import '../../features/dues_member/dues_history_page.dart';
import '../../features/dues_member/dues_member_messages.dart';
import '../../features/dues_member/dues_member_models.dart';
import '../../features/dues_member/dues_member_remote.dart';
import '../../features/dues_member/dues_member_section.dart';
import '../../features/dues_member/dues_member_sheets.dart';
import '../../features/settlement/settlement_toss.dart';
import 'fake_my_dues.dart';
import 'screen_entry.dart';

/// 갤러리가 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class MyDuesPreset {
  const MyDuesPreset({this.tossFailed = false, this.sheetError});

  /// 화면이 열리면 "토스를 열 수 없어요" 안내를 띄운다
  final bool tossFailed;

  /// 화면이 열리면 "송금했어요" 확인 시트를 이 실패 문구와 함께 연다 (빈 문구면 오류 없이 연다)
  final String? sheetError;
}

final _preset = Provider<MyDuesPreset?>((ref) => null);

/// 홈의 회비 구역만 따로 띄우는 틀
class _DuesSectionHost extends ConsumerStatefulWidget {
  const _DuesSectionHost();

  @override
  ConsumerState<_DuesSectionHost> createState() => _DuesSectionHostState();
}

class _DuesSectionHostState extends ConsumerState<_DuesSectionHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final preset = ref.read(_preset);
      if (preset == null || !mounted) return;
      if (preset.tossFailed) {
        showSmashSnackBar(
          context,
          DuesMemberMessages.tossUnavailable,
          tone: SmashSnackTone.error,
        );
      }
      if (preset.sheetError != null) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        showDuesConfirmSheet(
          context,
          round: fakeDuesRound(),
          onConfirm: () async => null,
          initialError: preset.sheetError!.isEmpty ? null : preset.sheetError,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: SmashTheme.light(),
      child: const SmashScaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.symmetric(vertical: SmashSpacing.md),
          child: HomeDuesSection(),
        ),
      ),
    );
  }
}

List<Override> _o(FakeMyDuesRemote remote, {MyDuesPreset? preset}) => [
  myDuesRemoteProvider.overrideWithValue(remote),
  tossLauncherProvider.overrideWithValue((_) async => false),
  _preset.overrideWithValue(preset),
];

final myDuesCardScreenEntry = ScreenEntry(
  name: '회비 카드 (S13-A)',
  description:
      '홈의 "회비" 구역: 이번 회차의 금액, 기한(서버의 오늘 기준 D-day, 지나면 강조), 기간, 금액 풀이(금액이 맞을 때만), 내 조 계좌, 토스로 송금하기, 계좌번호 복사, 송금했어요(확인 시트). 계좌가 없으면 안내만, 은행 이름을 토스 값으로 못 바꾸면 토스 단추만 숨긴다. 갤러리는 서버에 쓰지 않고, 계좌는 가짜 값이다',
  path: '/home',
  builder: (_) => Theme(data: AppTheme.dark(), child: const _DuesSectionHost()),
  stubPaths: const ['/login'],
  states: [
    ScreenState(
      '미납 (아직 송금 전)',
      overrides: _o(FakeMyDuesRemote(rounds: [fakeDuesRound()])),
    ),
    ScreenState(
      '1차 (토스를 열었거나 복사함)',
      overrides: _o(
        FakeMyDuesRemote(rounds: [fakeDuesRound(level: MyDuesLevel.opened)]),
      ),
    ),
    ScreenState(
      '1차 + 기한 지남',
      overrides: _o(
        FakeMyDuesRemote(
          rounds: [fakeDuesRound(level: MyDuesLevel.opened, overdue: true)],
        ),
      ),
    ),
    ScreenState(
      '되돌려짐 (입금이 확인되지 않음)',
      overrides: _o(FakeMyDuesRemote(rounds: [fakeDuesRound(reverted: true)])),
    ),
    ScreenState(
      '계좌 없음 (조장이 아직 등록 전)',
      overrides: _o(FakeMyDuesRemote(rounds: [fakeDuesRound(account: null)])),
    ),
    ScreenState(
      '은행 이름을 토스 값으로 못 바꿈 (토스 단추 없음)',
      overrides: _o(
        FakeMyDuesRemote(
          rounds: [fakeDuesRound(account: fakeDuesAccountUnknownBank)],
        ),
      ),
    ),
    ScreenState(
      '회차 2개 (기한 빠른 것이 위)',
      overrides: _o(
        FakeMyDuesRemote(
          rounds: [
            fakeDuesRound(
              id: 2,
              name: '1월 회비',
              dueDate: DateTime(2026, 12, 30),
            ),
            fakeDuesRound(id: 1, level: MyDuesLevel.opened),
          ],
        ),
      ),
    ),
    ScreenState(
      '금액을 직접 고침 (풀이 없음)',
      overrides: _o(FakeMyDuesRemote(rounds: [fakeDuesRound(amount: 12000)])),
    ),
    ScreenState(
      '긴 이름과 큰 금액 (큰 글자에서 줄바꿈)',
      overrides: _o(
        FakeMyDuesRemote(
          rounds: [
            fakeDuesRound(
              name: '이번 학기 정기 활동 회비와 체육관 이용료 안내',
              baseFee: 15000,
              perSessionFee: 12000,
              sessionCount: 8,
              account: const MyDuesAccount(
                bankName: '가짜 상호 저축은행 중앙회 긴 이름',
                accountNumber: '000-0000-0000-0000-0000',
                accountHolder: '가나다라마바',
              ),
            ),
          ],
        ),
      ),
    ),
    ScreenState(
      '토스 열기 실패 (안내)',
      overrides: _o(
        FakeMyDuesRemote(rounds: [fakeDuesRound()]),
        preset: const MyDuesPreset(tossFailed: true),
      ),
    ),
    ScreenState(
      '송금했어요 확인 시트',
      overrides: _o(
        FakeMyDuesRemote(rounds: [fakeDuesRound()]),
        preset: const MyDuesPreset(sheetError: ''),
      ),
    ),
    ScreenState(
      '송금했어요 확인 시트: 확인하지 못함',
      overrides: _o(
        FakeMyDuesRemote(rounds: [fakeDuesRound()]),
        preset: const MyDuesPreset(
          sheetError: DuesMemberMessages.confirmFailed,
        ),
      ),
    ),
    ScreenState(
      '송금했어요 확인 시트: 됐는지 알 수 없음',
      overrides: _o(
        FakeMyDuesRemote(rounds: [fakeDuesRound()]),
        preset: const MyDuesPreset(
          sheetError: DuesMemberMessages.confirmUnknown,
        ),
      ),
    ),
  ],
);

final myDuesHistoryScreenEntry = ScreenEntry(
  name: '회비 내역 (S13-A)',
  description:
      '내 정보의 "회비 내역": 내가 대상인 회차를 최신순으로(서버가 최대 24개) 이름, 기간, 금액, 상태(확인됨, 확인 전, 미납)로 본다. 당겨서 새로고침, 비어 있음, 불러오는 중, 불러오기 실패(다시 시도)',
  path: '/my-dues-history',
  builder: (_) => Theme(data: AppTheme.dark(), child: const DuesHistoryPage()),
  states: [
    ScreenState(
      '여러 개 (미납, 확인 전, 확인됨)',
      overrides: [
        myDuesRemoteProvider.overrideWithValue(
          FakeMyDuesRemote(history: fakeDuesHistory()),
        ),
      ],
    ),
    ScreenState(
      '비어 있음',
      overrides: [myDuesRemoteProvider.overrideWithValue(FakeMyDuesRemote())],
    ),
    ScreenState(
      '불러오는 중',
      overrides: [
        myDuesRemoteProvider.overrideWithValue(
          FakeMyDuesRemote(hangHistory: true),
        ),
      ],
    ),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: [
        myDuesRemoteProvider.overrideWithValue(
          FakeMyDuesRemote(historyErrors: [Exception('network')]),
        ),
      ],
    ),
    ScreenState(
      '긴 회차 이름 (큰 글자에서 줄바꿈)',
      overrides: [
        myDuesRemoteProvider.overrideWithValue(
          FakeMyDuesRemote(
            history: [
              for (final i in fakeDuesHistory())
                MyDuesHistoryItem(
                  roundId: i.roundId,
                  name: '이번 학기 정기 활동 회비와 체육관 이용료 안내 ${i.roundId}',
                  startDate: i.startDate,
                  endDate: i.endDate,
                  dueDate: i.dueDate,
                  amount: 123000,
                  sessionCount: i.sessionCount,
                  level: i.level,
                ),
            ],
          ),
        ),
      ],
    ),
  ],
);
