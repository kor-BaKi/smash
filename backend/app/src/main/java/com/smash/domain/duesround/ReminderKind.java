package com.smash.domain.duesround;

public enum ReminderKind {
    START,   // 납부 시작 알림 (회차당 한 번)
    AUTO_D3, // 기한 3일 전 자동
    AUTO_D0, // 기한 당일 자동
    MANUAL   // 임원이 직접
}
