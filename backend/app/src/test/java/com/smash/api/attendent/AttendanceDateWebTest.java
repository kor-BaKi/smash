package com.smash.api.attendent;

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
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.util.List;
import java.util.Optional;

import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** date 파라미터의 HTTP 계약: 있으면 date 경로, 없으면 예전 year/month 경로, 보안과 오류 코드 */
@WebMvcTest(AttendanceController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class AttendanceDateWebTest {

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
    @DisplayName("date가 있으면 date 경로 서비스를 부르고 year/month 경로는 부르지 않는다 (year, month가 없어도 된다)")
    void dateGoesToDatePath() throws Exception {
        when(attendanceService.getShortfallByDate("2026-12-07")).thenReturn(List.of());
        when(attendanceService.getOtherGroupByDate("2026-12-07")).thenReturn(List.of());
        when(attendanceService.getAttendanceByDate(1L, "2026-12-07")).thenReturn(
                AttendanceResponse.builder().groupId(1L).members(List.of()).build());

        mvc.perform(get("/api/v1/admin/attendance?groupId=1&date=2026-12-07").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/attendance/shortfall?date=2026-12-07").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/attendance/other-group?date=2026-12-07").header("Authorization", ADMIN)).andExpect(status().isOk());

        verify(attendanceService).getAttendanceByDate(1L, "2026-12-07");
        verify(attendanceService).getShortfallByDate("2026-12-07");
        verify(attendanceService).getOtherGroupByDate("2026-12-07");
        verify(attendanceService, never()).getAttendance(anyLong(), anyInt(), anyInt());
        verify(attendanceService, never()).getShortfall(anyInt(), anyInt());
        verify(attendanceService, never()).getOtherGroup(anyInt(), anyInt());
    }

    @Test
    @DisplayName("date와 year/month를 같이 주면 date가 우선이다")
    void dateWinsOverYearMonth() throws Exception {
        when(attendanceService.getShortfallByDate("2026-12-07")).thenReturn(List.of());

        mvc.perform(get("/api/v1/admin/attendance/shortfall?year=2026&month=11&date=2026-12-07").header("Authorization", ADMIN))
                .andExpect(status().isOk());

        verify(attendanceService).getShortfallByDate("2026-12-07");
        verify(attendanceService, never()).getShortfall(anyInt(), anyInt());
    }

    @Test
    @DisplayName("date가 없으면 예전 경로다 (year/month가 그대로 전달된다)")
    void noDateIsOldPath() throws Exception {
        when(attendanceService.getShortfall(2026, 11)).thenReturn(List.of());
        when(attendanceService.getOtherGroup(2026, 11)).thenReturn(List.of());
        when(attendanceService.getAttendance(1L, 2026, 11)).thenReturn(
                AttendanceResponse.builder().groupId(1L).members(List.of()).build());

        mvc.perform(get("/api/v1/admin/attendance?groupId=1&year=2026&month=11").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/attendance/shortfall?year=2026&month=11").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/attendance/other-group?year=2026&month=11").header("Authorization", ADMIN)).andExpect(status().isOk());

        verify(attendanceService).getAttendance(1L, 2026, 11);
        verify(attendanceService).getShortfall(2026, 11);
        verify(attendanceService).getOtherGroup(2026, 11);
        verify(attendanceService, never()).getAttendanceByDate(any(), any());
        verify(attendanceService, never()).getShortfallByDate(any());
        verify(attendanceService, never()).getOtherGroupByDate(any());
    }

    @Test
    @DisplayName("date도 year/month도 없으면 세 경로 모두 400 INVALID_INPUT이고 서비스를 부르지 않는다. date 형식 오류도 같다")
    void missingAndInvalid() throws Exception {
        for (String url : new String[]{"/api/v1/admin/attendance?groupId=1", "/api/v1/admin/attendance/shortfall",
                "/api/v1/admin/attendance/other-group", "/api/v1/admin/attendance/other-group?year=2026"}) {
            mvc.perform(get(url).header("Authorization", ADMIN))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.success").value(false))
                    .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        }
        verifyNoInteractions(attendanceService);
        when(attendanceService.getShortfallByDate("abc")).thenThrow(new BusinessException("INVALID_INPUT", "형식"));

        mvc.perform(get("/api/v1/admin/attendance/shortfall?date=abc").header("Authorization", ADMIN))
                .andExpect(status().isBadRequest());
    }

    @Test
    @DisplayName("date 경로도 ADMIN 전용이다: 부원은 403, 인증 없으면 401이고 서비스를 부르지 않는다")
    void dateRoutesAdminOnly() throws Exception {
        for (String url : new String[]{"/api/v1/admin/attendance?groupId=1&date=2026-12-07",
                "/api/v1/admin/attendance/shortfall?date=2026-12-07",
                "/api/v1/admin/attendance/other-group?date=2026-12-07"}) {
            mvc.perform(get(url)).andExpect(status().isUnauthorized());
            mvc.perform(get(url).header("Authorization", MEMBER)).andExpect(status().isForbidden());
        }
        verifyNoInteractions(attendanceService);
    }
}
