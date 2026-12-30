import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';
import '../dues_member/dues_member_messages.dart' show myDuesDay;
import '../free_period_admin/free_period_models.dart';
import '../settlement/settlement_math.dart';
import 'dues_admin_models.dart';

/// 회비 관리의 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum DuesErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 400 INVALID_INPUT: 기간, 기한, 금액, 학기 규칙에 맞지 않는다
  invalid,

  /// 400인데 다시 받아 보니 회차가 이미 시작돼 있다 (기간을 바꾸거나 지울 수 없다)
  started,

  /// 400인데 다시 받아 보니 납부가 이미 시작돼 있다 (납부 시작일을 바꿀 수 없다)
  payStarted,

  /// 409 MEMBER_NOT_ACTIVE: 활동 중인 부원이 아니다
  notActive,

  /// 409 REMINDER_ALREADY_SENT: 오늘 같은 범위로 이미 알림을 보냈다
  alreadySent,

  /// 409 OVERLAPPING_PERIOD: 다른 회차와 겹친다
  overlap,

  /// 404 RESOURCE_NOT_FOUND: 회차나 조가 없다
  notFound,

  /// 그 밖의 서버 오류
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

DuesErrorKind duesErrorKindOf(Object? error) {
  if (error is! DioException) return DuesErrorKind.unknownOutcome;
  if (error.type != DioExceptionType.badResponse) {
    return DuesErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return DuesErrorKind.concurrent;
  final status = error.response?.statusCode;
  final code = ErrorMessages.codeOf(error);
  if (code == 'MEMBER_NOT_ACTIVE') return DuesErrorKind.notActive;
  if (code == 'REMINDER_ALREADY_SENT') return DuesErrorKind.alreadySent;
  if (code == 'OVERLAPPING_PERIOD' || status == 409) {
    return DuesErrorKind.overlap;
  }
  if (code == 'RESOURCE_NOT_FOUND' || status == 404) {
    return DuesErrorKind.notFound;
  }
  if (code == 'INVALID_INPUT' || status == 400) return DuesErrorKind.invalid;
  // 중간 서버(프록시)가 기다리다 끊은 것이라 요청은 처리됐을 수 있다
  if (status == 502 || status == 503 || status == 504) {
    return DuesErrorKind.unknownOutcome;
  }
  return DuesErrorKind.failed;
}

/// 어떤 쓰기였는가 (실패 문구가 다르다)
enum DuesOp { create, update, delete }

/// 회비 관리의 문구 (화면, 갤러리, 테스트가 같은 글자를 쓴다)
class DuesAdminMessages {
  const DuesAdminMessages._();

  static String won(int amount) => SettlementMath.won(amount);
  static String times(int n) => '$n회';

  // ---------------------------------------------------------- 첫 화면
  static const title = '회비 관리';
  static const createLabel = '회차 만들기';
  static const accountsLabel = '조 계좌';
  static const accountsDescription = '부원이 송금할 조별 계좌를 등록해요';
  static const sectionOngoing = '진행 중';
  static const sectionUpcoming = '예정';
  static const sectionPast = '지난 회차';
  static const emptyTitle = '아직 만든 회차가 없어요';
  static const emptyMessage = '회차를 만들면 납부 시작일부터 부원이 홈에서 회비를 확인해요.';
  static const loading = '회차를 불러오고 있어요';
  static const loadFailedTitle = '회차를 불러오지 못했어요';
  static const loadFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static String missingAccounts(int n) => '계좌를 등록하지 않은 조가 $n개 있어요.';
  static const openAccounts = '조 계좌 보기';
  static const dueLabel = '납부 기한';
  static const payStartLabel = '납부 시작일';
  static const payPeriodLabel = '납부 기간';

  /// 납부 기간의 상태 (활동 기간의 진행 중, 예정과 다른 말을 쓴다)
  static String payPhase(DuesPayPhase p) => switch (p) {
    DuesPayPhase.before => '납부 예정',
    DuesPayPhase.collecting => '걷는 중',
    DuesPayPhase.overdue => '기한 지남',
  };

  static String stage(DuesRoundStage s) => switch (s) {
    DuesRoundStage.ongoing => '활동 진행 중',
    DuesRoundStage.upcoming => '활동 예정',
    DuesRoundStage.past => '활동 끝남',
  };

  // ---------------------------------------------------------- 상세
  static const detailTitle = '회차 보기';
  static const detailLoading = '회차를 불러오고 있어요';
  static const detailGoneTitle = '없어진 회차예요';
  static const detailGoneMessage = '다른 임원이 지웠을 수 있어요. 목록에서 다시 확인해 주세요.';
  static const backToList = '목록으로';
  static const periodLabel = '활동 기간';
  static const amountsTitle = '요일별 금액';
  static const totalTitle = '전체 예상 회비';
  static String totalNote(int members) => '지금 조에 있는 부원 $members명으로 계산했어요.';
  static String checkedTotal(int count, int amount) =>
      '지금까지 $count명, ${won(amount)}을 체크했어요.';
  static const groupsTitle = '조별 현황';
  static const groupsNote = '체크한 인원과 금액이에요. 조를 누르면 부원을 확인해요.';
  static String groupCount(int checked, int members) => '$checked/$members명';
  static String groupAmount(int checked, int expected) =>
      '${won(checked)} / ${won(expected)}';
  static String groupSpoken(DuesGroupStatus g) =>
      '${g.label}, ${g.memberCount}명 중 ${g.checkedCount}명 체크, 예상 ${won(g.expected)} 중 ${won(g.checkedAmount)}';
  static const openCheck = '납부 확인하기';
  static const noTargets = '지금 조에 있는 부원이 없어요.';
  static const editLabel = '수정하기';
  static const deleteLabel = '삭제하기';
  static const startedNoDelete =
      '이미 시작한 회차는 지울 수 없어요. 이름, 납부 기한, 요일별 금액은 고칠 수 있어요.';
  static const amountRule = '같은 요일의 두 시간대는 금액이 같아요.';

  // ---------------------------------------------------------- 만들기와 수정
  static const createTitle = '회차 만들기';
  static const editTitle = '회차 수정';
  static const steps = ['기간', '자유활동', '금액'];
  static const nextLabel = '다음';
  static const prevLabel = '이전';

  static const nameLabel = '회차 이름';
  static const nameHelper = '부원에게 보이는 이름이에요.';
  static const nameRequired = '회차 이름을 입력해 주세요.';
  static const startLabel = '시작일';
  static const endLabel = '끝일';
  static const dueHelper = '이날까지 송금해 달라고 안내해요.';
  static const dateRequired = '날짜를 골라 주세요.';
  static const endBeforeStart = '끝일이 시작일보다 빨라요.';
  static const tooLong = '기간은 시작일부터 100일 뒤까지만 정할 수 있어요.';
  static const alreadyEnded = '이미 끝난 기간이에요. 끝일을 오늘이나 그 뒤로 골라 주세요.';
  static const payStartHelper = '이날부터 부원에게 보이고 알림이 가요.';
  static const payStartLocked = '납부가 이미 시작돼서 바꿀 수 없어요.';
  static const payStartInPast = '납부 시작일은 오늘이나 그 뒤로 골라 주세요.';
  static const payStartAfterDue = '납부 시작일이 납부 기한보다 늦어요.';
  static const dueInPast = '납부 기한은 오늘이나 그 뒤로 골라 주세요.';
  static const periodMeaning = '이 기간은 활동 보장 횟수와 이월을 세는 기준이기도 해요.';

  /// 시작일로 채우는 이름 ("12월 회비")
  static String defaultName(DateTime start) => '${start.month}월 회비';

  static const startsNow =
      '시작일이 오늘이거나 이미 지났어요. 만들면 바로 시작한 회차가 돼서 기간을 바꾸거나 지울 수 없어요.';
  static const overlapTitle = '다른 회차와 기간이 겹쳐요';
  static const overlapMessage = '겹치지 않게 날짜를 바꾸면 다음으로 갈 수 있어요.';
  static const gapTitle = '어느 회차에도 안 들어가는 활동일이 있어요';
  static String moreDays(int n) => '외 $n일';
  static const gapMessage = '바로 앞 회차와 이 회차 사이의 날이에요. 그대로 만들어도 돼요.';
  static const noSemesterTitle = '등록된 학기가 없어요';
  static const noSemesterMessage = '학기가 없으면 방학 날짜도 활동일로 세요. 학기를 먼저 등록하는 게 좋아요.';
  static const outsideTitle = '기간이 학기 밖이에요';
  static const outsideMessage =
      '회차는 등록된 학기 하나 안에 있어야 해요. 날짜를 바꾸거나 학기 일정을 확인해 주세요.';
  static const openSemesters = '학기 일정 보기';
  static const noDaysTitle = '이 기간에는 활동 요일이 없어요';
  static const noDaysMessage = '정규활동 요일이 켜져 있는지 확인해 주세요.';
  static const previewLoading = '활동일을 세고 있어요';
  static const previewFailedTitle = '활동일을 계산하지 못했어요';
  static const previewFailedMessage = '연결을 확인하고 다시 시도해 주세요.';

  static const freeQuestion = '이 기간의 자유활동이 모두 등록됐나요?';
  static const freeReason = '자유활동 날은 회비 횟수에서 빠져요. 빠뜨리면 금액이 더 많이 나와요.';
  static const freeListTitle = '등록된 자유활동';
  static const freeEmpty = '이 기간에 등록된 자유활동이 없어요.';
  static const openFreePeriods = '자유활동 기간 고치기';
  static const freeConfirm = '모두 등록했어요';

  static const baseFeeLabel = '기본 행사비 (원)';
  static const perFeeLabel = '1회 체육관비 (원)';
  static const feeRequired = '금액을 입력해 주세요.';
  static const feeTooBig = '1,000,000원 이하로 입력해 주세요.';
  static const customBadge = '직접 고침';
  static const editAmount = '금액 고치기';
  static const revertAmount = '계산 금액으로 되돌리기';
  static const revertSaved = '저장된 금액으로 되돌리기';
  static const showDates = '날짜 보기';
  static const hideDates = '날짜 접기';
  static const datesLabel = '활동일';
  static const freeDatesLabel = '자유활동이라 뺀 날';
  static const outDatesLabel = '학기 밖이라 뺀 날';
  static const noDates = '세는 활동일이 없어요.';
  static const overridesCleared = '기간이나 요금이 바뀌어서 직접 고친 금액을 지웠어요. 다시 확인해 주세요.';
  static String countChanged(int from, int to) =>
      '횟수가 $from회에서 $to회로 바뀌었지만 금액은 저장된 그대로예요.';
  static String computed(int amount) => '계산 금액 ${won(amount)}';
  static String amountSheetTitle(DuesDay d) => '${d.label} 금액 고치기';
  static const amountFieldLabel = '금액 (원)';
  static const amountApply = '이 금액으로 하기';

  static const periodLocked =
      '이미 시작한 회차라 활동 기간과 요금은 바꿀 수 없어요. 활동 보장과 이월을 이 기간으로 세고 있어요.';
  static const saveLabel = '저장하기';
  static const saveNoPush = '저장해도 부원에게 알림은 가지 않아요. 금액이 바뀌었다면 따로 알려 주세요.';

  // ---------------------------------------------------------- 확인 시트
  static const confirmCreateTitle = '이 내용으로 만들까요?';
  static const confirmEditTitle = '이 내용으로 저장할까요?';
  static const createPush = '만들면 바로 부원에게 알림이 가요.';
  static const savePush = '저장하면 바로 부원에게 알림이 가요.';
  static String laterPush(DateTime payStart, DateTime today) =>
      '${myDuesDay(payStart, today)}부터 부원에게 보이고, 오전 9시에 알림이 가요.';
  static const createSubmit = '회차 만들기';
  static const keepEditing = '계속 고치기';
  static const saving = '저장하는 중이에요. 잠시만 기다려 주세요.';
  static const created = '회차를 만들었어요.';
  static const saved = '회차를 저장했어요.';

  // ---------------------------------------------------------- 삭제
  static const deleteTitle = '회차를 지울까요?';
  static const deleteEffect = '부원의 홈에서 이 회비가 사라져요. 지우면 되돌릴 수 없어요.';
  static String deletePayments(int n) => '이미 송금했다고 표시한 부원 $n명의 기록도 함께 지워져요.';
  static const deleteConfirm = '회차 지우기';
  static const deleteCancel = '그대로 두기';
  static const deleting = '지우는 중이에요. 잠시만 기다려 주세요.';
  static const deleted = '회차를 지웠어요.';

  // ---------------------------------------------------------- 오류
  static String forError(DuesErrorKind kind, DuesOp op) => switch (kind) {
    DuesErrorKind.concurrent => ErrorMessages.concurrent,
    DuesErrorKind.overlap => '다른 회차와 기간이 겹쳐요. 날짜를 바꿔 주세요.',
    DuesErrorKind.notFound => '없어진 회차예요. 목록에서 다시 확인해 주세요.',
    DuesErrorKind.payStarted => '납부가 이미 시작해서 납부 시작일을 바꿀 수 없어요. 최신 내용으로 바꿨어요.',
    DuesErrorKind.started =>
      op == DuesOp.delete
          ? '회차가 이미 시작해서 지울 수 없어요. 최신 내용으로 바꿨어요.'
          : '회차가 이미 시작해서 기간과 요금을 바꿀 수 없어요. 최신 내용으로 바꿨어요.',
    DuesErrorKind.invalid =>
      op == DuesOp.delete
          ? '지금은 이 회차를 지울 수 없어요.'
          : '활동 기간, 납부 기간, 금액을 다시 확인해 주세요. 학기 밖 날짜가 있을 수도 있어요.',
    DuesErrorKind.failed ||
    DuesErrorKind.notActive ||
    DuesErrorKind.alreadySent => switch (op) {
      DuesOp.create => '회차를 만들지 못했어요. 잠시 후 다시 시도해 주세요.',
      DuesOp.update => '회차를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
      DuesOp.delete => '회차를 지우지 못했어요. 잠시 후 다시 시도해 주세요.',
    },
    DuesErrorKind.unknownOutcome =>
      op == DuesOp.create
          ? '회차가 만들어졌는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.'
          : '처리됐는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.',
  };

  // ---------------------------------------------------------- 납부 확인
  static const checkTitle = '납부 확인';
  static const backLabel = '돌아가기';
  static const checkLoading = '부원 목록을 불러오고 있어요';
  static const checkFailedTitle = '부원 목록을 불러오지 못했어요';
  static const refreshFailed = '새로 고치지 못했어요. 잠시 후 다시 시도해 주세요.';
  static const groupFilter = '조 고르기';
  static const allGroups = '전체';
  static const unconfirmedOnly = '송금 확인 안 된 사람만 보기';
  static const confirmedPill = '송금 확인';
  static const checkedLabel = '체크한 금액';

  /// 조 하나: "3명 × 13,000원 = 39,000원"
  static String groupSum(int count, int amount) =>
      '$count명 × ${won(amount)} = ${won(count * amount)}';

  /// 전체: 요일마다 금액이 달라서 합계만 보인다
  static String allSum(int count, int total) => '$count명, 합계 ${won(total)}';
  static String expectedSum(int members, int amount) =>
      '예상 $members명, ${won(amount)}';
  static const compareHint = '계좌에 들어온 금액과 다르면 송금 확인이 안 된 부원부터 확인해 주세요.';
  static String notStartedNotice(DateTime? payStart, DateTime today) =>
      payStart == null
      ? '아직 납부가 시작되지 않아서 부원에게 보이지 않아요.'
      : '${myDuesDay(payStart, today)}부터 걷어요. 그 전에는 부원에게 보이지 않아요.';
  static const noMembersTitle = '회비를 낼 부원이 없어요';
  static const noMembersMessage = '조에 부원이 들어오면 여기에 보여요.';
  static const allConfirmedTitle = '모두 송금 확인됐어요';
  static const allConfirmedMessage = '확인할 부원이 남아 있지 않아요.';
  static const savingRow = '저장하는 중';
  static const savingLeave = '저장하는 중이에요. 잠시만 기다려 주세요.';

  static const openedMessage = '부원이 토스를 열었거나 계좌번호를 복사했어요. 계좌를 확인한 뒤 골라 주세요.';
  static const markConfirmed = '송금 확인';
  static const revert = '미납으로 되돌리기';
  static const revertTitle = '미납으로 되돌릴까요?';
  static String revertMessage(String name) =>
      '$name 부원이에요. 부원에게 "입금이 확인되지 않았어요"라고 보여요.';
  static const keep = '그대로 두기';

  static String payError(DuesErrorKind kind, String name) => switch (kind) {
    DuesErrorKind.concurrent =>
      '$name 부원을 원래대로 돌렸어요. ${ErrorMessages.concurrent}',
    DuesErrorKind.notActive => '$name 부원은 활동 중이 아니에요. 목록을 다시 받았어요.',
    DuesErrorKind.notFound => '$name 부원은 회비 대상이 아니에요. 목록을 다시 받았어요.',
    DuesErrorKind.unknownOutcome =>
      '$name 부원이 저장됐는지 확인하지 못했어요. 당겨서 새로고침해 주세요.',
    _ => '$name 부원을 저장하지 못해서 원래대로 돌렸어요.',
  };

  // ---------------------------------------------------------- 독촉
  static String remindLabel(int unpaid) => '미납 $unpaid명에게 알림 보내기';
  static const remindTitle = '알림을 보낼까요?';
  static String remindMessage(int unpaid) =>
      '미납 $unpaid명에게 알림을 보내요. 1차로 체크된 부원에게는 가지 않아요. 하루에 한 번만 보낼 수 있어요.';
  static const remindConfirm = '알림 보내기';
  static const remindCancel = '보내지 않기';
  static const reminding = '알림을 보내는 중이에요. 잠시만 기다려 주세요.';
  static const reminded = '알림을 보냈어요.';
  static const remindNoUnpaid = '미납인 부원이 없어서 보낼 알림이 없어요.';
  static const remindNotStarted = '납부가 시작된 뒤에 미납 알림을 보낼 수 있어요.';
  static const remindSentToday = '오늘은 이미 알림을 보냈어요. 내일 다시 보낼 수 있어요.';
  static String remindError(DuesErrorKind kind) => switch (kind) {
    DuesErrorKind.concurrent => ErrorMessages.concurrent,
    DuesErrorKind.alreadySent => remindSentToday,
    DuesErrorKind.invalid => remindNotStarted,
    DuesErrorKind.notFound => '회차나 조가 없어졌어요. 목록을 다시 받았어요.',
    DuesErrorKind.unknownOutcome =>
      '알림이 갔는지 확인하지 못했어요. 나중에 다시 눌러도 하루에 한 번만 가요.',
    _ => '알림을 보내지 못했어요. 잠시 후 다시 시도해 주세요.',
  };

  // ---------------------------------------------------------- 임원 홈 카드
  static const nextRoundTitle = '다음 회비 기간을 아직 안 정했어요';
  static String nextRoundMessage(DuesNextRound n) =>
      '${n.last.name} 활동 기간이 ${myDuesDay(n.last.end, n.today)}에 ${n.ended ? '끝났어요' : '끝나요'}. 눌러서 회차를 만들어 주세요.';

  // ---------------------------------------------------------- 조 계좌
  static const accountsTitle = '조 계좌';
  static const accountsIntro = '부원은 자기 조 계좌로 회비를 보내요. 조장이 바뀌면 계좌도 바꿔 주세요.';
  static const accountsLoading = '조 계좌를 불러오고 있어요';
  static const accountsFailedTitle = '조 계좌를 불러오지 못했어요';
  static const accountsEmptyTitle = '아직 조가 없어요';
  static const accountsEmptyMessage = '조가 생기면 여기에서 계좌를 등록할 수 있어요.';
  static const myGroup = '내 조';
  static const notRegistered = '아직 등록하지 않았어요';
  static const unknownBank = '목록에 없는 은행이라 부원에게 토스 송금 단추가 보이지 않아요.';
  static String accountSheetTitle(String group) => '$group 계좌';
  static const bankLabel = '은행';
  static const bankRequired = '은행을 골라 주세요.';
  static String bankAgain(String saved) =>
      '저장된 은행은 "$saved"예요. 목록에서 다시 골라 주세요.';
  static const numberLabel = '계좌번호';
  static const numberHelper = '숫자와 하이픈(-)으로 8자에서 30자까지 입력해요.';
  static const numberInvalid = '숫자와 하이픈(-)으로 8자 이상 입력해 주세요.';
  static const holderLabel = '예금주';
  static const holderRequired = '예금주를 입력해 주세요.';
  static const accountReview = '저장 전에 확인하기';
  static const accountReviewTitle = '이 계좌가 맞나요?';
  static const accountReviewNote = '부원이 이 계좌로 송금해요. 번호를 한 자리씩 확인해 주세요.';
  static const accountSubmit = '맞아요, 저장할게요';
  static const accountBack = '다시 고치기';
  static const accountSaved = '조 계좌를 저장했어요.';
  static String accountError(DuesErrorKind kind) => switch (kind) {
    DuesErrorKind.concurrent => ErrorMessages.concurrent,
    DuesErrorKind.notFound => '없어진 조예요. 목록을 다시 확인해 주세요.',
    DuesErrorKind.invalid => '은행, 계좌번호, 예금주를 다시 확인해 주세요.',
    DuesErrorKind.unknownOutcome => '저장됐는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.',
    _ => '계좌를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
  };
}

/// 읽어 주는 기간 ("12월 1일 (화)부터 12월 31일 (목)까지")
String duesSpokenPeriod(DateTime start, DateTime end, DateTime today) =>
    '${periodSpokenDate(start, today)}부터 ${periodSpokenDate(end, today)}까지';

/// 읽어 주는 납부 기간. 납부 시작일을 모르면 기한만 읽는다
String duesSpokenPay(DuesRound r, DateTime today) => r.payStart == null
    ? '${DuesAdminMessages.dueLabel} ${periodSpokenDate(r.due, today)}'
    : '${DuesAdminMessages.payPeriodLabel} ${duesSpokenPeriod(r.payStart!, r.due, today)}';
