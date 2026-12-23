package com.smash.api.duesround;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.scheduling.annotation.Scheduled;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class DuesReminderSchedulerTest {

    @Test
    @DisplayName("매일 09:00 Asia/Seoul에 돈다")
    void cronIsNineSeoul() throws Exception {
        Scheduled s = DuesReminderScheduler.class.getMethod("run").getAnnotation(Scheduled.class);

        assertThat(s.cron()).isEqualTo("0 0 9 * * *");
        assertThat(s.zone()).isEqualTo("Asia/Seoul");
    }

    @Test
    @DisplayName("서버 시계의 오늘을 넘기고, 예외가 나도 밖으로 던지지 않는다")
    void passesToday_andSwallowsErrors() {
        DuesPushService push = mock(DuesPushService.class);
        MutableClock clock = new MutableClock(LocalDate.of(2026, 11, 17));
        doThrow(new IllegalStateException("x")).when(push).runDaily(any());

        new DuesReminderScheduler(push, clock).run();

        verify(push).runDaily(LocalDate.of(2026, 11, 17));
    }
}
