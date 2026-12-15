package com.smash.api.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.common.validation.PasswordPolicy;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.Map;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * HTTP 수준: 가입과 변경은 규칙을 어기면 400(INVALID_INPUT, 같은 문구)이고 서비스를 부르지 않는다.
 * 로그인과 탈퇴는 옛 비밀번호(짧거나 영문만 등)도 서비스까지 간다.
 */
class PasswordRuleWebTest {

    private static final ObjectMapper MAPPER = new ObjectMapper();

    private AuthService authService;
    private WithdrawalService withdrawalService;
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        authService = mock(AuthService.class);
        withdrawalService = mock(WithdrawalService.class);
        mvc = MockMvcBuilders
                .standaloneSetup(new AuthController(authService), new MeController(authService, withdrawalService))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private String json(Map<String, Object> body) throws Exception {
        return MAPPER.writeValueAsString(body);
    }

    @ParameterizedTest
    @ValueSource(strings = {"abc1234", "abcdefgh", "12345678", "!!!!1111"})
    @DisplayName("가입: 규칙을 어기면 400 INVALID_INPUT과 규칙 문구, 서비스를 부르지 않는다")
    void signupRejectsRuleViolations(String password) throws Exception {
        mvc.perform(post("/api/v1/auth/signup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("code", "SMASH2025", "studentNo", "20250001", "password", password))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"))
                .andExpect(jsonPath("$.error.message").value(PasswordPolicy.MESSAGE));
        verify(authService, never()).signup(any(), any());
    }

    @ParameterizedTest
    @ValueSource(strings = {"abcd1234", "Passw0rd#2025"})
    @DisplayName("가입: 규칙을 지키면 서비스까지 간다 (특수문자가 없어도 된다)")
    void signupAcceptsValid(String password) throws Exception {
        mvc.perform(post("/api/v1/auth/signup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("code", "SMASH2025", "studentNo", "20250001", "password", password))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(authService).signup(any(), any());
    }

    @ParameterizedTest
    @ValueSource(strings = {"abc1234", "abcdefgh", "12345678", "!!!!1111"})
    @DisplayName("비밀번호 변경: 규칙을 어기면 400 INVALID_INPUT과 같은 규칙 문구, 서비스를 부르지 않는다")
    void changeRejectsRuleViolations(String newPassword) throws Exception {
        mvc.perform(patch("/api/v1/auth/password")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("currentPassword", "old-pw1", "newPassword", newPassword))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"))
                .andExpect(jsonPath("$.error.message").value(PasswordPolicy.MESSAGE));
        verify(authService, never()).changePassword(any(), any());
    }

    @ParameterizedTest
    @ValueSource(strings = {"abcd1234", "Passw0rd#2025"})
    @DisplayName("비밀번호 변경: 규칙을 지키면 서비스까지 간다")
    void changeAcceptsValid(String newPassword) throws Exception {
        mvc.perform(patch("/api/v1/auth/password")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("currentPassword", "pw12", "newPassword", newPassword))))
                .andExpect(status().isOk());
        verify(authService).changePassword(any(), any());
    }

    @Test
    @DisplayName("가입과 변경: 비어 있는 비밀번호는 예전과 같은 입력 안내 문구다")
    void blankKeepsTheOldMessages() throws Exception {
        mvc.perform(post("/api/v1/auth/signup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("code", "SMASH2025", "studentNo", "20250001", "password", "  "))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.message").value("비밀번호를 입력해주세요."));
        mvc.perform(patch("/api/v1/auth/password")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("currentPassword", "pw12", "newPassword", ""))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.message").value("새 비밀번호를 입력해주세요."));
    }

    @ParameterizedTest
    @ValueSource(strings = {"pw12", "abcdefgh", "12345678", "예전비번"})
    @DisplayName("로그인: 옛 규칙의 비밀번호도 규칙 때문에 막히지 않고 서비스까지 간다")
    void loginIsNotBlockedByTheRule(String password) throws Exception {
        mvc.perform(post("/api/v1/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("studentNo", "20250001", "password", password))))
                .andExpect(status().isOk());
        verify(authService).login(any());
    }

    @ParameterizedTest
    @ValueSource(strings = {"pw12", "abcdefgh", "12345678", "예전비번"})
    @DisplayName("회원 탈퇴: 옛 규칙의 비밀번호도 규칙 때문에 막히지 않고 서비스까지 간다")
    void withdrawIsNotBlockedByTheRule(String password) throws Exception {
        mvc.perform(post("/api/v1/me/withdraw")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(Map.of("password", password))))
                .andExpect(status().isOk());
        verify(withdrawalService).withdraw(any(), any());
    }
}
