package com.smash.api.request;

import com.smash.api.admin.AdminMemberController;
import com.smash.api.admin.AdminMemberService;
import com.smash.api.application.ApplicationController;
import com.smash.api.application.ApplicationService;
import com.smash.api.fcm.FcmController;
import com.smash.api.fcm.FcmService;
import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.user.Role;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.http.HttpMethod.DELETE;
import static org.springframework.http.HttpMethod.PATCH;
import static org.springframework.http.HttpMethod.POST;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 메모와 기기 토큰: 새 앱은 본문으로, 이미 설치된 앱은 주소로 보낸다. 둘 다 받는다 */
@WebMvcTest({AdminMemberController.class, ApplicationController.class, FcmController.class})
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class RequestBodyWebTest {

    private static final String NOTE = "/api/v1/admin/members/5/notes";
    private static final String MEMO_ADD = "/api/v1/admin/applications/7/memos";
    private static final String MEMO_EDIT = "/api/v1/admin/applications/7/memo";
    private static final String TOKEN = "/api/v1/fcm/token";

    @Autowired MockMvc mvc;
    @MockitoBean AdminMemberService memberService;
    @MockitoBean ApplicationService applicationService;
    @MockitoBean FcmService fcmService;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    @BeforeEach
    void admin() {
        when(jwtProvider.isValid("admin")).thenReturn(true);
        when(jwtProvider.isAccessToken("admin")).thenReturn(true);
        when(jwtProvider.getUserId("admin")).thenReturn(11L);
        when(jwtProvider.getRole("admin")).thenReturn("ADMIN");
        when(userRepository.findById(11L)).thenReturn(Optional.of(User.builder().role(Role.ADMIN).build()));
    }

    /** 앱은 본문이 없을 때도 Content-Type을 application/json으로 보낸다 */
    private ResultActions send(HttpMethod method, String path, String name, String fromUrl, String body) throws Exception {
        MockHttpServletRequestBuilder r = request(method, path)
                .header("Authorization", "Bearer admin").contentType(MediaType.APPLICATION_JSON);
        if (fromUrl != null) r.queryParam(name, fromUrl);
        if (body != null) r.content(body);
        return mvc.perform(r);
    }

    @Test
    @DisplayName("옛 방식(주소)을 그대로 받는다")
    void fromUrl() throws Exception {
        send(POST, NOTE, "content", "주소 메모", null).andExpect(status().isOk());
        send(POST, MEMO_ADD, "content", "주소 메모", null).andExpect(status().isOk());
        send(PATCH, MEMO_EDIT, "memo", "주소 메모", null).andExpect(status().isOk());
        send(DELETE, TOKEN, "token", "url-token", null).andExpect(status().isOk());

        verify(memberService).addNote(5L, 11L, "주소 메모");
        verify(applicationService).addMemo(eq(7L), eq("주소 메모"), any());
        verify(applicationService).updateMemo(7L, "주소 메모");
        verify(fcmService).deleteToken(11L, "url-token");
    }

    @Test
    @DisplayName("새 방식(본문)을 받고, 둘 다 오면 본문을 쓴다")
    void fromBody() throws Exception {
        send(POST, NOTE, "content", null, "{\"content\":\"본문 메모\"}").andExpect(status().isOk());
        send(POST, MEMO_ADD, "content", "주소 메모", "{\"content\":\"본문 메모\"}").andExpect(status().isOk());
        send(PATCH, MEMO_EDIT, "memo", "주소 메모", "{\"memo\":\"본문 메모\"}").andExpect(status().isOk());
        send(DELETE, TOKEN, "token", "url-token", "{\"token\":\"body-token\"}").andExpect(status().isOk());

        verify(memberService).addNote(5L, 11L, "본문 메모");
        verify(applicationService).addMemo(eq(7L), eq("본문 메모"), any());
        verify(applicationService).updateMemo(7L, "본문 메모");
        verify(fcmService).deleteToken(11L, "body-token");
    }

    @Test
    @DisplayName("토큰 없이 삭제하면 토큰 없음으로 넘긴다 (내 모든 기기)")
    void tokenMissing() throws Exception {
        send(DELETE, TOKEN, "token", null, null).andExpect(status().isOk());
        verify(fcmService).deleteToken(11L, null);
    }

    @Test
    @DisplayName("새 메모가 비었거나 없으면 400이고 저장하지 않는다")
    void blankNewMemo() throws Exception {
        for (String path : new String[]{NOTE, MEMO_ADD}) {
            for (String body : new String[]{null, "{}", "{\"content\":\"\"}", "{\"content\":\"  \"}"}) {
                send(POST, path, "content", null, body).andExpect(status().isBadRequest())
                        .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
            }
        }
        verifyNoInteractions(memberService, applicationService);
    }

    @Test
    @DisplayName("지원서의 한 줄 메모는 빈 글자로 지울 수 있고, 값이 없으면 400이다")
    void applicationMemoClear() throws Exception {
        send(PATCH, MEMO_EDIT, "memo", null, "{}").andExpect(status().isBadRequest());
        verifyNoInteractions(applicationService);
        send(PATCH, MEMO_EDIT, "memo", null, "{\"memo\":\"\"}").andExpect(status().isOk());
        verify(applicationService).updateMemo(7L, "");
    }

    @Test
    @DisplayName("DB 열에 들어가는 길이까지만 받는다: 새 메모 65,535바이트, 한 줄 메모 255자")
    void length() throws Exception {
        String fits = "가".repeat(21_845); // 한글 한 글자는 3바이트
        send(POST, NOTE, "content", null, "{\"content\":\"" + fits + "\"}").andExpect(status().isOk());
        send(POST, NOTE, "content", null, "{\"content\":\"" + fits + "a\"}").andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        verify(memberService).addNote(5L, 11L, fits);

        String line = "가".repeat(254) + "🏸"; // 그림 글자도 한 글자다
        send(PATCH, MEMO_EDIT, "memo", null, "{\"memo\":\"" + line + "\"}").andExpect(status().isOk());
        send(PATCH, MEMO_EDIT, "memo", null, "{\"memo\":\"" + line + "a\"}").andExpect(status().isBadRequest());
        verify(applicationService).updateMemo(7L, line);
    }
}
