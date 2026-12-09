package com.smash.common.validation;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;

/** 비밀번호 규칙: 8자 이상, 영문 1자 이상, 숫자 1자 이상 (특수문자는 있어도 없어도 된다) */
class PasswordPolicyTest {

    @ParameterizedTest(name = "통과: \"{0}\"")
    @ValueSource(strings = {
            "abcd1234",           // 영문+숫자 8자, 특수문자 없음
            "ABCD1234",           // 대문자만 있어도 영문이다
            "a1aaaaaa",           // 정확히 8자
            "Passw0rd#2025",      // 영문+숫자+특수문자
            "abcd1234!",
            "abcd1234~",          // 예전에는 특수문자로 치지 않던 글자도 이제 그냥 허용된다
            "abcd 1234",          // 공백이 들어 있어도 된다
            "한글비밀번호a1",       // 다른 글자는 길이에만 센다
            "a1" + "가나다라마바사아",
            "abcdefghijklmnopqrstuvwxyz0123456789", // 긴 비밀번호(최대 길이 제한 없음)
    })
    void 통과한다(String password) {
        assertThat(PasswordPolicy.isSatisfiedBy(password)).isTrue();
    }

    @ParameterizedTest(name = "거부: \"{0}\"")
    @ValueSource(strings = {
            "abc1234",            // 7자
            "a1!a1!a",            // 7자(특수문자 포함)
            "abcdefgh",           // 영문만 8자
            "abcdefghijk",        // 영문만 11자
            "12345678",           // 숫자만 8자
            "123456789012",       // 숫자만 12자
            "!!!!1111",           // 특수문자와 숫자만
            "1234!@#$",           // 특수문자와 숫자만
            "한글한글한글한글1",     // 영문 없음 (한글은 영문이 아니다)
            "abcdefgh한글",        // 숫자 없음
            "",                   // 빈 값
            "        ",           // 공백만
    })
    void 거부한다(String password) {
        assertThat(PasswordPolicy.isSatisfiedBy(password)).isFalse();
    }

    @Test
    @DisplayName("null은 거부한다")
    void nullIsRejected() {
        assertThat(PasswordPolicy.isSatisfiedBy(null)).isFalse();
    }

    @Test
    @DisplayName("글자 수는 코드 포인트로 센다 (이모지 한 글자는 한 글자)")
    void lengthIsCountedInCodePoints() {
        // a1 + 이모지 5개 = 7자, 6개 = 8자
        assertThat(PasswordPolicy.isSatisfiedBy("a1😀😀😀😀😀")).isFalse();
        assertThat(PasswordPolicy.isSatisfiedBy("a1😀😀😀😀😀😀")).isTrue();
    }

    @Test
    @DisplayName("안내 문구는 규칙을 한눈에 보여 준다")
    void messageStatesTheRule() {
        assertThat(PasswordPolicy.MESSAGE).isEqualTo("비밀번호는 8자 이상이며 영문과 숫자를 포함해야 해요.");
        assertThat(PasswordPolicy.MIN_LENGTH).isEqualTo(8);
    }
}
