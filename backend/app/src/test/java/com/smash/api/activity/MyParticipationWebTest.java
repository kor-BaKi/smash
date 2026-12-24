package com.smash.api.activity;

import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.time.LocalDate;
import java.util.List;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** HTTP 수준: 실제 보안 설정을 거쳐 인증, 응답 형식, 오류 형식을 확인한다 */
@WebMvcTest(MyParticipationController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class MyParticipationWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean MyParticipationService service;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    private static final String URL = "/api/v1/me/participations";

    @BeforeEach
    void token() {
        when(jwtProvider.isValid("good")).thenReturn(true);
        when(jwtProvider.isAccessToken("good")).thenReturn(true);
        when(jwtProvider.getUserId("good")).thenReturn(7L);
        when(jwtProvider.getRole("good")).thenReturn("MEMBER");
    }

    @Test
    @DisplayName("인증이 없으면 401이고 서비스를 부르지 않는다")
    void unauthenticated() throws Exception {
        mvc.perform(get(URL).param("from", "2026-11-01").param("to", "2026-11-30"))
                .andExpect(status().isUnauthorized());
        verify(service, never()).getMyParticipations(any(), any(), any());
    }

    @Test
    @DisplayName("잘못된 토큰도 401")
    void badToken() throws Exception {
        mvc.perform(get(URL).param("from", "2026-11-01").param("to", "2026-11-30")
                        .header("Authorization", "Bearer bad"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    @DisplayName("로그인한 본인의 id(JWT)로만 조회한다 (다른 회원 id를 받지 않는다)")
    void usesJwtUserOnly() throws Exception {
        when(service.getMyParticipations(eq(7L), eq("2026-11-01"), eq("2026-11-30")))
                .thenReturn(MyParticipationResponse.builder()
                        .from(LocalDate.of(2026, 11, 1)).to(LocalDate.of(2026, 11, 30))
                        .items(List.of(MyParticipationResponse.Item.builder()
                                .activityId(5L).activityDate(LocalDate.of(2026, 11, 11))
                                .groupId(3L).groupLabel("수 1-3시").timeSlot("SLOT_13_15").timeSlotLabel("1-3시")
                                .type("CARRYOVER").carryoverTargetActivityId(4L)
                                .carryoverTargetDate(LocalDate.of(2026, 11, 4)).free(false).build()))
                        .months(List.of(MyParticipationResponse.MonthSummary.builder()
                                .year(2026).month(11).guaranteedCount(4).participatedCount(1).build()))
                        .build());

        mvc.perform(get(URL).param("from", "2026-11-01").param("to", "2026-11-30")
                        .param("userId", "99")
                        .header("Authorization", "Bearer good"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.from").value("2026-11-01"))
                .andExpect(jsonPath("$.data.items[0].activityId").value(5))
                .andExpect(jsonPath("$.data.items[0].activityDate").value("2026-11-11"))
                .andExpect(jsonPath("$.data.items[0].groupLabel").value("수 1-3시"))
                .andExpect(jsonPath("$.data.items[0].timeSlot").value("SLOT_13_15"))
                .andExpect(jsonPath("$.data.items[0].timeSlotLabel").value("1-3시"))
                .andExpect(jsonPath("$.data.items[0].type").value("CARRYOVER"))
                .andExpect(jsonPath("$.data.items[0].carryoverTargetActivityId").value(4))
                .andExpect(jsonPath("$.data.items[0].carryoverTargetDate").value("2026-11-04"))
                .andExpect(jsonPath("$.data.items[0].isFree").value(false))
                .andExpect(jsonPath("$.data.months[0].year").value(2026))
                .andExpect(jsonPath("$.data.months[0].month").value(11))
                .andExpect(jsonPath("$.data.months[0].guaranteedCount").value(4))
                .andExpect(jsonPath("$.data.months[0].participatedCount").value(1));
        verify(service).getMyParticipations(7L, "2026-11-01", "2026-11-30");
    }

    @Test
    @DisplayName("기간 오류는 400 INVALID_INPUT 형식으로 내려간다")
    void invalidPeriodIs400() throws Exception {
        when(service.getMyParticipations(any(), any(), any()))
                .thenThrow(new BusinessException("INVALID_INPUT", "시작일은 종료일보다 늦을 수 없습니다."));

        mvc.perform(get(URL).param("from", "2026-11-30").param("to", "2026-11-01")
                        .header("Authorization", "Bearer good"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"))
                .andExpect(jsonPath("$.error.message").value("시작일은 종료일보다 늦을 수 없습니다."));
    }

    @Test
    @DisplayName("from, to가 없거나 형식이 틀려도 컨트롤러가 막지 않고 서비스의 400 검사로 간다 (500이 되지 않는다)")
    void rawParamsReachService() throws Exception {
        when(service.getMyParticipations(any(), any(), any()))
                .thenThrow(new BusinessException("INVALID_INPUT", "from과 to를 yyyy-MM-dd 형식으로 입력해 주세요."));

        mvc.perform(get(URL).header("Authorization", "Bearer good"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        mvc.perform(get(URL).param("from", "abc").param("to", "2026-11-30").header("Authorization", "Bearer good"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
        verify(service).getMyParticipations(7L, null, null);
        verify(service).getMyParticipations(7L, "abc", "2026-11-30");
    }

    @Test
    @DisplayName("읽기 전용: POST는 허용하지 않는다")
    void readOnly() throws Exception {
        mvc.perform(post(URL).header("Authorization", "Bearer good"))
                .andExpect(status().isMethodNotAllowed());
    }
}
