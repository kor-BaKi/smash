package com.smash.api.admin;

import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.List;

import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 임원용 부원 API의 HTTP 응답: 경로, 상태 코드, 에러 코드와 문구 (서비스는 목) */
class MemberSafetyWebTest {

    private final AdminMemberService service = mock(AdminMemberService.class);
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(1L, null, List.of()));
        mvc = MockMvcBuilders
                .standaloneSetup(new AdminMemberController(service))
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver())
                .build();
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    @Test
    @DisplayName("가입 대기 삭제: DELETE /api/v1/admin/members/pending/{id}는 서비스를 부르고 200")
    void deletePending_ok() throws Exception {
        mvc.perform(delete("/api/v1/admin/members/pending/7"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(service).deletePendingMember(7L, 1L);
    }

    @Test
    @DisplayName("가입 대기 삭제: ACTIVE 부원이면 409 MEMBER_NOT_PENDING과 한국어 문구")
    void deletePending_notPending_is409() throws Exception {
        doThrow(new BusinessException("MEMBER_NOT_PENDING",
                "가입 대기 중인 계정만 지울 수 있습니다. 이미 가입한 부원은 부원 관리에서 처리해 주세요."))
                .when(service).deletePendingMember(7L, 1L);
        mvc.perform(delete("/api/v1/admin/members/pending/7"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("MEMBER_NOT_PENDING"))
                .andExpect(jsonPath("$.error.message")
                        .value("가입 대기 중인 계정만 지울 수 있습니다. 이미 가입한 부원은 부원 관리에서 처리해 주세요."));
    }

    @Test
    @DisplayName("가입 대기 삭제: 이미 삭제된 계정은 409 ALREADY_DELETED")
    void deletePending_alreadyDeleted_is409() throws Exception {
        doThrow(new BusinessException("ALREADY_DELETED", "이미 삭제된 계정입니다."))
                .when(service).deletePendingMember(7L, 1L);
        mvc.perform(delete("/api/v1/admin/members/pending/7"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("ALREADY_DELETED"));
    }

    @Test
    @DisplayName("가입 대기 삭제: 없는 id는 404 RESOURCE_NOT_FOUND, 본인은 400 INVALID_REQUEST")
    void deletePending_missingAndSelf() throws Exception {
        doThrow(new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 지원자입니다."))
                .when(service).deletePendingMember(8L, 1L);
        mvc.perform(delete("/api/v1/admin/members/pending/8"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"));

        doThrow(new BusinessException("INVALID_REQUEST", "본인 계정은 설정의 회원 탈퇴를 이용해 주세요."))
                .when(service).deletePendingMember(1L, 1L);
        mvc.perform(delete("/api/v1/admin/members/pending/1"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_REQUEST"));
    }

    @Test
    @DisplayName("기존 목록 경로 GET /api/v1/admin/members/pending은 그대로 있다")
    void pendingList_pathUnchanged() throws Exception {
        mvc.perform(get("/api/v1/admin/members/pending")).andExpect(status().isOk());
        verify(service).getPendingApplicants();
    }

    @Test
    @DisplayName("역할 변경: PATCH /api/v1/admin/members/{id}/role?role=MEMBER는 서비스를 부르고 200 (경로와 요청 그대로)")
    void changeRole_ok() throws Exception {
        mvc.perform(patch("/api/v1/admin/members/5/role").param("role", "MEMBER"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(service).changeRole(5L, "MEMBER");
    }

    @Test
    @DisplayName("역할 변경: 마지막 임원이면 400 LAST_ADMIN과 한국어 문구 (삭제와 같은 코드)")
    void changeRole_lastAdmin_is400() throws Exception {
        doThrow(new BusinessException("LAST_ADMIN",
                "마지막 임원은 일반 부원으로 바꿀 수 없습니다. 다른 임원을 먼저 지정해 주세요."))
                .when(service).changeRole(5L, "MEMBER");
        mvc.perform(patch("/api/v1/admin/members/5/role").param("role", "MEMBER"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("LAST_ADMIN"))
                .andExpect(jsonPath("$.error.message")
                        .value("마지막 임원은 일반 부원으로 바꿀 수 없습니다. 다른 임원을 먼저 지정해 주세요."));
    }
}
