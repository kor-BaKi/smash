package com.smash;

import com.google.firebase.FirebaseApp;
import com.smash.api.auth.AuthService;
import com.smash.api.fcm.FcmService;
import com.smash.domain.token.RefreshToken;
import com.smash.domain.token.RefreshTokenRepository;
import com.smash.domain.user.FcmToken;
import com.smash.domain.user.FcmTokenRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.time.LocalDateTime;
import java.util.Base64;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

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
	@Autowired
	private PlatformTransactionManager transactionManager;
	@Autowired
	private AuthService authService;
	@Autowired
	private FcmService fcmService;
	@Autowired
	private UserRepository userRepository;
	@Autowired
	private RefreshTokenRepository refreshTokenRepository;
	@Autowired
	private FcmTokenRepository fcmTokenRepository;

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

	@Test
	@DisplayName("로그아웃이 겹쳐도 모두 성공한다 (먼저 온 요청이 지운 뒤에 이어지는 요청)")
	void overlappingLogoutsSucceed() throws Exception {
		User user = userRepository.save(User.builder().studentNo("logout-overlap").name("겹침")
				.role(Role.MEMBER).status(Status.ACTIVE).build());
		try {
			assertOverlapSucceeds(user, () -> authService.logout(user.getId()));
			assertOverlapSucceeds(user, () -> fcmService.deleteToken(user.getId(), "overlap-token"));
			assertOverlapSucceeds(user, () -> fcmService.deleteToken(user.getId(), null));
		} finally {
			jdbcTemplate.update("DELETE FROM fcm_token WHERE user_id = ?", user.getId());
			jdbcTemplate.update("DELETE FROM refresh_token WHERE user_id = ?", user.getId());
			jdbcTemplate.update("DELETE FROM users WHERE id = ?", user.getId());
		}
	}

	/** 첫 요청이 행을 지우고 아직 커밋하지 않은 사이에 두 번째 요청이 들어오는 상황을 만든다 */
	private void assertOverlapSucceeds(User user, Runnable request) throws Exception {
		refreshTokenRepository.save(RefreshToken.builder().userId(user.getId()).token("t")
				.expiresAt(LocalDateTime.now().plusDays(1)).build());
		fcmTokenRepository.save(FcmToken.builder().user(user).token("overlap-token").deviceType("IOS").build());

		CompletableFuture<Void> second = new TransactionTemplate(transactionManager).execute(tx -> {
			jdbcTemplate.update("DELETE FROM refresh_token WHERE user_id = ?", user.getId());
			jdbcTemplate.update("DELETE FROM fcm_token WHERE user_id = ?", user.getId());
			CompletableFuture<Void> waiting = CompletableFuture.runAsync(request);
			// 첫 요청이 커밋하기 전이라 두 번째 요청은 끝나지 못하고 기다린다
			assertThatThrownBy(() -> waiting.get(1, TimeUnit.SECONDS)).isInstanceOf(TimeoutException.class);
			return waiting;
		});

		second.get(10, TimeUnit.SECONDS); // 실패하면 여기서 예외가 난다
		assertThat(refreshTokenRepository.findByUserId(user.getId())).isEmpty();
		assertThat(fcmTokenRepository.findByUser(user)).isEmpty();
	}

}
