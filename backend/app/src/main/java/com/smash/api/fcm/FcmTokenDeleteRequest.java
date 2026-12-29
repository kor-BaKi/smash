package com.smash.api.fcm;

import lombok.Getter;
import lombok.NoArgsConstructor;

/** 기기 토큰 삭제 요청 */
@Getter
@NoArgsConstructor
public class FcmTokenDeleteRequest {

    private String token;

    /** 본문에 값이 있으면 본문, 없으면 옛 앱이 주소로 보낸 값 */
    public static String valueOf(FcmTokenDeleteRequest body, String fromUrl) {
        return body != null && body.token != null ? body.token : fromUrl;
    }
}
