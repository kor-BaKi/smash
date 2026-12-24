package com.smash.api.schedule;

import com.smash.api.dues.DuesController;
import com.smash.api.dues.DuesService;
import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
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

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * 자유활동, 정규활동, 회비의 HTTP 계약: 실제 보안 설정(ADMIN만), 응답 모양, 오류 코드의 상태 코드 (서비스는 목).
 */
@WebMvcTest({FreePeriodController.class, ScheduleController.class, DuesController.class})
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class AdminSettingsWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean FreePeriodService freePeriodService;
    @MockitoBean ScheduleService scheduleService;
    @MockitoBean DuesService duesService;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    private static final String ADMIN = "Bearer admin";
    private static final String MEMBER = "Bearer member";
    private static final String BODY = "{\"startDate\":\"2099-06-10\",\"endDate\":\"2099-06-20\"}";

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

    private FreePeriodResponse period(long id) {
        return FreePeriodResponse.builder().id(id)
                .startDate(LocalDate.of(2099, 6, 10)).endDate(LocalDate.of(2099, 6, 20)).build();
    }

    // ---------------------------------------------------------------- 자유활동

    @Test
    @DisplayName("자유활동: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다 (수정 포함)")
    void freePeriod_security() throws Exception {
        mvc.perform(put("/api/v1/admin/free-periods/1").contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isUnauthorized());
        mvc.perform(put("/api/v1/admin/free-periods/1").header("Authorization", MEMBER)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/admin/free-periods").header("Authorization", MEMBER)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isForbidden());
        mvc.perform(delete("/api/v1/admin/free-periods/1").header("Authorization", MEMBER))
                .andExpect(status().isForbidden());
        verify(freePeriodService, never()).update(any(), any());
        verify(freePeriodService, never()).add(any());
        verify(freePeriodService, never()).delete(any());
    }

    @Test
    @DisplayName("자유활동 수정: 임원이면 200이고 목록 항목과 같은 모양 {id, startDate, endDate}")
    void freePeriod_update_ok() throws Exception {
        when(freePeriodService.update(eq(3L), any())).thenReturn(period(3));

        mvc.perform(put("/api/v1/admin/free-periods/3").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.id").value(3))
                .andExpect(jsonPath("$.data.startDate").value("2099-06-10"))
                .andExpect(jsonPath("$.data.endDate").value("2099-06-20"));
    }

    @Test
    @DisplayName("자유활동 수정, 추가: 오류 코드와 상태 (404, 409, 400)")
    void freePeriod_errors() throws Exception {
        when(freePeriodService.update(eq(9L), any()))
                .thenThrow(new BusinessException("RESOURCE_NOT_FOUND", "해당 기간을 찾을 수 없습니다."));
        when(freePeriodService.update(eq(1L), any()))
                .thenThrow(new BusinessException("OVERLAPPING_PERIOD", "겹칩니다."));
        when(freePeriodService.add(any()))
                .thenThrow(new BusinessException("INVALID_INPUT", "이미 끝난 기간은 등록할 수 없습니다."));

        mvc.perform(put("/api/v1/admin/free-periods/9").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isNotFound()).andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"));
        mvc.perform(put("/api/v1/admin/free-periods/1").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.error.code").value("OVERLAPPING_PERIOD"));
        mvc.perform(post("/api/v1/admin/free-periods").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
    }

    @Test
    @DisplayName("자유활동 수정: 날짜가 빠진 요청은 400이고 서비스를 부르지 않는다")
    void freePeriod_update_missingDate() throws Exception {
        mvc.perform(put("/api/v1/admin/free-periods/1").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"startDate\":\"2099-06-10\"}"))
                .andExpect(status().isBadRequest());
        verify(freePeriodService, never()).update(any(), any());
    }

    // ---------------------------------------------------------------- 정규활동

    @Test
    @DisplayName("정규활동: 인증이 없으면 401, 일반 부원은 403")
    void schedule_security() throws Exception {
        mvc.perform(get("/api/v1/admin/activity-schedules")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/admin/activity-schedules").header("Authorization", MEMBER))
                .andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/admin/activity-schedules").header("Authorization", MEMBER)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"schedules\":[]}"))
                .andExpect(status().isForbidden());
        verify(scheduleService, never()).getSchedules();
        verify(scheduleService, never()).updateSchedule(any());
    }

    @Test
    @DisplayName("정규활동 조회: 기존 필드 {id, dayOfWeek, timeSlot, isActive}는 그대로이고 groupExists가 더해진다")
    void schedule_get_shape() throws Exception {
        com.smash.domain.activity.ActivitySchedule s = com.smash.domain.activity.ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).isActive(true).build();
        com.smash.domain.activity.ActivitySchedule t = com.smash.domain.activity.ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.TUE).timeSlot(TimeSlot.SLOT_15_17).isActive(false).build();
        when(scheduleService.getSchedules()).thenReturn(List.of(
                ScheduleResponse.of(s, true), ScheduleResponse.of(t, false)));

        mvc.perform(get("/api/v1/admin/activity-schedules").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[0].dayOfWeek").value("MON"))
                .andExpect(jsonPath("$.data[0].timeSlot").value("SLOT_13_15"))
                .andExpect(jsonPath("$.data[0].isActive").value(true))
                .andExpect(jsonPath("$.data[0].groupExists").value(true))
                .andExpect(jsonPath("$.data[1].isActive").value(false))
                .andExpect(jsonPath("$.data[1].groupExists").value(false));
    }

    @Test
    @DisplayName("정규활동 저장: 중복 거절은 400 INVALID_REQUEST, 정상은 200")
    void schedule_put() throws Exception {
        String body = "{\"schedules\":[{\"dayOfWeek\":\"MON\",\"timeSlot\":\"SLOT_13_15\",\"isActive\":true}]}";
        mvc.perform(put("/api/v1/admin/activity-schedules").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isOk());

        org.mockito.Mockito.doThrow(new BusinessException("INVALID_REQUEST", "중복"))
                .when(scheduleService).updateSchedule(any());
        mvc.perform(put("/api/v1/admin/activity-schedules").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_REQUEST"));
    }

    @Test
    @DisplayName("정규활동 저장: 월~금이 아닌 요일, 정의되지 않은 시간대는 400 INVALID_INPUT이고 서비스를 부르지 않는다")
    void schedule_put_badEnum() throws Exception {
        mvc.perform(put("/api/v1/admin/activity-schedules").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"schedules\":[{\"dayOfWeek\":\"SAT\",\"timeSlot\":\"SLOT_13_15\",\"isActive\":true}]}"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        mvc.perform(put("/api/v1/admin/activity-schedules").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"schedules\":[{\"dayOfWeek\":\"MON\",\"timeSlot\":\"SLOT_99\",\"isActive\":true}]}"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        verify(scheduleService, never()).updateSchedule(any());
    }

    // ---------------------------------------------------------------- 회비

    @Test
    @DisplayName("회비: 인증이 없으면 401, 일반 부원은 403 (조회, 초기화, 납부)")
    void dues_security() throws Exception {
        mvc.perform(get("/api/v1/admin/dues")).andExpect(status().isUnauthorized());
        mvc.perform(delete("/api/v1/admin/dues").header("Authorization", MEMBER)).andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/admin/dues/5").header("Authorization", MEMBER)).andExpect(status().isForbidden());
        verify(duesService, never()).reset(any());
        verify(duesService, never()).getAll();
    }

    @Test
    @DisplayName("회비 초기화: 임원이면 200이고 data는 {deletedCount: N}이며 관리자 번호가 서비스에 넘어간다 (0건 포함)")
    void dues_reset_count() throws Exception {
        when(duesService.reset(11L)).thenReturn(7).thenReturn(0);

        mvc.perform(delete("/api/v1/admin/dues").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.deletedCount").value(7));
        mvc.perform(delete("/api/v1/admin/dues").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.deletedCount").value(0));
    }

    @Test
    @DisplayName("회비: ALREADY_PAID와 NOT_PAID는 409이고 코드 문자열은 그대로다")
    void dues_conflicts() throws Exception {
        org.mockito.Mockito.doThrow(new BusinessException("ALREADY_PAID", "이미 납부 처리된 부원입니다."))
                .when(duesService).pay(5L);
        org.mockito.Mockito.doThrow(new BusinessException("NOT_PAID", "납부 기록이 없습니다."))
                .when(duesService).cancel(5L);
        org.mockito.Mockito.doThrow(new BusinessException("RESOURCE_NOT_FOUND", "없음"))
                .when(duesService).pay(99L);

        mvc.perform(post("/api/v1/admin/dues/5").header("Authorization", ADMIN))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.error.code").value("ALREADY_PAID"));
        mvc.perform(delete("/api/v1/admin/dues/5").header("Authorization", ADMIN))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.error.code").value("NOT_PAID"));
        mvc.perform(post("/api/v1/admin/dues/99").header("Authorization", ADMIN))
                .andExpect(status().isNotFound());
    }
}
