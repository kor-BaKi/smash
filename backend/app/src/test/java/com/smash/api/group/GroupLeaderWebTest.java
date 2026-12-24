package com.smash.api.group;

import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.BusinessException;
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
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 조장/부조장 API의 HTTP 계약: 옛 앱의 요청이 그대로 동작하고, 오류 코드가 상태 코드로 나간다 (서비스는 목) */
@WebMvcTest(GroupController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class GroupLeaderWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean GroupService service;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    @BeforeEach
    void tokens() {
        when(jwtProvider.isValid("admin")).thenReturn(true);
        when(jwtProvider.isAccessToken("admin")).thenReturn(true);
        when(jwtProvider.getUserId("admin")).thenReturn(11L);
        when(jwtProvider.getRole("admin")).thenReturn("ADMIN");
        when(jwtProvider.isValid("member")).thenReturn(true);
        when(jwtProvider.isAccessToken("member")).thenReturn(true);
        when(jwtProvider.getUserId("member")).thenReturn(22L);
        when(jwtProvider.getRole("member")).thenReturn("MEMBER");
        when(userRepository.findById(22L)).thenReturn(Optional.of(User.builder().role(Role.MEMBER).build()));
    }

    private static final String LEADER_BODY = "{\"leaderUserId\":5}";

    @Test
    @DisplayName("조장 지정: 옛 앱의 요청(PATCH {leaderUserId})이 그대로 200이다")
    void leader_oldAppRequest_ok() throws Exception {
        mvc.perform(patch("/api/v1/admin/groups/3/leader").header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(service).assignLeader(any(), any());
    }

    @Test
    @DisplayName("조장 지정: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void leader_security() throws Exception {
        mvc.perform(patch("/api/v1/admin/groups/3/leader")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isUnauthorized());
        mvc.perform(patch("/api/v1/admin/groups/3/leader").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isForbidden());
        verify(service, never()).assignLeader(any(), any());
    }

    @Test
    @DisplayName("조장 지정 오류: 임원이 아니면 400, 없거나 삭제됐으면 404, 활동 중이 아니면 409 MEMBER_NOT_ACTIVE")
    void leader_errorCodes() throws Exception {
        doThrow(new BusinessException("INVALID_REQUEST", "임원만 조장으로 지정할 수 있습니다."))
                .when(service).assignLeader(any(), any());
        mvc.perform(patch("/api/v1/admin/groups/3/leader").header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_REQUEST"));

        doThrow(new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."))
                .when(service).assignLeader(any(), any());
        mvc.perform(patch("/api/v1/admin/groups/3/leader").header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isNotFound());

        doThrow(new BusinessException("MEMBER_NOT_ACTIVE", "가입이 끝난 부원만 조장으로 지정할 수 있습니다."))
                .when(service).assignLeader(any(), any());
        mvc.perform(patch("/api/v1/admin/groups/3/leader").header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON).content(LEADER_BODY))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("MEMBER_NOT_ACTIVE"));
    }

    @Test
    @DisplayName("부조장 지정: 옛 앱의 요청이 그대로 200이고 일반 부원 토큰은 403")
    void vice_oldAppRequest_andSecurity() throws Exception {
        mvc.perform(patch("/api/v1/admin/groups/3/vice-leader").header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"viceLeaderUserId\":5}"))
                .andExpect(status().isOk());
        mvc.perform(patch("/api/v1/admin/groups/3/vice-leader").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"viceLeaderUserId\":5}"))
                .andExpect(status().isForbidden());
    }
}
