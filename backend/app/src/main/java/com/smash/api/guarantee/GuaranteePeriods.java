package com.smash.api.guarantee;

import java.time.LocalDate;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.List;

/**
 * 보장 기간을 정하는 순수 규칙 (DB를 읽지 않는다).
 *
 * - 날짜가 회차(양 끝 포함)에 들면 그 회차 기간이다.
 * - 어떤 회차에도 안 들면, 그 날짜가 속한 달력 월에서 회차가 덮지 않은 구간 중 그 날짜를 포함하는 연속 구간이다.
 * - 회차가 하나도 없으면 달력 월 전체다.
 * 회차끼리는 겹치지 않는다 (회차 저장이 겹침을 막는다).
 */
public final class GuaranteePeriods {

    private GuaranteePeriods() {
    }

    /** 규칙에 필요한 회차 정보 */
    public record RoundSpan(Long id, String name, LocalDate start, LocalDate end) {
    }

    public static GuaranteePeriod periodFor(LocalDate date, List<RoundSpan> rounds) {
        for (RoundSpan round : rounds) {
            if (!date.isBefore(round.start()) && !date.isAfter(round.end())) {
                return new GuaranteePeriod(round.start(), round.end(), PeriodKind.ROUND, round.id(), round.name());
            }
        }
        YearMonth month = YearMonth.from(date);
        LocalDate start = month.atDay(1);
        LocalDate end = month.atEndOfMonth();
        for (RoundSpan round : rounds) {
            if (round.end().isBefore(date)) {
                LocalDate after = round.end().plusDays(1);
                if (after.isAfter(start)) {
                    start = after;
                }
            } else if (round.start().isAfter(date)) {
                LocalDate before = round.start().minusDays(1);
                if (before.isBefore(end)) {
                    end = before;
                }
            }
        }
        return new GuaranteePeriod(start, end, PeriodKind.CALENDAR, null, month.getMonthValue() + "월");
    }

    /** from~to(양 끝 포함)와 겹치는 모든 보장 기간을 시작일 순서로 (빈틈 없이 이어진다) */
    public static List<GuaranteePeriod> periodsCovering(LocalDate from, LocalDate to, List<RoundSpan> rounds) {
        List<GuaranteePeriod> result = new ArrayList<>();
        LocalDate cursor = from;
        while (!cursor.isAfter(to)) {
            GuaranteePeriod period = periodFor(cursor, rounds);
            result.add(period);
            cursor = period.endDate().plusDays(1);
        }
        return result;
    }
}
