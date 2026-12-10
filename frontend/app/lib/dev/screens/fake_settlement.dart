import '../../features/settlement/settlement_math.dart';
import '../../features/settlement/settlement_model.dart';
import '../../features/settlement/settlement_provider.dart';

/// 갤러리와 테스트가 쓰는 가짜 정산 상태. 서버를 건드리지 않는다.
///
/// - 시작 상태는 [initial]이다. 호출은 기록에 쌓이고, [onCreate], [onToggle], [onDelete]가 있으면 그 결과를 돌려준다
///   (실패나 진행 중 모습을 만들 때). 없으면 성공하고 상태가 서버처럼 바뀐다
/// - 등록 성공 때 만드는 정산은 [riders](결제자를 뺀 탑승자)와 [myUserId], [myName]으로 채운다
class FakeSettlementNotifier extends SettlementNotifier {
  FakeSettlementNotifier(
    super.key, {
    SettlementState initial = const SettlementState(),
    this.riders = const [],
    this.myUserId = 1,
    this.myName = '테스트',
    this.people = 4,
    this.onCreate,
    this.onToggle,
    this.onDelete,
    this.onLoad,
  }) {
    state = initial;
  }

  final List<SettlementPayment> riders;
  final int myUserId;
  final String myName;
  final int people;

  Future<SettlementCreateResult> Function(
    FakeSettlementNotifier self,
    SettlementInput input,
  )?
  onCreate;
  Future<SettlementToggleResult> Function(
    FakeSettlementNotifier self,
    int userId,
  )?
  onToggle;
  Future<SettlementDeleteResult> Function(FakeSettlementNotifier self)?
  onDelete;
  Future<void> Function(FakeSettlementNotifier self, bool silent)? onLoad;

  final List<bool> loadCalls = [];
  final List<SettlementInput> createCalls = [];
  final List<int> toggleCalls = [];
  int deleteCalls = 0;

  /// 화면 밖에서 서버 값이 바뀐 것처럼 상태를 바꾼다
  void setState(SettlementState next) => state = next;

  @override
  Future<bool> load({bool silent = false}) async {
    loadCalls.add(silent);
    await onLoad?.call(this, silent);
    return true;
  }

  @override
  Future<SettlementCreateResult> create(SettlementInput input) async {
    createCalls.add(input);
    if (state.submitting) return SettlementCreateResult.busy;
    if (onCreate != null) return onCreate!(this, input);
    state = state.copyWith(
      phase: SettlementPhase.ready,
      info: SettlementInfo(
        id: 100,
        payerName: myName,
        payerUserId: myUserId,
        totalAmount: input.totalAmount,
        amountPerPerson: SettlementMath.perPerson(input.totalAmount, people),
        accountBank: input.bank,
        accountNumber: input.account,
        payments: riders,
      ),
    );
    return SettlementCreateResult.created;
  }

  @override
  Future<SettlementToggleResult> togglePayment(int userId) async {
    toggleCalls.add(userId);
    if (state.busyUserIds.contains(userId)) {
      return SettlementToggleResult.ignored;
    }
    if (onToggle != null) return onToggle!(this, userId);
    final info = state.info;
    if (info == null) return SettlementToggleResult.ignored;
    state = state.copyWith(
      info: info.withPayments([
        for (final p in info.payments)
          if (p.userId == userId)
            p.isPaid
                ? p.copyWith(isPaid: false, clearPaidAt: true)
                : p.copyWith(isPaid: true, paidAt: '2026-12-09T14:30')
          else
            p,
      ]),
    );
    return SettlementToggleResult.done;
  }

  @override
  Future<SettlementDeleteResult> delete() async {
    deleteCalls++;
    if (onDelete != null) return onDelete!(this);
    state = state.copyWith(phase: SettlementPhase.none, clearInfo: true);
    return SettlementDeleteResult.deleted;
  }
}
