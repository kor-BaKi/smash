package com.smash.auth;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.ConcurrentHashMap;

/**
 * 키(학번, IP 등) 하나마다 실패 횟수를 세고 일정 횟수에 이르면 일정 시간 잠그는 메모리 계수기.
 * 로그인 잠금(LoginAttemptService)과 가입 시도 제한(SignupAttemptService)이 같이 쓴다.
 *
 * - 첫 실패부터 [window]가 지나면 횟수를 처음부터 다시 센다
 * - 잠기면 [lockDuration] 동안 잠기고, 풀린 뒤에는 다시 처음부터 센다
 * - 메모리에만 있어서 서버를 다시 시작하면 초기화되고, 서버가 여러 대이면 각자 센다
 */
class AttemptCounter {

    private record Attempt(int failures, Instant firstFailureAt, Instant lockedUntil) {
        boolean isLockedAt(Instant now) {
            return lockedUntil != null && now.isBefore(lockedUntil);
        }

        boolean isStaleAt(Instant now, Duration window) {
            if (lockedUntil != null) return !now.isBefore(lockedUntil);
            return now.isAfter(firstFailureAt.plus(window));
        }
    }

    private final int maxFailures;
    private final Duration lockDuration;
    private final Duration window;
    private final int purgeThreshold;
    private final Clock clock;
    private final ConcurrentHashMap<String, Attempt> attempts = new ConcurrentHashMap<>();

    AttemptCounter(int maxFailures, Duration lockDuration, Duration window, int purgeThreshold, Clock clock) {
        this.maxFailures = maxFailures;
        this.lockDuration = lockDuration;
        this.window = window;
        this.purgeThreshold = purgeThreshold;
        this.clock = clock;
    }

    boolean isLocked(String key) {
        Attempt attempt = attempts.get(key);
        return attempt != null && attempt.isLockedAt(clock.instant());
    }

    void recordFailure(String key) {
        Instant now = clock.instant();
        if (attempts.size() > purgeThreshold) {
            attempts.values().removeIf(a -> a.isStaleAt(now, window));
        }

        attempts.compute(key, (k, current) -> {
            if (current == null || current.isStaleAt(now, window)) {
                return new Attempt(1, now, null);
            }
            if (current.isLockedAt(now)) {
                return current;
            }
            int failures = current.failures() + 1;
            Instant lockedUntil = failures >= maxFailures ? now.plus(lockDuration) : null;
            return new Attempt(failures, current.firstFailureAt(), lockedUntil);
        });
    }

    void reset(String key) {
        attempts.remove(key);
    }
}
