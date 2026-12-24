package com.smash.config;

import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyPairGenerator;
import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

class FcmConfigTest {

    @BeforeEach
    @AfterEach
    void deleteApps() {
        List.copyOf(FirebaseApp.getApps()).forEach(FirebaseApp::delete);
    }

    @Test
    @DisplayName("서버가 시작할 때 만드는 Firebase 앱에 연결 5초, 응답 10초 제한이 있다 (SDK 기본값 0은 무제한)")
    void initialize_setsTimeouts() throws Exception {
        String key = Base64.getEncoder().encodeToString(
                KeyPairGenerator.getInstance("RSA").generateKeyPair().getPrivate().getEncoded());
        String json = """
                {"type":"service_account","project_id":"smash-test","client_id":"1","private_key_id":"1",
                 "client_email":"test@example.com",
                 "private_key":"-----BEGIN PRIVATE KEY-----\\n%s\\n-----END PRIVATE KEY-----\\n"}""".formatted(key);

        new FcmConfig().initialize(new ByteArrayInputStream(json.getBytes(StandardCharsets.UTF_8)));

        FirebaseOptions options = FirebaseApp.getInstance().getOptions();
        assertThat(options.getConnectTimeout()).isEqualTo(5_000);
        assertThat(options.getReadTimeout()).isEqualTo(10_000);
    }
}
