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

import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * 제출 현황과 가능 요일 제출의 HTTP 계약: 실제 보안 설정(/api/v1/admin/** 는 ADMIN만), 응답 모양, 오류 코드의 상태 코드 (서비스는 목).
 */
@WebMvcTest(AssignmentController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class AvailabilityStatusWebTest {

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

    // ---------------------------------------------------------------- 제출 현황

    @Test
    @DisplayName("제출 현황: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void status_security() throws Exception {
        mvc.perform(get("/api/v1/admin/availability/status")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/admin/availability/status").header("Authorization", "Bearer member"))
                .andExpect(status().isForbidden());
        verify(service, never()).getAvailabilityStatus();
    }

    @Test
    @DisplayName("제출 현황: 임원이면 200이고 약속한 필드만 내려 준다")
    void status_admin_ok() throws Exception {
        when(service.getAvailabilityStatus()).thenReturn(AvailabilityStatusResponse.builder()
                .targetCount(3).submittedCount(1).notSubmittedCount(2)
                .notSubmitted(List.of(
                        AvailabilityStatusResponse.NotSubmittedItem.builder().userId(5L).name("강하준").build(),
                        AvailabilityStatusResponse.NotSubmittedItem.builder().userId(7L).name("김서연").build()))
                .build());

        mvc.perform(get("/api/v1/admin/availability/status").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.targetCount").value(3))
                .andExpect(jsonPath("$.data.submittedCount").value(1))
                .andExpect(jsonPath("$.data.notSubmittedCount").value(2))
                .andExpect(jsonPath("$.data.notSubmitted.length()").value(2))
                .andExpect(jsonPath("$.data.notSubmitted[0].userId").value(5))
                .andExpect(jsonPath("$.data.notSubmitted[0].name").value("강하준"))
                .andExpect(jsonPath("$.data.notSubmitted[0].studentNo").doesNotExist())
                .andExpect(jsonPath("$.data.notSubmitted[0].phone").doesNotExist());
    }

    @Test
    @DisplayName("제출 현황: 대상이 없으면 0과 빈 배열")
    void status_empty() throws Exception {
        when(service.getAvailabilityStatus()).thenReturn(AvailabilityStatusResponse.builder()
                .targetCount(0).submittedCount(0).notSubmittedCount(0).notSubmitted(List.of()).build());

        mvc.perform(get("/api/v1/admin/availability/status").header("Authorization", "Bearer admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.targetCount").value(0))
                .andExpect(jsonPath("$.data.notSubmitted.length()").value(0));
    }

    // ---------------------------------------------------------------- 가능 요일 제출

    @Test
    @DisplayName("제출: 활동 중이 아닌 계정은 403 NOT_ACTIVE")
    void submit_notActive_403() throws Exception {
        when(service.submitAvailability(any(), any()))
                .thenThrow(new BusinessException("NOT_ACTIVE", "가입이 완료되지 않은 계정입니다."));

        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[1]}"))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.error.code").value("NOT_ACTIVE"));
    }

    @Test
    @DisplayName("제출: 조가 이미 있으면 409 ALREADY_ASSIGNED (그대로)")
    void submit_alreadyAssigned_409() throws Exception {
        when(service.submitAvailability(any(), any()))
                .thenThrow(new BusinessException("ALREADY_ASSIGNED", "이미 배정이 완료되어 수정할 수 없습니다."));

        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[1]}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("ALREADY_ASSIGNED"));
    }

    @Test
    @DisplayName("제출: 없는 조는 404, 조 번호가 비면 400")
    void submit_notFoundAndInvalid() throws Exception {
        when(service.submitAvailability(any(), any()))
                .thenThrow(new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."))
                .thenThrow(new BusinessException("INVALID_REQUEST", "조 번호가 비어 있습니다."));

        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[999]}"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"));
        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[null]}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_REQUEST"));
    }

    @Test
    @DisplayName("제출: 옛 앱의 요청(PUT {groupIds})이 그대로 200이고 응답 필드가 같다. 인증이 없으면 401")
    void submit_oldAppRequest_ok() throws Exception {
        when(service.submitAvailability(any(), any())).thenReturn(List.of(
                AvailabilityResponse.builder().groupId(1L).label("월 1-3시").build()));

        mvc.perform(put("/api/v1/me/availability").contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[1]}"))
                .andExpect(status().isUnauthorized());
        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupIds\":[1]}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[0].groupId").value(1))
                .andExpect(jsonPath("$.data[0].label").value("월 1-3시"));
    }

    @Test
    @DisplayName("제출: groupIds가 없으면 400이고 서비스를 부르지 않는다 (기존 그대로)")
    void submit_missingGroupIds_400() throws Exception {
        mvc.perform(put("/api/v1/me/availability").header("Authorization", "Bearer member")
                        .contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isBadRequest());
        verify(service, never()).submitAvailability(any(), any());
    }
}
