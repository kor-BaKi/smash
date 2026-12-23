package com.smash.api.guarantee;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;

/** 테스트에서 "오늘"을 바꿀 수 있는 시계 (한국 시간 정오) */
public class TestClock extends Clock {

    static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");
    private Instant instant;

    public TestClock(LocalDate today) {
        set(today);
    }

    public void set(LocalDate today) {
        this.instant = today.atTime(12, 0).atZone(SEOUL).toInstant();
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
