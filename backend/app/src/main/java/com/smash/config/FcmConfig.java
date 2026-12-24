package com.smash.config;

import com.google.auth.oauth2.GoogleCredentials;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import org.springframework.context.annotation.Configuration;

import javax.annotation.PostConstruct;
import java.io.IOException;
import java.io.InputStream;

//    Spring Boot 서버에서 FCM으로 푸시 알림을 보내려면
//    Firebase Admin SDK를 초기화해야 합니다.
//
//    Firebase Admin SDK는 서버에서 Firebase 서비스를
//    사용할 수 있게 해주는 라이브러리입니다.
//    초기화 없이는 FCM 메시지를 보낼 수 없습니다.

@Configuration
public class FcmConfig {

    // 알림 요청 하나의 제한 시간. SDK 기본값은 둘 다 0(무제한)이라, 응답이 없으면 알림 스레드가 영영 묶인다.
    // 연결은 5초, 연결된 뒤 응답은 10초 동안 아무것도 오지 않으면 그 기기만 실패로 넘긴다.
    // 둘을 더해도 종료 대기(PushDispatcher.SHUTDOWN_WAIT 40초)보다 짧아, 종료할 때 멈춰 있던 요청도 대기 시간 안에 끝난다.
    // 시간 초과는 SDK가 다시 보내지 않는다 (같은 알림이 두 번 가지 않게). 503 응답의 재시도는 이 제한과 별개다.
    static final int CONNECT_TIMEOUT_MILLIS = 5_000;
    static final int READ_TIMEOUT_MILLIS = 10_000;

    public static FirebaseOptions.Builder options(GoogleCredentials credentials) {
        return FirebaseOptions.builder()
                .setCredentials(credentials)
                .setConnectTimeout(CONNECT_TIMEOUT_MILLIS)
                .setReadTimeout(READ_TIMEOUT_MILLIS);
    }

    @PostConstruct // Spring이 이 Bean을 생성한 직후 자동으로 이 메서드를 실행
    public void initialize() throws IOException {
        initialize(getClass().getClassLoader().getResourceAsStream("firebase-service-account.json"));
    }

    // 키 파일을 받는 버전: 진짜 키 없이 설정을 확인하는 테스트를 위해 분리
    void initialize(InputStream serviceAccount) throws IOException {
//        아까 resources 폴더에 넣은 JSON 파일을 읽어옵니다.
//        이 JSON 파일 안에는:
//          - Firebase 프로젝트 ID
//          - 비공개 키
//          - 클라이언트 이메일
//        등이 들어 있습니다.
//
//        이것으로 서버가 Firebase에 인증합니다.
//        (구글에게 "나는 smash 프로젝트 서버야"라고 증명)

        FirebaseOptions options = options(GoogleCredentials.fromStream(serviceAccount)).build();
        // JSON 파일로 Google 인증 정보를 만들고
        // Firebase 옵션에 설정합니다.

        if (FirebaseApp.getApps().isEmpty()) {
            FirebaseApp.initializeApp(options);
        }
        // FirebaseApp이 이미 초기화됐는지 확인합니다.
        // 서버 재시작 없이 핫 리로드 등으로 중복 초기화가
        // 발생할 수 있어서 방어 코드로 넣었습니다.
        //
        // 비어있을 때만 초기화 → 중복 초기화 방지
    }
}

// [전체 흐름]
// 서버 시작
//  → Spring이 FcmConfig Bean 생성
//  → @PostConstruct로 initialize() 자동 실행
//  → firebase-service-account.json 파일 읽기
//  → Google 인증 정보 생성
//  → Firebase Admin SDK 초기화 완료
//  → 이제 서버에서 FCM 메시지 전송 가능