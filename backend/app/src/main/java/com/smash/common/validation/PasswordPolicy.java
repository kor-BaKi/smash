package com.smash.common.validation;

/**
 * 비밀번호 규칙 (한 곳): 8자 이상이고, 영문(a-z, A-Z) 1자 이상, 숫자(0-9) 1자 이상.
 * 특수문자는 있어도 되고 없어도 된다.
 *
 * 가입(SignupRequest)과 비밀번호 변경(ChangePasswordRequest)이 {@link ValidPassword}로 이 규칙을 같이 쓴다.
 * 로그인과 회원 탈퇴는 이 규칙을 검사하지 않는다 (규칙을 정하기 전에 만든 비밀번호로도 들어오고 탈퇴할 수 있어야 한다).
 * 규칙을 바꾸면 앱의 비밀번호 검사(frontend password_rule.dart)와 함께 바꾼다.
 */
public final class PasswordPolicy {

    public static final int MIN_LENGTH = 8;

    /** 규칙을 어겼을 때 응답의 message (code는 다른 입력 검증과 같은 INVALID_INPUT) */
    public static final String MESSAGE = "비밀번호는 8자 이상이며 영문과 숫자를 포함해야 해요.";

    private PasswordPolicy() {}

    /** 규칙을 지켰는가. null이나 빈 값은 규칙을 지키지 않은 것이다 */
    public static boolean isSatisfiedBy(String password) {
        if (password == null) return false;
        // 글자 수는 코드 포인트 기준이다 (이모지 한 글자도 한 글자)
        if (password.codePointCount(0, password.length()) < MIN_LENGTH) return false;
        boolean letter = false;
        boolean digit = false;
        for (int i = 0; i < password.length(); i++) {
            char c = password.charAt(i);
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) letter = true;
            if (c >= '0' && c <= '9') digit = true;
        }
        return letter && digit;
    }
}
