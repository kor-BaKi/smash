package com.smash.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

/** 서버 시계. JVM 기본 시간대(SmashApplication에서 Asia/Seoul로 고정)를 쓴다. 테스트에서는 고정 시계를 직접 넣는다 */
@Configuration
public class ClockConfig {

    @Bean
    public Clock clock() {
        return Clock.systemDefaultZone();
    }
}
