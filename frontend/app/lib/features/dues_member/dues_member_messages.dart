import 'package:dio/dio.dart';

import '../../core/error/error_messages.dart';
import '../settlement/settlement_math.dart';
import 'dues_member_models.dart';

/// 쓰기가 실패한 종류 (서버 오류 코드와 연결 상태로 가른다. 서버 문구는 쓰지 않는다)
enum MyDuesErrorKind {
  /// 409 CONCURRENT_REQUEST: 다른 요청과 겹쳤다. 아무것도 바뀌지 않았고 다시 보내면 된다
  concurrent,

  /// 404 RESOURCE_NOT_FOUND: 회비 대상이 아니다 (회차가 없어졌거나 조가 바뀜)
  notTarget,

  /// 그 밖의 서버 오류
  failed,

  /// 요청이 서버에 닿았는지 알 수 없다 (연결 끊김, 시간 초과)
  unknownOutcome,
}

MyDuesErrorKind myDuesErrorKindOf(Object? error) {
  if (error is DioException && error.type != DioExceptionType.badResponse) {
    return MyDuesErrorKind.unknownOutcome;
  }
  if (ErrorMessages.isConcurrent(error)) return MyDuesErrorKind.concurrent;
  final status = error is DioException ? error.response?.statusCode : null;
  if (status == 404 || ErrorMessages.codeOf(error) == 'RESOURCE_NOT_FOUND') {
    return MyDuesErrorKind.notTarget;
  }
  return MyDuesErrorKind.failed;
}

/// "M월 D일" (연도가 [today]와 다르면 "YYYY년 M월 D일"). 로케일 데이터 없이 쓴다
String myDuesDay(DateTime day, DateTime today) =>
    '${day.year == today.year ? '' : '${day.year}년 '}${day.month}월 ${day.day}일';

/// 회비 문구 (카드, 시트, 내역 화면, 갤러리, 테스트가 같은 글자를 쓴다)
class DuesMemberMessages {
  const DuesMemberMessages._();

  // 홈 카드
  static const sectionTitle = '회비';
  static const tossButton = '토스로 송금하기';
  static const copyButton = '계좌번호 복사';
  static const sentButton = '송금했어요';
  static const noAccountNotice = '조장이 아직 계좌를 등록하지 않았어요.';
  static const revertedNotice = '입금이 확인되지 않았어요. 다시 확인해 주세요.';
  static const statusNone = '아직 송금 전이에요';
  static const statusOpened = '송금하셨다면 "송금했어요"를 눌러 주세요';
  static const badgeNone = '미납';
  static const badgeOpened = '확인 전';
  static const overdue = '납부 기한이 지났어요';
  static const bankLabel = '은행';
  static const holderLabel = '예금주';
  static const numberLabel = '계좌번호';

  static String amountText(int amount) => SettlementMath.won(amount);

  /// "기본 행사비 5,000원 + 체육관비 2,000원 × 4회"
  static String breakdown(MyDuesRound r) =>
      '기본 행사비 ${amountText(r.baseFee)} + 체육관비 ${amountText(r.perSessionFee)} × ${r.sessionCount}회';

  /// "D-3", 오늘이면 "D-day"
  static String dday(int daysLeft) => daysLeft == 0 ? 'D-day' : 'D-$daysLeft';

  /// 기한 문구. 지났으면 [overdue], 아니면 "납부 기한 12월 24일 (D-3)" (날짜 차이는 서버의 오늘 기준)
  static String due(MyDuesRound r) => r.overdue
      ? overdue
      : '납부 기한 ${myDuesDay(r.dueDate, r.today)} (${dday(r.daysLeft)})';

  /// "기간 12월 1일 ~ 12월 31일, 4회"
  static String period(MyDuesRound r) =>
      '기간 ${myDuesDay(r.startDate, r.today)} ~ ${myDuesDay(r.endDate, r.today)}, ${r.sessionCount}회';

  static String statusOf(MyDuesLevel level) => switch (level) {
    MyDuesLevel.none => statusNone,
    MyDuesLevel.opened => statusOpened,
    MyDuesLevel.confirmed => '송금 확인이 끝났어요',
  };

  // 토스트
  static const tossUnavailable = '토스를 열 수 없어요. 계좌번호를 복사해서 송금해 주세요.';
  static const copied = '계좌번호를 복사했어요.';
  static const copyFailed = '복사하지 못했어요. 계좌번호를 눌러서 직접 복사해 주세요.';
  static const confirmedDone = '송금 확인이 끝났어요.';

  // 송금했어요 확인 시트
  static const confirmTitle = '송금을 마쳤나요?';
  static const confirmMessage = '눌러 두면 조장이 확인하기 쉬워져요.';
  static const confirmSubmit = '송금했어요';
  static const confirmCancel = '아직이에요';
  static const confirming = '확인하는 중이에요. 잠시만 기다려 주세요.';
  static String confirmAmount(int amount) =>
      '${amountText(amount)}을 보냈다면 눌러 주세요.';

  // 오류 문구
  static const notTarget = '회비 대상이 아니에요. 최신 내용으로 바꿨어요.';
  static const confirmFailed = '확인하지 못했어요. 잠시 후 다시 눌러 주세요.';
  static const confirmUnknown = '송금 확인이 됐는지 알 수 없어요. 당겨서 새로고침해 주세요.';

  // 회비 내역
  static const historyTitle = '회비 내역';
  static const historyLoading = '회비 내역을 불러오고 있어요';
  static const historyEmptyTitle = '회비 내역이 아직 없어요';
  static const historyEmptyMessage = '임원이 회차를 만들면 여기에 보여요.';
  static const historyFailedTitle = '회비 내역을 불러오지 못했어요';
  static const historyFailedMessage = '잠시 후 다시 시도해 주세요.';
  static const retry = '다시 시도';
  static const historyConfirmed = '확인됨';
  static const historyOpened = '확인 전';
  static const historyNone = '미납';

  /// "12월 1일 ~ 12월 31일, 4회" (연도는 기간 시작일 기준으로 다를 때만)
  static String historyPeriod(MyDuesHistoryItem i) =>
      '${myDuesDay(i.startDate, i.startDate)} ~ ${myDuesDay(i.endDate, i.startDate)}, ${i.sessionCount}회';

  static String historyStatus(MyDuesLevel level) => switch (level) {
    MyDuesLevel.confirmed => historyConfirmed,
    MyDuesLevel.opened => historyOpened,
    MyDuesLevel.none => historyNone,
  };
}
