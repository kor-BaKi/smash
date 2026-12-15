package com.smash.auth;

import org.springframework.stereotype.Component;

import java.time.Clock;
import java.time.Duration;

@Component
public class LoginAttemptService {

    private static final int MAX_FAILURES = 5;
    private static final Duration LOCK_DURATION = Duration.ofMinutes(10);
    private static final Duration FAILURE_WINDOW = Duration.ofMinutes(10);
    private static final int PURGE_THRESHOLD = 10_000;

    // 세는 방식은 AttemptCounter와 같다 (학번 하나의 실패 횟수, 첫 실패 시각, 잠금 해제 시각)
    private final AttemptCounter counter = new AttemptCounter(
            MAX_FAILURES, LOCK_DURATION, FAILURE_WINDOW, PURGE_THRESHOLD, Clock.systemUTC());

    public boolean isLocked(String key) {
        return counter.isLocked(key);
    }

    public void recordFailure(String key) {
        counter.recordFailure(key);
    }

    public void recordSuccess(String key) {
        counter.reset(key);
    }
}
