package com.smash.api.auth;

import org.springframework.stereotype.Component;

import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;

/**
 * 방금 한 갱신의 답을 잠깐 기억한다. 같은 토큰으로 갱신이 겹치거나 응답을 받지 못해 다시 보냈을 때 같은 답을 준다.
 * 메모리에만 둔다: 서버를 다시 시작하면 잊고, 그때의 겹친 요청은 예전처럼 401이다. 옛 토큰은 해시로만 갖고 있는다
 */
@Component
public class RecentRefreshes {

    private static final long KEEP_NANOS = Duration.ofSeconds(60).toNanos();

    private record Entry(AuthResponse response, long savedAt) {
        boolean isFresh() {
            return System.nanoTime() - savedAt < KEEP_NANOS;
        }
    }

    private final Map<String, Entry> byOldToken = new ConcurrentHashMap<>();

    void remember(String oldTokenHash, AuthResponse response) {
        byOldToken.values().removeIf(entry -> !entry.isFresh());
        byOldToken.put(oldTokenHash, new Entry(response, System.nanoTime()));
    }

    Optional<AuthResponse> find(String oldTokenHash) {
        return Optional.ofNullable(byOldToken.get(oldTokenHash)).filter(Entry::isFresh).map(Entry::response);
    }
}
