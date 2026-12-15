package com.smash.auth;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** 요청자 IP: 공인 주소로 바로 들어오면 헤더를 믿지 않고, 같은 서버나 사설망 프록시가 덧붙인 끝 값만 쓴다 */
class ClientIpResolverTest {

    @Test
    @DisplayName("공인 주소로 바로 연결하면 그 주소를 쓰고 X-Forwarded-For는 무시한다 (위조 방지)")
    void directConnectionIgnoresHeader() {
        assertThat(ClientIpResolver.resolve("203.0.113.7", "1.2.3.4")).isEqualTo("203.0.113.7");
    }

    @Test
    @DisplayName("Nginx(같은 서버)가 덧붙인 X-Forwarded-For의 끝 값을 쓴다. 앞 값은 요청자가 위조한 것일 수 있어 쓰지 않는다")
    void proxyAppendedLastEntry() {
        assertThat(ClientIpResolver.resolve("127.0.0.1", "9.9.9.9, 203.0.113.7")).isEqualTo("203.0.113.7");
        assertThat(ClientIpResolver.resolve("127.0.0.1", "203.0.113.7")).isEqualTo("203.0.113.7");
        assertThat(ClientIpResolver.resolve("172.31.14.223", "203.0.113.7")).isEqualTo("203.0.113.7");
    }

    @Test
    @DisplayName("프록시가 헤더를 안 붙여서 요청자를 알 수 없으면 null이다 (모두가 같은 주소로 보이는 것을 막는다)")
    void unknownBehindProxyWithoutHeader() {
        assertThat(ClientIpResolver.resolve("127.0.0.1", null)).isNull();
        assertThat(ClientIpResolver.resolve("127.0.0.1", "")).isNull();
        assertThat(ClientIpResolver.resolve("10.0.0.5", "192.168.0.9")).isNull();
    }

    @Test
    @DisplayName("헤더 끝 값이 IP 모양이 아니면 쓰지 않는다 (이름 조회도 하지 않는다)")
    void garbageHeader() {
        assertThat(ClientIpResolver.resolve("127.0.0.1", "evil.example.com")).isNull();
        assertThat(ClientIpResolver.resolve("127.0.0.1", "999.1.1.1")).isNull();
    }

    @Test
    @DisplayName("IPv6도 같다")
    void ipv6() {
        assertThat(ClientIpResolver.resolve("::1", "2001:db8::1")).isEqualTo("2001:db8:0:0:0:0:0:1");
        assertThat(ClientIpResolver.resolve("2001:db8::7", "1.2.3.4")).isEqualTo("2001:db8:0:0:0:0:0:7");
    }

    @Test
    @DisplayName("연결 주소를 모르면 null")
    void nullRemote() {
        assertThat(ClientIpResolver.resolve(null, "1.2.3.4")).isNull();
    }
}
