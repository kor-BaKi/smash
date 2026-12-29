package com.smash.common.validation;

import lombok.Getter;
import lombok.NoArgsConstructor;

/** 메모 추가 요청 (부원 메모, 지원서 메모) */
@Getter
@NoArgsConstructor
public class MemoRequest {

    private String content;

    /** 본문에 값이 있으면 본문, 없으면 옛 앱이 주소로 보낸 값 */
    public static String valueOf(MemoRequest body, String fromUrl) {
        return body != null && body.content != null ? body.content : fromUrl;
    }
}
