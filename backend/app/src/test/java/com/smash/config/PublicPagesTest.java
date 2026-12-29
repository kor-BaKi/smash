package com.smash.config;

import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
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
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

import static org.assertj.core.api.Assertions.assertThat;

/** 스토어에 등록하는 공개 페이지: 처리방침 두 벌의 내용이 같고, 로그인 없이 열린다 */
@SpringBootTest(classes = PublicPagesTest.App.class, webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"jwt.secret=0123456789012345678901234567890123456789012345678901234567890123",
                "jwt.access-expiration=1800000"})
class PublicPagesTest {

    @Configuration
    @EnableAutoConfiguration(exclude = {DataSourceAutoConfiguration.class, HibernateJpaAutoConfiguration.class})
    @Import({SecurityConfig.class, JwtAuthenticationFilter.class, JwtProvider.class})
    static class App {
    }

    @MockitoBean
    UserRepository userRepository;

    @Autowired
    TestRestTemplate rest;

    @Test
    @DisplayName("서버의 처리방침은 기준 파일(docs/privacy.html)과 내용이 같다")
    void privacyPageMatchesDocs() throws IOException {
        // 테스트는 backend/app에서 실행된다
        String docs = Files.readString(Path.of("../../docs/privacy.html"), StandardCharsets.UTF_8);
        String server = Files.readString(Path.of("src/main/resources/static/privacy.html"), StandardCharsets.UTF_8);

        assertThat(server)
                .as("docs/privacy.html이 기준입니다. 고친 뒤 backend/app/src/main/resources/static/privacy.html에 그대로 복사해 주세요")
                .isEqualTo(docs);
    }

    @ParameterizedTest
    @ValueSource(strings = {"/privacy.html", "/delete-account.html", "/apply.html"})
    @DisplayName("공개 페이지는 로그인 없이 열린다")
    void publicPagesOpenWithoutLogin(String path) {
        ResponseEntity<String> response = rest.getForEntity(path, String.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(response.getHeaders().getContentType()).asString().startsWith("text/html");
        assertThat(response.getBody()).contains("SMASH");
    }

    @Test
    @DisplayName("웹 지원서는 제출 단추 위에서 사용 목적을 알리고, 처리방침을 새 창으로 연다")
    void applyPageShowsPrivacyNoteAboveSubmit() {
        String page = rest.getForObject("/apply.html", String.class);

        int note = page.indexOf("제출하면 이름, 학번, 학과, 전화번호와 답변을 부원 모집에 사용해요.");
        int link = page.indexOf("<a href=\"/privacy.html\" target=\"_blank\" rel=\"noopener\">");
        assertThat(note).isPositive();
        assertThat(link).isGreaterThan(note);
        assertThat(page.indexOf("id=\"submitBtn\"")).isGreaterThan(link);
    }
}
