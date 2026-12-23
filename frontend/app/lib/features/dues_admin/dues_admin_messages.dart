import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';
import '../free_period_admin/free_period_models.dart';
import '../settlement/settlement_math.dart';
import 'dues_admin_models.dart';

/// 회비 관리의 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum DuesErrorKind {
  /// 400 INVALID_INPUT: 기간, 기한, 금액, 학기 규칙에 맞지 않는다
  invalid,

  /// 400인데 다시 받아 보니 회차가 이미 시작돼 있다 (기간을 바꾸거나 지울 수 없다)
  started,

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
  final status = error.response?.statusCode;
  final code = ErrorMessages.codeOf(error);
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
  static const emptyMessage = '회차를 만들면 부원이 홈에서 회비를 확인해요.';
  static const loading = '회차를 불러오고 있어요';
  static const loadFailedTitle = '회차를 불러오지 못했어요';
  static const loadFailedMessage = '잠시 뒤 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static String missingAccounts(int n) => '계좌를 등록하지 않은 조가 $n개 있어요.';
  static const openAccounts = '조 계좌 보기';
  static const dueLabel = '납부 기한';

  static String stage(DuesRoundStage s) => switch (s) {
    DuesRoundStage.ongoing => sectionOngoing,
    DuesRoundStage.upcoming => sectionUpcoming,
    DuesRoundStage.past => sectionPast,
  };

  // ---------------------------------------------------------- 상세
  static const detailTitle = '회차 보기';
  static const detailLoading = '회차를 불러오고 있어요';
  static const detailGoneTitle = '없어진 회차예요';
  static const detailGoneMessage = '다른 임원이 지웠을 수 있어요. 목록에서 다시 확인해 주세요.';
  static const backToList = '목록으로';
  static const periodLabel = '기간';
  static const amountsTitle = '요일별 금액';
  static const totalTitle = '전체 예상 회비';
  static String totalNote(int members) => '지금 조에 있는 부원 $members명으로 계산했어요.';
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
      '이미 시작한 회차라 기간과 요금은 바꿀 수 없어요. 활동 보장과 이월을 이 기간으로 세고 있어요.';
  static const saveLabel = '저장하기';
  static const saveNoPush = '저장해도 부원에게 알림은 가지 않아요. 금액이 바뀌었다면 따로 알려 주세요.';

  // ---------------------------------------------------------- 확인 시트
  static const confirmCreateTitle = '이 내용으로 만들까요?';
  static const confirmEditTitle = '이 내용으로 저장할까요?';
  static const createPush = '만들면 부원에게 알림이 가요. 조에 있는 부원의 홈에도 바로 회비 카드가 보여요.';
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
    DuesErrorKind.overlap => '다른 회차와 기간이 겹쳐요. 날짜를 바꿔 주세요.',
    DuesErrorKind.notFound => '없어진 회차예요. 목록에서 다시 확인해 주세요.',
    DuesErrorKind.started =>
      op == DuesOp.delete
          ? '회차가 이미 시작해서 지울 수 없어요. 최신 내용으로 바꿨어요.'
          : '회차가 이미 시작해서 기간과 요금을 바꿀 수 없어요. 최신 내용으로 바꿨어요.',
    DuesErrorKind.invalid =>
      op == DuesOp.delete
          ? '지금은 이 회차를 지울 수 없어요.'
          : '기간, 납부 기한, 금액을 다시 확인해 주세요. 학기 밖 날짜가 있을 수도 있어요.',
    DuesErrorKind.failed => switch (op) {
      DuesOp.create => '회차를 만들지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      DuesOp.update => '회차를 저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      DuesOp.delete => '회차를 지우지 못했어요. 잠시 뒤 다시 시도해 주세요.',
    },
    DuesErrorKind.unknownOutcome =>
      op == DuesOp.create
          ? '회차가 만들어졌는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.'
          : '처리됐는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.',
  };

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
    DuesErrorKind.notFound => '없어진 조예요. 목록을 다시 확인해 주세요.',
    DuesErrorKind.invalid => '은행, 계좌번호, 예금주를 다시 확인해 주세요.',
    DuesErrorKind.unknownOutcome => '저장됐는지 확인하지 못했어요. 목록을 먼저 확인해 주세요.',
    _ => '계좌를 저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
  };
}

/// 읽어 주는 기간 ("12월 1일 (화)부터 12월 31일 (목)까지")
String duesSpokenPeriod(DateTime start, DateTime end, DateTime today) =>
    '${periodSpokenDate(start, today)}부터 ${periodSpokenDate(end, today)}까지';
