package com.smash.api.guarantee;

public enum PeriodKind {
    ROUND,    // 회비 회차 기간
    CALENDAR  // 회차가 덮지 않은 달력 월의 연속 구간 (회차가 없으면 달력 월 전체)
}
