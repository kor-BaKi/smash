package com.smash.auth;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.autoconfigure.EnableAutoConfiguration;
import org.springframework.boot.autoconfigure.jdbc.DataSourceAutoConfiguration;
import org.springframework.boot.autoconfigure.orm.jpa.HibernateJpaAutoConfiguration;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.verifyNoInteractions;

/**
 * 401과 403이 실제 서버에서 어떻게 나가는지. 진짜 톰캣으로 띄운다:
 * MockMvc는 오류를 /error로 다시 보내는 단계가 없어서, 403이 401로 바뀌던 문제가 보이지 않는다.
 */
@SpringBootTest(classes = AuthErrorResponseTest.App.class, webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"jwt.secret=" + AuthErrorResponseTest.SECRET, "jwt.access-expiration=1800000"})
class AuthErrorResponseTest {

    static final String SECRET = "0123456789012345678901234567890123456789012345678901234567890123";
    private static final String ADMIN_URL = "/api/v1/admin/probe";
    private static final String PHOTO_URL = "/files/photos/a.jpg";

    @Configuration
    @EnableAutoConfiguration(exclude = {DataSourceAutoConfiguration.class, HibernateJpaAutoConfiguration.class})
    @Import({SecurityConfig.class, JwtAuthenticationFilter.class, JwtProvider.class, GlobalExceptionHandler.class,
            Probe.class})
    static class App {
    }

    @RestController
    static class Probe {
        @GetMapping("/api/v1/admin/probe")
        String admin() {
            return "ok";
        }

        @GetMapping("/api/v1/probe/{code}")
        String fail(@PathVariable String code) {
            throw new BusinessException(code, "서비스 문구");
        }
    }

    @Autowired TestRestTemplate http;
    @Autowired JwtProvider jwt;
    @MockitoBean UserRepository userRepository;

    private ResponseEntity<String> call(String url, String token) {
        HttpHeaders headers = new HttpHeaders();
        if (token != null) {
            headers.set("Authorization", "Bearer " + token);
        }
        return http.exchange(url, HttpMethod.GET, new HttpEntity<>(headers), String.class);
    }

    private void userInDb(Role role) {
        given(userRepository.findById(any())).willReturn(Optional.of(User.builder()
                .studentNo("1").name("가").role(role).status(Status.ACTIVE).build()));
    }

    private static void assertError(ResponseEntity<String> response, int status, String code) throws Exception {
        assertThat(response.getStatusCode().value()).isEqualTo(status);
        assertThat(response.getHeaders().getContentType()).isNotNull()
                .satisfies(t -> assertThat(t.isCompatibleWith(MediaType.APPLICATION_JSON)).isTrue());
        JsonNode body = new ObjectMapper().readTree(response.getBody());
        assertThat(body.get("success").asBoolean()).isFalse();
        assertThat(body.get("data").isNull()).isTrue();
        assertThat(body.at("/error/code").asText()).isEqualTo(code);
        assertThat(body.at("/error/message").asText()).matches(".*[가-힣].*");
    }

    @ParameterizedTest
    @ValueSource(strings = {ADMIN_URL, PHOTO_URL})
    @DisplayName("로그인한 부원이 임원 주소를 부르면 403 FORBIDDEN이다")
    void member_forbidden(String url) throws Exception {
        userInDb(Role.MEMBER);

        assertError(call(url, jwt.generateAccessToken(1L, "MEMBER", null)), 403, "FORBIDDEN");
    }

    @Test
    @DisplayName("임원은 통과하고 사용자 조회도 하지 않는다")
    void admin_passes() {
        assertThat(call(ADMIN_URL, jwt.generateAccessToken(1L, "ADMIN", null)).getBody()).isEqualTo("ok");
        verifyNoInteractions(userRepository);
    }

    @ParameterizedTest
    @ValueSource(strings = {ADMIN_URL, PHOTO_URL, "/api/v1/probe/NOT_ACTIVE"})
    @DisplayName("토큰이 없거나, 만료됐거나, 망가졌거나, 갱신용 토큰이면 401 UNAUTHORIZED다 (앱이 이 401로 토큰을 갱신한다)")
    void notLoggedIn_unauthorized(String url) throws Exception {
        String expired = new JwtProvider(SECRET, -1000, 1000).generateAccessToken(1L, "ADMIN", null);
        String forged = new JwtProvider(SECRET.replace('0', 'x'), 60_000, 60_000).generateAccessToken(1L, "ADMIN", null);
        String refresh = new JwtProvider(SECRET, 60_000, 60_000).generateRefreshToken(1L);

        for (String token : new String[]{null, "abc", expired, forged, refresh}) {
            assertError(call(url, token), 401, "UNAUTHORIZED");
        }
    }

    @Test
    @DisplayName("방금 임원이 된 부원의 옛 토큰은 401이다: 앱이 토큰을 갱신해 새 권한으로 다시 부른다")
    void promotedMember_oldToken_unauthorized() throws Exception {
        userInDb(Role.ADMIN);

        assertError(call(ADMIN_URL, jwt.generateAccessToken(1L, "MEMBER", null)), 401, "UNAUTHORIZED");
        assertThat(call(ADMIN_URL, jwt.generateAccessToken(1L, "ADMIN", null)).getStatusCode().value()).isEqualTo(200);
    }

    @ParameterizedTest
    @ValueSource(strings = {"NOT_ACTIVE", "FORBIDDEN", "NOT_ALLOWED"})
    @DisplayName("서비스가 내는 기존 403은 코드와 문구가 그대로다")
    void businessForbidden_unchanged(String code) throws Exception {
        var response = call("/api/v1/probe/" + code, jwt.generateAccessToken(1L, "MEMBER", null));

        assertError(response, 403, code);
        assertThat(response.getBody()).contains("서비스 문구");
    }
}
