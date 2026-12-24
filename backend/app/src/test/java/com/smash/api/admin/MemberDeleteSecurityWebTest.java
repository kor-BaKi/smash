package com.smash.api.admin;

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
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * 부원 삭제 API의 권한: 실제 보안 설정(/api/v1/admin/** 는 ADMIN만)을 거친다.
 * 권한이 없으면 서비스까지 가지 않고, 임원이면 JWT의 사용자 id가 adminId로 전달된다.
 */
@WebMvcTest(AdminMemberController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class MemberDeleteSecurityWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean AdminMemberService service;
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

    @Test
    @DisplayName("인증이 없으면 401이고 서비스를 부르지 않는다")
    void unauthenticated_401() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7")).andExpect(status().isUnauthorized());
        verify(service, never()).deleteMember(anyLong(), anyLong());
    }

    @Test
    @DisplayName("일반 부원 토큰은 403이고 서비스를 부르지 않는다")
    void member_403() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).deleteMember(anyLong(), anyLong());
    }

    @Test
    @DisplayName("잘못된 토큰은 401")
    void badToken_401() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7").header("Authorization", "Bearer bad"))
                .andExpect(status().isUnauthorized());
        verify(service, never()).deleteMember(anyLong(), any());
    }

    @Test
    @DisplayName("임원이면 200이고 대상 id와 로그인한 임원 id(JWT)가 그대로 서비스에 전달된다")
    void admin_passesBothIds() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk());
        verify(service).deleteMember(7L, 11L);
    }

    @Test
    @DisplayName("가입 대기 삭제 API도 같은 권한이다: 일반 부원은 403, 임원은 JWT id가 전달된다")
    void pendingDelete_sameAuthorization() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/pending/7").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).deletePendingMember(anyLong(), anyLong());

        mvc.perform(delete("/api/v1/admin/members/pending/7").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk());
        verify(service).deletePendingMember(7L, 11L);
    }
}
