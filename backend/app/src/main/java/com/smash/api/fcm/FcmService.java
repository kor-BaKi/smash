package com.smash.api.fcm;

import com.google.firebase.messaging.*;
import com.smash.common.exception.BusinessException;
import com.smash.domain.token.RefreshTokenRepository;
import com.smash.domain.user.*;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Map;

@Service
@Slf4j
@RequiredArgsConstructor
public class FcmService {

    private final FcmTokenRepository fcmTokenRepository;
    private final UserRepository userRepository;
    private final UserNotificationSettingRepository notificationSettingRepository;
    private final RefreshTokenRepository refreshTokenRepository;

    /**
     * FCM 토큰 저장/업데이트. 같은 부원의 요청은 부원 잠금으로 차례로 처리된다.
     *
     * @param sessionId 요청한 액세스 토큰의 로그인. 지금 로그인이 아니면 401이다: 새 기기에서 로그인한 뒤에도 옛 기기의
     *                  액세스 토큰은 30분까지 살아 있어, 그 사이 옛 기기가 앱을 켜면 다시 등록된다. 401을 받은 앱은 로그인을
     *                  갱신해 다시 보내므로, 지금 기기의 요청이 갱신과 엇갈렸을 때도 등록된다.
     *                  null은 이 값을 넣기 전에 발급한 토큰이다 (배포하고 30분이 지나면 없다)
     */
    @Transactional
    public void saveToken(Long userId, String token, String deviceType, String sessionId) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new RuntimeException("유저를 찾을 수 없습니다."));

        if (sessionId != null && refreshTokenRepository.findByUserIdForShare(userId)
                .filter(login -> login.isSession(sessionId)).isEmpty()) {
            throw new BusinessException("UNAUTHORIZED", "로그인이 만료됐어요. 다시 로그인해 주세요.");
        }

        if (fcmTokenRepository.assign(token, user, deviceType) == 0) {
            fcmTokenRepository.save(FcmToken.builder().user(user).token(token).deviceType(deviceType).build());
        }
        // 계정의 로그인은 하나뿐이라, 지금 로그인한 기기가 등록하면 나머지는 옛 기기나 이 기기의 바뀌기 전 토큰이다.
        // sessionId가 없으면 옛 기기일 수도 있어서 지우지 않는다
        if (sessionId != null) {
            fcmTokenRepository.deleteOthersOfUser(userId, token);
        }

        // 알림 설정 기본값 생성 (최초 로그인 시)
        if (notificationSettingRepository.findByUser(user).isEmpty()) {
            notificationSettingRepository.save(UserNotificationSetting.builder().user(user).build());
        }
    }

    // 특정 유저에게 알림 전송
    // data: 앱이 알림을 눌렀을 때 이동할 화면 정보 (PushData 참고, 값은 모두 문자열)
    public void sendToUser(Long userId, String title, String body, Map<String, String> data) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new RuntimeException("유저를 찾을 수 없습니다."));

        List<FcmToken> tokens = fcmTokenRepository.findByUser(user);
        PushTally.count("userId=" + userId, () -> tokens.forEach(t -> sendMessage(t.getToken(), title, body, data)));
    }

    // 투표 알림 - 전체 유저 중 투표 알림 ON인 유저에게만 전송. 한 명이 실패해도 나머지에게는 계속 보낸다
    public void sendPollNotification(String title, String body, Map<String, String> data) {
        List<User> users = userRepository.findAll();
        for (User user : users) {
            if (Thread.currentThread().isInterrupted()) {
                log.warn("서버 종료로 투표 알림을 멈춥니다");
                break;
            }
            try {
                notificationSettingRepository.findByUser(user).ifPresent(setting -> {
                    if (setting.isPollNotification()) {
                        sendToUser(user.getId(), title, body, data);
                    }
                });
            } catch (Exception e) {
                // 예외 메시지에는 이름이나 기기 토큰이 섞일 수 있어 종류만 남긴다
                log.warn("투표 알림 전송 실패: userId={}, 오류={}", user.getId(), e.getClass().getSimpleName());
            }
        }
    }

    // 정산 알림 - 특정 유저가 정산 알림 ON이면 전송
    public void sendSettlementNotification(Long userId, String title, String body,
                                           Map<String, String> data) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new RuntimeException("유저를 찾을 수 없습니다."));

        notificationSettingRepository.findByUser(user).ifPresent(setting -> {
            if (setting.isSettlementNotification()) {
                sendToUser(userId, title, body, data);
            }
        });
    }

    // 활동 알림 - 특정 유저가 활동 알림 ON이면 전송
    public void sendActivityNotificationToUser(Long userId, String title, String body,
                                               Map<String, String> data) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new RuntimeException("유저를 찾을 수 없습니다."));

        notificationSettingRepository.findByUser(user).ifPresent(setting -> {
            if (setting.isActivityNotification()) {
                sendToUser(userId, title, body, data);
            }
        });
    }

    // 전체 유저에게 알림 전송 (설정 무관)
    public void sendToAll(String title, String body) {
        List<FcmToken> tokens = fcmTokenRepository.findAll();
        PushTally.count("전체", () -> tokens.forEach(t -> sendMessage(t.getToken(), title, body, Map.of())));
    }

    // 제목과 본문(notification)은 그대로 두고, data가 있으면 함께 담는다
    static Message buildMessage(String token, String title, String body, Map<String, String> data) {
        Message.Builder builder = Message.builder()
                .setNotification(Notification.builder()
                        .setTitle(title)
                        .setBody(body)
                        .build())
                .setToken(token);

        if (data != null && !data.isEmpty()) {
            builder.putAllData(data);
        }
        return builder.build();
    }

    // FCM 메시지 전송. 결과는 세기만 하고, 로그는 알림 한 건이 끝날 때 PushTally가 한 줄로 남긴다
    private void sendMessage(String token, String title, String body, Map<String, String> data) {
        try {
            Message message = buildMessage(token, title, body, data);

            FirebaseMessaging.getInstance().send(message);
            PushTally.success();
        } catch (FirebaseMessagingException e) {
            MessagingErrorCode code = e.getMessagingErrorCode();
            PushTally.failure(String.valueOf(code == null ? e.getErrorCode() : code)); // 문구에는 토큰이 섞일 수 있어 종류만

            // 앱 삭제·재설치로 더 이상 유효하지 않은 토큰은 정리한다
            if (code == MessagingErrorCode.UNREGISTERED) {
                fcmTokenRepository.deleteByToken(token);
            }
        } catch (RuntimeException e) {
            PushTally.failure(e.getClass().getSimpleName());
            throw e;
        }
    }

    // 로그아웃 시 토큰 삭제. 토큰이 없으면 내 모든 기기의 토큰을 지운다.
    // 유저를 먼저 읽지 않는다: 로그아웃이 겹치면 읽은 뒤 바뀐 행을 지우다가 MariaDB가 1020 오류를 낸다
    @Transactional
    public void deleteToken(Long userId, String token) {
        if (token == null || token.isBlank()) {
            fcmTokenRepository.deleteAllOfUser(userId);
        } else {
            fcmTokenRepository.deleteOneOfUser(userId, token);
        }
    }
}
