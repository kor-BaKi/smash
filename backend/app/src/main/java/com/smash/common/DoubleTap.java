package com.smash.common;

import java.time.Duration;
import java.time.LocalDateTime;

/**
 * 같은 사람이 같은 내용을 잠깐 사이에 다시 보내면 단추를 두 번 누른 것으로 본다.
 * 고유한 값이 없어 DB가 중복을 막아 주지 못하는 것(투표, 일정, 메모)에만 쓴다.
 * 같은 사람의 요청을 잠금으로 줄 세운 뒤에 확인해야 한다.
 */
public final class DoubleTap {

    private static final Duration WINDOW = Duration.ofSeconds(10);

    private DoubleTap() {
    }

    /** 이 시각 뒤에 저장된 같은 내용은 방금 누른 것이다 */
    public static LocalDateTime since() {
        return LocalDateTime.now().minus(WINDOW);
    }
}
