package com.smash.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;

import static org.assertj.core.api.Assertions.assertThat;

/** 가입 시도 제한: 학번 5번, IP 20번, 10분, 성공은 세지 않음. 시간은 가짜 시계로 흘려 보낸다 */
class SignupAttemptServiceTest {

    static class MutableClock extends Clock {
        Instant now = Instant.parse("2026-12-15T00:00:00Z");

        void advance(Duration d) {
            now = now.plus(d);
        }

        @Override
        public ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return now;
        }
    }

    private MutableClock clock;
    private SignupAttemptService service;

    @BeforeEach
    void setUp() {
        clock = new MutableClock();
        service = new SignupAttemptService(clock);
    }

    private void fail(String studentNo, String ip, int times) {
        for (int i = 0; i < times; i++) service.recordFailure(studentNo, ip);
    }

    @Test
    @DisplayName("학번 기준: 실패 4번까지는 막지 않고 5번째에 막는다")
    void studentLimit() {
        fail("2026001", null, 4);
        assertThat(service.isLocked("2026001", null)).isFalse();
        fail("2026001", null, 1);
        assertThat(service.isLocked("2026001", null)).isTrue();
    }

    @Test
    @DisplayName("IP 기준: 서로 다른 학번으로 19번 실패까지는 막지 않고 20번째에 막는다")
    void ipLimit() {
        for (int i = 0; i < 19; i++) service.recordFailure("s" + i, "203.0.113.5");
        assertThat(service.isLocked("새학번", "203.0.113.5")).isFalse();
        service.recordFailure("s19", "203.0.113.5");
        assertThat(service.isLocked("새학번", "203.0.113.5")).isTrue();
        assertThat(service.isLocked("새학번", "203.0.113.6")).as("다른 IP는 영향 없음").isFalse();
    }

    @Test
    @DisplayName("IP를 모르면(null) IP 기준은 쓰지 않는다: 아무리 실패해도 학번이 다르면 막지 않는다")
    void nullIpIgnored() {
        for (int i = 0; i < 100; i++) service.recordFailure("s" + i, null);
        assertThat(service.isLocked("새학번", null)).isFalse();
    }

    @Test
    @DisplayName("10분이 지나면 풀리고 다시 처음부터 센다")
    void unlocksAfterTime() {
        fail("2026001", "203.0.113.5", 5);
        assertThat(service.isLocked("2026001", "203.0.113.5")).isTrue();
        clock.advance(Duration.ofMinutes(9));
        assertThat(service.isLocked("2026001", "203.0.113.5")).isTrue();
        clock.advance(Duration.ofMinutes(2));
        assertThat(service.isLocked("2026001", "203.0.113.5")).isFalse();
        fail("2026001", null, 4);
        assertThat(service.isLocked("2026001", null)).as("풀린 뒤에는 5번이 다시 필요하다").isFalse();
    }

    @Test
    @DisplayName("첫 실패 후 10분이 지나면 흩어진 실패는 처음부터 다시 센다")
    void windowExpires() {
        fail("2026001", null, 4);
        clock.advance(Duration.ofMinutes(11));
        fail("2026001", null, 4);
        assertThat(service.isLocked("2026001", null)).isFalse();
    }

    @Test
    @DisplayName("성공한 가입은 그 학번의 실패만 지우고 IP의 실패는 지우지 않는다")
    void successResetsOnlyStudent() {
        fail("2026001", "203.0.113.5", 4);
        service.recordSuccess("2026001");
        fail("2026001", null, 4);
        assertThat(service.isLocked("2026001", null)).as("학번 실패는 다시 0부터").isFalse();
        // IP는 4번이 그대로 쌓여 있다: 15번 더 하면 19번, 한 번 더 하면 20번
        for (int i = 0; i < 15; i++) service.recordFailure("x" + i, "203.0.113.5");
        assertThat(service.isLocked("다른학번", "203.0.113.5")).isFalse();
        service.recordFailure("y", "203.0.113.5");
        assertThat(service.isLocked("다른학번", "203.0.113.5")).isTrue();
    }

    @Test
    @DisplayName("학번의 앞뒤 공백은 같은 학번으로 센다")
    void studentNoTrimmed() {
        fail(" 2026001 ", null, 3);
        fail("2026001", null, 2);
        assertThat(service.isLocked("2026001", null)).isTrue();
    }
}
