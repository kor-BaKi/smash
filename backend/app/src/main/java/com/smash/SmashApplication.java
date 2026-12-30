package com.smash;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.scheduling.annotation.EnableScheduling;

import java.util.Map;
import java.util.TimeZone;

@SpringBootApplication
@EnableScheduling // Spring에게 "이 앱에서 스케줄러를 쓴다"라고 알림 이게 없으면 @Schedule 동작 안함
public class SmashApplication {

	// 하이버네이트와 MariaDB 드라이버는 DB 오류 문구를 저마다 그대로 로그에 남긴다
	static final String HIBERNATE_ERROR_LOG = "logging.level.org.hibernate.engine.jdbc.spi.SqlExceptionHelper";
	static final String DRIVER_ERROR_LOG = "logging.level.org.mariadb.jdbc.message.server.ErrorPacket";

	public static void main(String[] args) {
		// 서버 OS 시간대와 무관하게 KST로 고정 (투표 마감 판정, 스케줄러가 LocalDate/LocalTime.now() 사용)
		TimeZone.setDefault(TimeZone.getTimeZone("Asia/Seoul"));
		SpringApplication application = new SpringApplication(SmashApplication.class);
		// DB 오류 문구에는 학번이나 기기 토큰이 들어 있을 수 있다 (예: 중복 키 오류). 오류 자체는 GlobalExceptionHandler가 남긴다.
		// 운영은 이 저장소의 application.yaml을 쓰지 않으므로 여기서 정한다
		application.setDefaultProperties(Map.of(HIBERNATE_ERROR_LOG, "OFF", DRIVER_ERROR_LOG, "OFF"));
		application.run(args);
	}

}
