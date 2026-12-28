package com.smash.api.activity;

import com.smash.auth.JwtAuthenticationFilter;
import com.smash.auth.JwtProvider;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.config.SecurityConfig;
import com.smash.domain.user.UserRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 이월 API의 HTTP 계약: 옛 앱의 요청과 응답은 그대로이고, 예정 날짜는 새 파라미터가 있을 때만 요청된다 */
@WebMvcTest(ActivityController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class CarryoverWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean ActivityService service;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    @BeforeEach
    void token() {
        when(jwtProvider.isValid("member")).thenReturn(true);
        when(jwtProvider.isAccessToken("member")).thenReturn(true);
        when(jwtProvider.getUserId("member")).thenReturn(22L);
        when(jwtProvider.getRole("member")).thenReturn("MEMBER");
    }

    @Test
    @DisplayName("후보: 파라미터가 없으면 예정 날짜를 요청하지 않고, 응답 모양은 예전과 똑같다")
    void candidates_oldApp() throws Exception {
        when(service.getCarryoverCandidates(22L, 7L, false)).thenReturn(List.of(CarryoverCandidateResponse.builder()
                .targetActivityId(3L).date(LocalDate.of(2026, 12, 14)).status("PAST_ABSENT").build()));
        mvc.perform(get("/api/v1/me/activities/7/carryover-candidates").header("Authorization", "Bearer member"))
                .andExpect(status().isOk())
                .andExpect(content().json("{\"success\":true,\"error\":null,\"data\":[{\"targetActivityId\":3,"
                        + "\"date\":\"2026-12-14\",\"status\":\"PAST_ABSENT\"}]}", true));
    }

    @Test
    @DisplayName("후보: includePlanned=true면 예정 날짜를 요청한다")
    void candidates_newApp() throws Exception {
        when(service.getCarryoverCandidates(22L, 7L, true)).thenReturn(List.of(CarryoverCandidateResponse.builder()
                .date(LocalDate.of(2026, 12, 21)).status("FUTURE").build()));
        mvc.perform(get("/api/v1/me/activities/7/carryover-candidates?includePlanned=true")
                        .header("Authorization", "Bearer member"))
                .andExpect(jsonPath("$.data[0].date").value("2026-12-21"))
                .andExpect(jsonPath("$.data[0].targetActivityId").isEmpty());
    }

    @Test
    @DisplayName("확정: 옛 요청은 활동 id만, 새 요청은 날짜로 전달된다. 날짜 형식이 틀리면 400")
    void participate_bodies() throws Exception {
        ArgumentCaptor<ParticipationRequest> sent = ArgumentCaptor.forClass(ParticipationRequest.class);
        send("{\"type\":\"CARRYOVER\",\"targetActivityId\":3}").andExpect(status().isOk());
        verify(service).participate(eq(22L), eq(7L), sent.capture());
        assertThat(sent.getValue().getTargetActivityId()).isEqualTo(3L);
        assertThat(sent.getValue().getTargetDate()).isNull();

        send("{\"type\":\"CARRYOVER\",\"targetDate\":\"2026-12-21\"}").andExpect(status().isOk());
        verify(service, org.mockito.Mockito.times(2)).participate(eq(22L), eq(7L), sent.capture());
        assertThat(sent.getValue().getTargetDate()).isEqualTo(LocalDate.of(2026, 12, 21));

        send("{\"type\":\"CARRYOVER\",\"targetDate\":\"12/21\"}").andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
    }

    private org.springframework.test.web.servlet.ResultActions send(String body) throws Exception {
        return mvc.perform(post("/api/v1/me/activities/7/participation").header("Authorization", "Bearer member")
                .contentType(MediaType.APPLICATION_JSON).content(body));
    }
}
