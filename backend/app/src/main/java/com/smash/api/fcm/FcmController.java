package com.smash.api.fcm;

import com.smash.common.exception.DbConflict;
import com.smash.common.response.ApiResponse;
import io.swagger.v3.oas.annotations.Parameter;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequiredArgsConstructor
@RequestMapping("/api/v1/fcm")
public class FcmController {

    private static final int SAVE_ATTEMPTS = 3;

    private final FcmService fcmService;

    // FCM 토큰 저장
    @PostMapping("/token")
    public ResponseEntity<ApiResponse<Void>> saveToken(
            @AuthenticationPrincipal Long userId,
            Authentication authentication,
            @RequestBody FcmTokenRequest request
    ) {
        saveToken(userId, request, (String) authentication.getDetails(), SAVE_ATTEMPTS);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    /**
     * 서로 다른 부원이 같은 기기의 토큰을 함께 저장하면 부원 잠금으로는 막지 못해 교착이나 중복 키가 날 수 있다.
     * 다시 시도해도 되는 이유: 몇 번을 해도 결과가 같고, 실패한 시도는 모두 취소되며, 알림을 보내지 않는다.
     */
    private void saveToken(Long userId, FcmTokenRequest request, String sessionId, int attemptsLeft) {
        try {
            fcmService.saveToken(userId, request.getToken(), request.getDeviceType(), sessionId);
        } catch (RuntimeException e) {
            if (attemptsLeft <= 1 || !DbConflict.isConflict(e)) {
                throw e;
            }
            saveToken(userId, request, sessionId, attemptsLeft - 1);
        }
    }

    // FCM 토큰 삭제 (로그아웃 시). 토큰을 보내지 않으면 내 모든 기기의 토큰을 지운다
    @DeleteMapping("/token")
    public ResponseEntity<ApiResponse<Void>> deleteToken(
            @AuthenticationPrincipal Long userId,
            // 옛 앱용. 개인정보가 주소에 남으므로 앱이 모두 바뀌면 지운다
            @Parameter(deprecated = true) @RequestParam(required = false) String token,
            @RequestBody(required = false) FcmTokenDeleteRequest request
    ) {
        fcmService.deleteToken(userId, FcmTokenDeleteRequest.valueOf(request, token));
        return ResponseEntity.ok(ApiResponse.success(null));
    }
}
