package com.smash.api.application;

import lombok.Getter;
import lombok.NoArgsConstructor;

/** 지원서의 한 줄 메모 수정 요청 */
@Getter
@NoArgsConstructor
public class ApplicationMemoUpdateRequest {

    private String memo;

    /** 본문에 값이 있으면 본문, 없으면 옛 앱이 주소로 보낸 값 */
    public static String valueOf(ApplicationMemoUpdateRequest body, String fromUrl) {
        return body != null && body.memo != null ? body.memo : fromUrl;
    }
}
