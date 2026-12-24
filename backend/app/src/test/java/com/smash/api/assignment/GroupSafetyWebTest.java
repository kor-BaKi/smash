package com.smash.api.assignment;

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

import static org.mockito.ArgumentMatchers.anyLong;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * 조 배정 API의 HTTP 계약: 실제 보안 설정(/api/v1/admin/** 는 ADMIN만)과 오류 코드의 상태 코드 (서비스는 목).
 * 옛 앱이 보내는 요청(개별 조 변경)이 그대로 동작하는지도 확인한다.
 */
@WebMvcTest(AssignmentController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class GroupSafetyWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean AssignmentService service;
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

    // ---------------------------------------------------------------- 조 비우기

    @Test
    @DisplayName("조 비우기: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void release_security() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7/group")).andExpect(status().isUnauthorized());
        mvc.perform(delete("/api/v1/admin/members/7/group").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).releaseMember(anyLong());
    }

    @Test
    @DisplayName("조 비우기: 임원이면 200이고 대상 id가 서비스에 전달된다")
    void release_admin_ok() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/7/group").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(service).releaseMember(7L);
    }

    @Test
    @DisplayName("조 비우기: 없거나 삭제된 계정은 404 RESOURCE_NOT_FOUND")
    void release_notFound() throws Exception {
        doThrow(new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."))
                .when(service).releaseMember(8L);
        mvc.perform(delete("/api/v1/admin/members/8/group").header("Authorization", "Bearer admin"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"));
    }

    // ---------------------------------------------------------------- 개별 조 변경 (옛 앱과 호환)

    @Test
    @DisplayName("개별 조 변경: 옛 앱의 요청(PATCH {groupId})이 그대로 200이고 같은 값이 서비스에 전달된다")
    void assign_oldAppRequest_ok() throws Exception {
        mvc.perform(patch("/api/v1/admin/members/7/group")
                        .header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"groupId\":3}"))
                .andExpect(status().isOk());
        verify(service).assignMember(7L, 3L);
    }

    @Test
    @DisplayName("개별 조 변경: ACTIVE가 아니면 409 MEMBER_NOT_ACTIVE, 삭제/없음은 404")
    void assign_errors() throws Exception {
        doThrow(new BusinessException("MEMBER_NOT_ACTIVE", "가입이 끝난 부원만 조에 배정할 수 있습니다."))
                .when(service).assignMember(7L, 3L);
        mvc.perform(patch("/api/v1/admin/members/7/group")
                        .header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"groupId\":3}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("MEMBER_NOT_ACTIVE"));

        doThrow(new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."))
                .when(service).assignMember(8L, 3L);
        mvc.perform(patch("/api/v1/admin/members/8/group")
                        .header("Authorization", "Bearer admin")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"groupId\":3}"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"));
    }

    // ---------------------------------------------------------------- 새 학기 초기화

    @Test
    @DisplayName("초기화 요약: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void resetSummary_security() throws Exception {
        mvc.perform(get("/api/v1/admin/semester/reset/summary")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/admin/semester/reset/summary").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).getSemesterResetSummary();
    }

    @Test
    @DisplayName("초기화 요약: 임원이면 200과 네 개 건수를 준다")
    void resetSummary_admin_ok() throws Exception {
        when(service.getSemesterResetSummary()).thenReturn(SemesterResetSummaryResponse.builder()
                .releasedMemberCount(120).availabilityCount(300L).leaderCount(8).viceLeaderCount(6).build());
        mvc.perform(get("/api/v1/admin/semester/reset/summary").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.releasedMemberCount").value(120))
                .andExpect(jsonPath("$.data.availabilityCount").value(300))
                .andExpect(jsonPath("$.data.leaderCount").value(8))
                .andExpect(jsonPath("$.data.viceLeaderCount").value(6));
    }

    @Test
    @DisplayName("초기화 실행: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void reset_security() throws Exception {
        mvc.perform(post("/api/v1/admin/semester/reset")).andExpect(status().isUnauthorized());
        mvc.perform(post("/api/v1/admin/semester/reset").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).resetSemester(org.mockito.ArgumentMatchers.any());
    }

    @Test
    @DisplayName("초기화 실행: 옛 앱처럼 본문 없이 POST해도 200이고, releasedCount가 그대로 있으며 건수 필드가 더해졌다. 실행한 관리자 id(JWT)가 전달된다")
    void reset_oldAppRequest_ok() throws Exception {
        when(service.resetSemester(11L)).thenReturn(SemesterResetResponse.builder()
                .releasedCount(120).availabilityDeletedCount(300L).leaderClearedCount(8).viceLeaderClearedCount(6).build());
        mvc.perform(post("/api/v1/admin/semester/reset").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.releasedCount").value(120))
                .andExpect(jsonPath("$.data.availabilityDeletedCount").value(300))
                .andExpect(jsonPath("$.data.leaderClearedCount").value(8))
                .andExpect(jsonPath("$.data.viceLeaderClearedCount").value(6));
        verify(service).resetSemester(11L);
    }
}
