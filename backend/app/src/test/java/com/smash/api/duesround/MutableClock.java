package com.smash.api.duesround;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;

/** 테스트에서 "오늘"을 바꿀 수 있는 시계 (한국 시간 정오) */
class MutableClock extends Clock {

    static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");
    private Instant instant;

    MutableClock(LocalDate today) {
        set(today);
    }

    void set(LocalDate today) {
        this.instant = today.atTime(12, 0).atZone(SEOUL).toInstant();
    }

    /** 시각까지 정한다 (자정과 09시 경계 확인용) */
    void set(LocalDateTime now) {
        this.instant = now.atZone(SEOUL).toInstant();
    }

    @Override
    public ZoneId getZone() {
        return SEOUL;
    }

    @Override
    public Clock withZone(ZoneId zone) {
        return this;
    }

    @Override
    public Instant instant() {
        return instant;
    }
}
