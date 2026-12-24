package com.smash.api.attendent;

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

import java.util.List;
import java.util.Optional;

import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 변경 전 AttendanceController의 HTTP 동작을 고정하는 특성 테스트 */
@WebMvcTest(AttendanceController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class AttendanceControllerCharacterizationTest {

    @Autowired MockMvc mvc;
    @MockitoBean AttendanceService attendanceService;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    private static final String ADMIN = "Bearer admin";
    private static final String MEMBER = "Bearer member";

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
    @DisplayName("세 경로 모두 ADMIN 전용: 인증 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void adminOnly() throws Exception {
        for (String url : new String[]{"/api/v1/admin/attendance?groupId=1&year=2026&month=11",
                "/api/v1/admin/attendance/shortfall?year=2026&month=11",
                "/api/v1/admin/attendance/other-group?year=2026&month=11"}) {
            mvc.perform(get(url)).andExpect(status().isUnauthorized());
            mvc.perform(get(url).header("Authorization", MEMBER)).andExpect(status().isForbidden());
        }
        verifyNoInteractions(attendanceService);
    }

    @Test
    @DisplayName("year와 month는 정수로 서비스에 그대로 전달된다")
    void passesYearMonth() throws Exception {
        when(attendanceService.getAttendance(1L, 2026, 11)).thenReturn(
                AttendanceResponse.builder().groupId(1L).groupLabel("월 1-3시").year(2026).month(11)
                        .guaranteedCount(4).members(List.of(
                                AttendanceResponse.MemberAttendance.builder().userId(5L).name("가").fulfilled(1)
                                        .guaranteed(4).shortfall(3).isShortfall(true).build())).build());
        when(attendanceService.getShortfall(2026, 11)).thenReturn(List.of(
                ShortfallResponse.builder().userId(5L).name("가").groupLabel("월 1-3시").fulfilled(1).guaranteed(4).shortfall(3).build()));
        when(attendanceService.getOtherGroup(2026, 11)).thenReturn(List.of());

        mvc.perform(get("/api/v1/admin/attendance?groupId=1&year=2026&month=11").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.guaranteedCount").value(4))
                .andExpect(jsonPath("$.data.members[0].isShortfall").value(true))
                .andExpect(jsonPath("$.data.members[0].shortfall").value(3))
                .andExpect(jsonPath("$.data.members[0].fulfilled").value(1));
        mvc.perform(get("/api/v1/admin/attendance/shortfall?year=2026&month=11").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[0].groupLabel").value("월 1-3시"))
                .andExpect(jsonPath("$.data[0].shortfall").value(3));
        mvc.perform(get("/api/v1/admin/attendance/other-group?year=2026&month=11").header("Authorization", ADMIN))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data").isArray());
    }

    @Test
    @DisplayName("year나 month가 빠지면 400 INVALID_INPUT이다. 정수가 아니거나 groupId가 빠지면 지금은 500이다")
    void missingOrBadParams() throws Exception {
        mvc.perform(get("/api/v1/admin/attendance/shortfall?month=11").header("Authorization", ADMIN))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        mvc.perform(get("/api/v1/admin/attendance/shortfall?year=2026&month=abc").header("Authorization", ADMIN))
                .andExpect(status().isInternalServerError());
        mvc.perform(get("/api/v1/admin/attendance?year=2026&month=11").header("Authorization", ADMIN))
                .andExpect(status().isInternalServerError());
    }
}
