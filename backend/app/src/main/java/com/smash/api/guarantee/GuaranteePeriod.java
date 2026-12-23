package com.smash.api.guarantee;

import java.time.LocalDate;

/** 보장 기간 (양 끝 포함). 회차 안이면 ROUND, 아니면 CALENDAR(roundId는 null) */
public record GuaranteePeriod(LocalDate startDate, LocalDate endDate, PeriodKind kind, Long roundId, String label) {

    public boolean contains(LocalDate date) {
        return !date.isBefore(startDate) && !date.isAfter(endDate);
    }

    /** 오늘보다 종료일이 앞서면 끝난 기간 (종료일 당일은 아직 진행 중) */
    public boolean endedBefore(LocalDate today) {
        return endDate.isBefore(today);
    }
}
