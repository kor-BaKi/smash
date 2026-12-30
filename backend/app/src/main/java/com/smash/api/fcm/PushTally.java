package com.smash.api.fcm;

import lombok.extern.slf4j.Slf4j;

import java.util.Map;
import java.util.TreeMap;
import java.util.function.Supplier;

/**
 * 알림 한 건이 기기 몇 대에 성공하고 실패했는지 세어 한 줄로 남긴다. 기기 토큰, FCM 메시지 id, 오류 문구는 남기지 않는다.
 * 한 건을 보내는 동안은 스레드 하나만 쓰므로 세는 곳을 스레드에 둔다. 안에서 또 부르면 바깥 것에 함께 센다.
 */
@Slf4j
public final class PushTally {

    private static final ThreadLocal<PushTally> CURRENT = new ThreadLocal<>();

    private int succeeded;
    private final Map<String, Integer> failed = new TreeMap<>(); // FCM 오류 종류별

    private PushTally() {
    }

    /** @param what 로그에 남길 설명. id만 넣는다 (이름, 학번, 금액, 계좌, 기기 토큰 금지) */
    public static <T> T count(String what, Supplier<T> sending) {
        if (CURRENT.get() != null) {
            return sending.get();
        }
        PushTally tally = new PushTally();
        CURRENT.set(tally);
        try {
            return sending.get();
        } finally {
            CURRENT.remove();
            tally.write(what);
        }
    }

    public static void count(String what, Runnable sending) {
        count(what, () -> {
            sending.run();
            return null;
        });
    }

    static void success() {
        CURRENT.get().succeeded++;
    }

    static void failure(String reason) {
        CURRENT.get().failed.merge(reason, 1, Integer::sum);
    }

    private void write(String what) {
        int failures = failed.values().stream().mapToInt(Integer::intValue).sum();
        if (failures > 0) {
            log.warn("알림 전송: {}, 성공 {}, 실패 {} {}", what, succeeded, failures, failed);
        } else if (succeeded > 0) {
            log.info("알림 전송: {}, 성공 {}, 실패 0", what, succeeded);
        }
    }
}
