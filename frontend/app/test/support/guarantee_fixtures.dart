import 'package:app/features/home/model/guarantee_period.dart';
import 'package:app/features/home/model/participation_model.dart';

/// 회차가 없는 달의 보장 기간 하나 (그 달 1일~말일)와 횟수
PeriodSummary monthPeriod(int year, int month, int guaranteed, int done) =>
    PeriodSummary(
      period: GuaranteePeriod(
        start: DateTime(year, month, 1),
        end: DateTime(year, month + 1, 0),
        label: '$month월',
      ),
      guaranteedCount: guaranteed,
      participatedCount: done,
    );

/// 회차의 활동 기간과 횟수
PeriodSummary roundPeriod(
  DateTime start,
  DateTime end,
  int guaranteed,
  int done, {
  String name = '1차 회비',
  int id = 1,
}) => PeriodSummary(
  period: GuaranteePeriod(
    start: start,
    end: end,
    label: name,
    isRound: true,
    roundId: id,
  ),
  guaranteedCount: guaranteed,
  participatedCount: done,
);

/// 서버가 주는 보장 기간 하나 (`periods` 항목, 출석 응답의 `period`)
Map<String, Object?> periodJson(
  String start,
  String end, {
  String? round,
  int id = 1,
  int? guaranteed,
  int? done,
  bool? ended,
}) => {
  'startDate': start,
  'endDate': end,
  'kind': round == null ? 'CALENDAR' : 'ROUND',
  'roundId': round == null ? null : id,
  'label': round ?? '${int.parse(start.substring(5, 7))}월',
  'guaranteedCount': ?guaranteed,
  'participatedCount': ?done,
  'ended': ?ended,
};
