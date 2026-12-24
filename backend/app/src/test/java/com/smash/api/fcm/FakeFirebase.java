package com.smash.api.fcm;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.api.client.http.HttpTransport;
import com.google.api.client.http.LowLevelHttpRequest;
import com.google.api.client.http.LowLevelHttpResponse;
import com.google.api.client.testing.http.MockLowLevelHttpResponse;
import com.google.auth.oauth2.AccessToken;
import com.google.auth.oauth2.GoogleCredentials;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * 진짜 Firebase SDK에서 네트워크만 가짜로 바꾼 것. SDK가 실제로 내보내는 요청을 그대로 읽는다.
 * 정적 메서드를 가짜로 바꾸는 방식과 달리 다른 스레드에서 보내는 것도 보인다.
 */
class FakeFirebase extends HttpTransport {

    /** 기기 하나에 나간 알림 하나 */
    record Sent(String token, String title, String body, Map<String, String> data) {
    }

    /** 보내기 직전에 할 일: 기다리거나 예외를 던진다. 던지면 보낸 것으로 세지 않는다 */
    interface OnSend {
        void accept(String token) throws Exception;
    }

    static final GoogleCredentials CREDENTIALS = GoogleCredentials.create(
            new AccessToken("test", new Date(System.currentTimeMillis() + 86_400_000L)));

    final List<Sent> sent = Collections.synchronizedList(new ArrayList<>());
    final List<String> threads = Collections.synchronizedList(new ArrayList<>());
    final List<List<Integer>> timeouts = Collections.synchronizedList(new ArrayList<>());
    volatile OnSend onSend = token -> { };

    void start(FirebaseOptions.Builder options) {
        stop();
        FirebaseApp.initializeApp(options.setProjectId("smash-test").setHttpTransport(this).build());
    }

    static void stop() {
        List.copyOf(FirebaseApp.getApps()).forEach(FirebaseApp::delete);
    }

    @Override
    protected LowLevelHttpRequest buildRequest(String method, String url) {
        return new LowLevelHttpRequest() {
            @Override
            public void addHeader(String name, String value) {
            }

            @Override
            public void setTimeout(int connectTimeout, int readTimeout) {
                timeouts.add(List.of(connectTimeout, readTimeout));
            }

            @Override
            public LowLevelHttpResponse execute() throws IOException {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                getStreamingContent().writeTo(out);
                JsonNode message = new ObjectMapper().readTree(out.toByteArray()).get("message");
                String token = message.get("token").asText();
                try {
                    onSend.accept(token);
                } catch (IOException | RuntimeException e) {
                    throw e;
                } catch (Exception e) {
                    throw new IllegalStateException(e);
                }
                Map<String, String> data = new TreeMap<>();
                message.path("data").fields().forEachRemaining(f -> data.put(f.getKey(), f.getValue().asText()));
                threads.add(Thread.currentThread().getName());
                sent.add(new Sent(token, message.at("/notification/title").asText(),
                        message.at("/notification/body").asText(), data));
                return new MockLowLevelHttpResponse().setContentType("application/json")
                        .setContent("{\"name\":\"projects/smash-test/messages/1\"}");
            }
        };
    }
}
