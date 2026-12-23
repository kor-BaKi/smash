package com.smash.api.duesround;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.time.Clock;
import java.time.LocalDate;

/** 매일 오전 9시(Asia/Seoul): 납부 시작 알림, 기한 3일 전과 당일의 자동 독촉, 개강 7일 전 조 미배정 알림 */
@Slf4j
@Component
@RequiredArgsConstructor
public class DuesReminderScheduler {

    private final DuesPushService pushService;
    private final Clock clock;

    @Scheduled(cron = "0 0 9 * * *", zone = "Asia/Seoul")
    public void run() {
        LocalDate today = LocalDate.now(clock);
        log.info("회비 독촉과 개강 알림 시작: {}", today);
        try {
            pushService.runDaily(today);
        } catch (Exception e) {
            log.error("회비 독촉과 개강 알림 실패: {}", today, e);
        }
    }
}
