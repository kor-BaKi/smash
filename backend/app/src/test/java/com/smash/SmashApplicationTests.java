package com.smash;

import com.google.firebase.FirebaseApp;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 서버 전체를 실제 MariaDB로 띄워 보는 테스트.
 * DB 주소는 환경 변수 SPRING_DATASOURCE_URL로 꼭 정해 줘야 한다. 없으면 건너뛰지 않고 실패한다
 * (application.yaml의 기본 주소인 내 컴퓨터의 3306에 실수로 연결해 테이블을 바꾸지 않게 하려는 것이다).
 * 나머지 키는 실행할 때마다 가짜로 만든다. Firebase 키는 build.gradle의 generateTestFirebaseKey가 만든다.
 */
@SpringBootTest(properties = "spring.datasource.driver-class-name=org.mariadb.jdbc.Driver")
@DirtiesContext // 끝나면 스케줄러와 DB 연결을 닫는다
class SmashApplicationTests {

	@Autowired
	private JdbcTemplate jdbcTemplate;

	@DynamicPropertySource
	static void testSettings(DynamicPropertyRegistry registry) {
		String url = System.getenv("SPRING_DATASOURCE_URL");
		if (url == null || url.isBlank()) {
			throw new IllegalStateException("테스트용 MariaDB 주소가 없습니다. 환경 변수 SPRING_DATASOURCE_URL, "
					+ "DB_USERNAME, DB_PASSWORD를 빈 테스트용 DB로 정해 주세요.");
		}
		registry.add("spring.datasource.url", () -> url);
		registry.add("jwt.secret", () -> randomBase64(48));
		registry.add("app.crypto.key", () -> randomBase64(32));
	}

	private static String randomBase64(int bytes) {
		byte[] value = new byte[bytes];
		new SecureRandom().nextBytes(value);
		return Base64.getEncoder().encodeToString(value);
	}

	@AfterAll
	static void closeFirebase() {
		FirebaseApp.getApps().forEach(FirebaseApp::delete);
	}

	@Test
	@DisplayName("서버 전체가 MariaDB와 가짜 키로 기동한다")
	void contextLoads() throws IOException {
		assertThat(jdbcTemplate.queryForObject("SELECT VERSION()", String.class)).contains("MariaDB");
		assertThat(FirebaseApp.getApps()).hasSize(1);
		// 개발자 컴퓨터에 진짜 키가 있어도 테스트는 가짜 키를 쓴다
		try (InputStream key = SmashApplication.class.getClassLoader()
				.getResourceAsStream("firebase-service-account.json")) {
			assertThat(new String(key.readAllBytes(), StandardCharsets.UTF_8)).contains("\"smash-test\"");
		}
	}

}
