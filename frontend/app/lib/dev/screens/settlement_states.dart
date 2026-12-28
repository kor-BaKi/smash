import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/model/transport_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/home/provider/transport_provider.dart';
import '../../features/settlement/settlement_create_form.dart';
import '../../features/settlement/settlement_model.dart';
import '../../features/settlement/settlement_page.dart';
import '../../features/settlement/settlement_provider.dart';
import '../../features/settlement/settlement_toss.dart';
import 'fake_activity.dart';
import 'fake_auth.dart';
import 'fake_settlement.dart';
import 'home_tab_states.dart';
import 'fake_names.dart';
import 'screen_entry.dart';

/// 갤러리의 활동과 호차: 2호차, 탑승자 4명 (테스트, 김하늘, 박바다, 이구름)
const _activityId = 1;
const _groupId = 1;

TransportGroupInfo _group({int people = 4}) => TransportGroupInfo(
  groupId: _groupId,
  groupNumber: 2,
  members: [
    TransportMemberInfo(userId: 1, name: '테스트'),
    TransportMemberInfo(userId: 3, name: '김하늘'),
    TransportMemberInfo(userId: 4, name: '박바다'),
    TransportMemberInfo(userId: 5, name: '이구름'),
  ].take(people).toList(),
);

final _presetProvider = Provider<SettlementPagePreset?>((ref) => null);

SettlementPayment _rider(int id, String name, {bool paid = false}) =>
    SettlementPayment(
      userId: id,
      userName: name,
      isPaid: paid,
      paidAt: paid ? '2026-12-09T14:30' : null,
    );

/// 내가 결제자(테스트)인 정산: 김하늘, 박바다, 이구름이 송금한다
SettlementInfo _payerInfo({int paidCount = 0}) => SettlementInfo(
  id: 7,
  payerName: '테스트',
  payerUserId: 1,
  totalAmount: 12000,
  amountPerPerson: 3000,
  accountBank: '국민은행',
  accountNumber: '123456-01-234567',
  payments: [
    _rider(3, '김하늘', paid: paidCount >= 1),
    _rider(4, '박바다', paid: paidCount >= 2),
    _rider(5, '이구름', paid: paidCount >= 3),
  ],
);

/// 내가 탑승자(테스트)인 정산: 결제자는 김하늘, 다른 탑승자 박바다와 이구름도 있다
SettlementInfo _riderInfo({
  bool confirmed = false,
  String bank = '국민은행',
  String number = '123456-01-234567',
}) => SettlementInfo(
  id: 8,
  payerName: '김하늘',
  payerUserId: 3,
  totalAmount: 12000,
  amountPerPerson: 3000,
  accountBank: bank,
  accountNumber: number,
  payments: [
    _rider(1, '테스트', paid: confirmed),
    _rider(4, '박바다', paid: true),
    _rider(5, '이구름'),
  ],
);

List<Override> _overrides({
  required SettlementState state,
  UserInfo? user,
  List<TransportGroupInfo>? groups,
  SettlementPagePreset? preset,
  int people = 4,
  Future<SettlementCreateResult> Function(
    FakeSettlementNotifier,
    SettlementInput,
  )?
  onCreate,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(
      initial: AuthState(user: user ?? galleryMemberWithGroup),
    ),
  ),
  transportByActivityProvider.overrideWith(
    (ref, id) => FakeTransportNotifier(groups ?? [_group(people: people)]),
  ),
  settlementProvider.overrideWith(
    (ref, key) => FakeSettlementNotifier(
      key,
      initial: state,
      people: people,
      onCreate: onCreate,
      riders: [
        for (final m in _group(people: people).members)
          if (m.userId != 1) _rider(m.userId, m.name),
      ],
    ),
  ),
  _presetProvider.overrideWithValue(preset),
];

const _none = SettlementState(phase: SettlementPhase.none);

final settlementScreenEntry = ScreenEntry(
  name: '택시 정산 (S3c)',
  description:
      '활동과 호차 기준의 정산 하나. 내 역할과 정산 유무에 따라 정산 시작하기(등록), 결제자 화면(받을 금액, 탑승자별 확인, 내 계좌, 정산 삭제), 탑승자 화면("OOO님께 N원을 보내 주세요", 토스로 송금하기와 계좌 복사, 내 확인 상태)이 된다. 다른 탑승자의 이름별 납부 여부는 탑승자에게 보이지 않는다',
  path: '/settlement',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) => SettlementPage(
        activityId: _activityId,
        groupId: _groupId,
        preset: ref.watch(_presetProvider),
      ),
    ),
  ),
  states: [
    // ---------------------------------------------------- 정산 시작하기 (정산 없음)
    ScreenState('정산 시작하기: 빈 입력', overrides: _overrides(state: _none)),
    ScreenState(
      '정산 시작하기: 입력 중 (1인당 3,000원)',
      overrides: _overrides(
        state: _none,
        preset: const SettlementPagePreset(
          total: '12,000',
          bank: '국민은행',
          account: '123456-01-234567',
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 나누어떨어지지 않는 금액 (3명, 내림 안내)',
      overrides: _overrides(
        state: _none,
        people: 3,
        preset: const SettlementPagePreset(
          total: '10,000',
          bank: '신한은행',
          account: '110-123-456789',
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 직접 입력한 은행, 알림 끔',
      overrides: _overrides(
        state: _none,
        preset: const SettlementPagePreset(
          total: '8,400',
          bank: '새마을금고',
          customBank: true,
          account: '9003-2000-1234',
          notify: false,
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 입력 오류 (총액 0원, 은행 없음, 계좌번호 짧음)',
      overrides: _overrides(
        state: _none,
        preset: const SettlementPagePreset(
          total: '0',
          account: '12',
          submitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 등록 확인 시트 (알림 켬)',
      overrides: _overrides(
        state: _none,
        preset: const SettlementPagePreset(
          total: '12,000',
          bank: '국민은행',
          account: '123456-01-234567',
          openConfirm: true,
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 등록 확인 시트 (나누어떨어지지 않음, 알림 끔)',
      overrides: _overrides(
        state: _none,
        people: 3,
        preset: const SettlementPagePreset(
          total: '10,000',
          bank: '신한은행',
          account: '110-123-456789',
          notify: false,
          openConfirm: true,
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 등록 중 (입력과 버튼이 잠김)',
      overrides: _overrides(
        state: const SettlementState(
          phase: SettlementPhase.none,
          submitting: true,
        ),
        preset: const SettlementPagePreset(
          total: '12,000',
          bank: '국민은행',
          account: '123456-01-234567',
        ),
      ),
    ),
    ScreenState(
      '정산 시작하기: 입력 중 나가려 하면 확인',
      overrides: _overrides(
        state: _none,
        preset: const SettlementPagePreset(
          total: '12,000',
          bank: '국민은행',
          account: '123456-01-234567',
          askLeaveOnOpen: true,
        ),
      ),
    ),
    // ---------------------------------------------------- 결제자
    ScreenState(
      '결제자: 확인 0명',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _payerInfo(),
        ),
      ),
    ),
    ScreenState(
      '결제자: 일부 확인 (3명 중 1명)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _payerInfo(paidCount: 1),
        ),
      ),
    ),
    ScreenState(
      '결제자: 모두 확인 (3명 중 3명)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _payerInfo(paidCount: 3),
        ),
      ),
    ),
    ScreenState(
      '결제자: 확인 요청 중 (박바다)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _payerInfo(paidCount: 1),
          busyUserIds: const {4},
        ),
      ),
    ),
    ScreenState(
      '결제자: 정산 삭제 확인',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _payerInfo(paidCount: 1),
        ),
        preset: const SettlementPagePreset(openDeleteConfirm: true),
      ),
    ),
    // ---------------------------------------------------- 탑승자
    ScreenState(
      '탑승자: 결제자가 확인하기 전',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _riderInfo(),
        ),
      ),
    ),
    ScreenState(
      '탑승자: 토스를 열 수 없음 (안내)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _riderInfo(),
        ),
        preset: const SettlementPagePreset(
          snack: SettlementToss.unavailableMessage,
        ),
      ),
    ),
    ScreenState(
      '탑승자: 확인됨',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _riderInfo(confirmed: true),
        ),
      ),
    ),
    ScreenState(
      '탑승자: 계좌 정보 없음 (탈퇴한 결제자)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _riderInfo(bank: '-', number: '-'),
        ),
      ),
    ),
    // ---------------------------------------------------- 오류와 불러오기
    ScreenState(
      '불러오는 중',
      overrides: _overrides(state: const SettlementState()),
    ),
    ScreenState(
      '오류: 이 호차의 탑승자가 아님 (403)',
      overrides: _overrides(
        state: const SettlementState(phase: SettlementPhase.forbidden),
      ),
    ),
    ScreenState(
      '오류: 호차를 찾을 수 없음',
      overrides: _overrides(state: _none, groups: const []),
    ),
    ScreenState(
      '오류: 정산을 불러오지 못함 (네트워크)',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/settlement'),
            type: DioExceptionType.connectionError,
          ),
        ),
      ),
    ),
    ScreenState(
      '오류: 이미 등록돼 있어서(409) 등록된 정산을 보여 줌',
      overrides: _overrides(
        state: SettlementState(
          phase: SettlementPhase.ready,
          info: _riderInfo(),
        ),
        preset: const SettlementPagePreset(
          snack: '이미 정산이 등록됐어요. 등록된 정산을 보여 드려요.',
        ),
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 정산 시작하기의 탑승자',
      overrides: _overrides(
        state: _none,
        people: 2,
        groups: [
          TransportGroupInfo(
            groupId: _groupId,
            groupNumber: 2,
            members: [
              TransportMemberInfo(userId: 1, name: '테스트'),
              TransportMemberInfo(
                userId: 3,
                name: galleryLongName,
                distinctName: galleryLongDistinct,
              ),
            ],
          ),
        ],
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 결제자 화면의 탑승자',
      overrides: _overrides(
        state: SettlementState(phase: SettlementPhase.ready, info: _longRider),
        people: 2,
      ),
    ),
    ScreenState(
      '$galleryDistinctLabel: 탑승자 화면의 결제자',
      overrides: _overrides(
        state: SettlementState(phase: SettlementPhase.ready, info: _longPayer),
        people: 2,
      ),
    ),
    ScreenState(
      '직접 눌러 보기 (가짜 서버: 등록, 확인, 삭제)',
      hint:
          '정산 시작하기에서 값을 넣고 등록하면 결제자 화면이 되고, 탑승자의 "확인했어요"와 "정산 삭제"를 눌러 볼 수 있어요',
      overrides: _overrides(state: _none),
    ),
  ],
);

const _longRider = SettlementInfo(
  id: 7,
  payerName: '테스트',
  payerUserId: 1,
  totalAmount: 6000,
  amountPerPerson: 3000,
  accountBank: '국민은행',
  accountNumber: '123456-01-234567',
  payments: [
    SettlementPayment(
      userId: 3,
      userName: galleryLongName,
      distinctName: galleryLongDistinct,
      isPaid: false,
    ),
  ],
);

const _longPayer = SettlementInfo(
  id: 8,
  payerName: galleryLongName,
  payerDistinctName: galleryLongDistinct,
  payerUserId: 3,
  totalAmount: 6000,
  amountPerPerson: 3000,
  accountBank: '국민은행',
  accountNumber: '123456-01-234567',
  payments: [SettlementPayment(userId: 1, userName: '테스트', isPaid: false)],
);
