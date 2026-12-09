package com.smash.common.validation;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.smash.api.auth.ChangePasswordRequest;
import com.smash.api.auth.LoginRequest;
import com.smash.api.auth.SignupRequest;
import com.smash.api.auth.WithdrawRequest;
import jakarta.validation.ConstraintViolation;
import jakarta.validation.Validation;
import jakarta.validation.Validator;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 가입(SignupRequest)과 비밀번호 변경(ChangePasswordRequest)이 같은 규칙을 쓰고,
 * 로그인(LoginRequest)과 탈퇴(WithdrawRequest)는 규칙을 검사하지 않는다.
 */
class PasswordRuleRequestsTest {

    private static final Validator VALIDATOR = Validation.buildDefaultValidatorFactory().getValidator();
    private static final ObjectMapper MAPPER = new ObjectMapper();

    private static final String NOT_BLANK_SIGNUP = "비밀번호를 입력해주세요.";
    private static final String NOT_BLANK_CHANGE = "새 비밀번호를 입력해주세요.";

    private static <T> T read(Map<String, Object> json, Class<T> type) throws Exception {
        return MAPPER.readValue(MAPPER.writeValueAsString(json), type);
    }

    private static Map<String, Object> signupJson(String password) {
        Map<String, Object> m = new HashMap<>();
        m.put("code", "SMASH2025");
        m.put("studentNo", "20250001");
        m.put("password", password);
        return m;
    }

    private static Map<String, Object> changeJson(String newPassword) {
        Map<String, Object> m = new HashMap<>();
        m.put("currentPassword", "old-password1");
        m.put("newPassword", newPassword);
        return m;
    }

    private static List<String> messagesOf(Object request, String property) {
        return VALIDATOR.validate(request).stream()
                .filter(v -> v.getPropertyPath().toString().equals(property))
                .map(ConstraintViolation::getMessage)
                .collect(Collectors.toList());
    }

    private static List<String> signupMessages(String password) throws Exception {
        return messagesOf(read(signupJson(password), SignupRequest.class), "password");
    }

    private static List<String> changeMessages(String newPassword) throws Exception {
        return messagesOf(read(changeJson(newPassword), ChangePasswordRequest.class), "newPassword");
    }

    @ParameterizedTest(name = "가입과 변경 모두 통과: \"{0}\"")
    @ValueSource(strings = {"abcd1234", "ABCD1234", "a1aaaaaa", "Passw0rd#2025", "abcd1234!", "abcd 1234"})
    void 통과하는_값은_가입과_변경_모두_통과한다(String password) throws Exception {
        assertThat(signupMessages(password)).isEmpty();
        assertThat(changeMessages(password)).isEmpty();
    }

    @ParameterizedTest(name = "가입과 변경 모두 규칙 문구로 거부: \"{0}\"")
    @ValueSource(strings = {"abc1234", "abcdefgh", "abcdefghijk", "12345678", "123456789012", "!!!!1111", "1234!@#$"})
    void 규칙을_어기면_가입과_변경_모두_같은_문구로_거부한다(String password) throws Exception {
        assertThat(signupMessages(password)).containsExactly(PasswordPolicy.MESSAGE);
        assertThat(changeMessages(password)).containsExactly(PasswordPolicy.MESSAGE);
    }

    @ParameterizedTest(name = "가입과 변경 모두 입력 안내 문구로 거부: \"{0}\"")
    @NullSource
    @ValueSource(strings = {"", "        ", " "})
    void 비어_있으면_규칙_문구가_아니라_입력_안내_문구_하나만_나온다(String password) throws Exception {
        assertThat(signupMessages(password)).containsExactly(NOT_BLANK_SIGNUP);
        assertThat(changeMessages(password)).containsExactly(NOT_BLANK_CHANGE);
    }

    @Test
    @DisplayName("비밀번호가 아예 없는 요청(필드 생략)도 입력 안내 문구로 거부한다")
    void missingFieldIsRejected() throws Exception {
        Map<String, Object> signup = signupJson(null);
        signup.remove("password");
        assertThat(messagesOf(read(signup, SignupRequest.class), "password")).containsExactly(NOT_BLANK_SIGNUP);
        Map<String, Object> change = changeJson(null);
        change.remove("newPassword");
        assertThat(messagesOf(read(change, ChangePasswordRequest.class), "newPassword")).containsExactly(NOT_BLANK_CHANGE);
    }

    @Test
    @DisplayName("현재 비밀번호는 규칙을 검사하지 않는다 (옛 규칙으로 만든 비밀번호일 수 있다)")
    void currentPasswordIsNotChecked() throws Exception {
        Map<String, Object> json = changeJson("abcd1234");
        json.put("currentPassword", "pw12");
        assertThat(messagesOf(read(json, ChangePasswordRequest.class), "currentPassword")).isEmpty();
    }

    @ParameterizedTest(name = "로그인은 규칙으로 막히지 않는다: \"{0}\"")
    @ValueSource(strings = {"pw", "pw12", "abc1234", "abcdefgh", "12345678", "!!!!1111", "예전비번"})
    void 로그인은_규칙을_검사하지_않는다(String password) throws Exception {
        Map<String, Object> json = new HashMap<>();
        json.put("studentNo", "20250001");
        json.put("password", password);
        assertThat(messagesOf(read(json, LoginRequest.class), "password")).isEmpty();
    }

    @ParameterizedTest(name = "탈퇴는 규칙으로 막히지 않는다: \"{0}\"")
    @ValueSource(strings = {"pw", "pw12", "abc1234", "abcdefgh", "12345678", "!!!!1111", "예전비번"})
    void 탈퇴는_규칙을_검사하지_않는다(String password) throws Exception {
        Map<String, Object> json = new HashMap<>();
        json.put("password", password);
        assertThat(messagesOf(read(json, WithdrawRequest.class), "password")).isEmpty();
    }

    @Test
    @DisplayName("로그인과 탈퇴도 비어 있는 비밀번호는 예전처럼 입력 안내 문구로 거부한다 (규칙과 별개)")
    void loginAndWithdrawStillRequireNonBlank() throws Exception {
        Map<String, Object> login = new HashMap<>();
        login.put("studentNo", "20250001");
        login.put("password", "");
        assertThat(messagesOf(read(login, LoginRequest.class), "password")).containsExactly("비밀번호를 입력해주세요.");
        Map<String, Object> withdraw = new HashMap<>();
        withdraw.put("password", "  ");
        assertThat(messagesOf(read(withdraw, WithdrawRequest.class), "password")).containsExactly("비밀번호를 입력해주세요.");
    }
}
