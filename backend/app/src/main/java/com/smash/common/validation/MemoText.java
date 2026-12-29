package com.smash.common.validation;

import com.smash.common.exception.BusinessException;

import java.nio.charset.StandardCharsets;

/** 임원이 쓰는 메모의 길이 검사. 길이는 DB 열에 맞춘다. 메모 내용은 오류 문구와 로그에 넣지 않는다 */
public final class MemoText {

    static final int TEXT_MAX_BYTES = 65_535; // member_note.content, application_memo.content (TEXT)
    static final int VARCHAR_MAX = 255;       // application.memo (VARCHAR 255)

    private MemoText() {
    }

    /** 새로 추가하는 메모. 빈 메모는 받지 않는다 */
    public static String forNewMemo(String content) {
        if (content == null || content.isBlank()) {
            throw new BusinessException("INVALID_INPUT", "메모 내용을 입력해 주세요.");
        }
        if (content.getBytes(StandardCharsets.UTF_8).length > TEXT_MAX_BYTES) {
            throw tooLong();
        }
        return content;
    }

    /** 지원서의 한 줄 메모. 빈 글자는 메모를 지우는 뜻이라 받는다 */
    public static String forApplication(String memo) {
        if (memo == null) {
            throw new BusinessException("INVALID_INPUT", "메모 내용을 보내 주세요.");
        }
        if (memo.codePointCount(0, memo.length()) > VARCHAR_MAX) {
            throw tooLong();
        }
        return memo;
    }

    private static BusinessException tooLong() {
        return new BusinessException("INVALID_INPUT", "메모가 너무 깁니다. 줄여서 다시 입력해 주세요.");
    }
}
