package com.smash.api.duesround;

import com.smash.api.dues.DuesController;
import com.smash.api.dues.DuesService;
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

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 회비 회차 API의 HTTP 계약: 보안(관리 API는 ADMIN만, 내 회비는 로그인한 누구나), 오류 코드의 상태 코드, 옛 /admin/dues 경로와의 공존 */
@WebMvcTest({DuesRoundController.class, MyDuesController.class, DuesController.class})
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class DuesRoundWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean DuesRoundService roundService;
    @MockitoBean DuesRoundFacade roundFacade;
    @MockitoBean DuesPushService pushService;
    @MockitoBean GroupAccountService accountService;
    @MockitoBean MyDuesService myDuesService;
    @MockitoBean DuesService legacyDuesService;
    @MockitoBean Clock clock;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    private static final String ADMIN = "Bearer admin";
    private static final String MEMBER = "Bearer member";
    private static final String ROUND = "{\"name\":\"11월\",\"startDate\":\"2099-11-02\",\"endDate\":\"2099-11-27\",\"dueDate\":\"2099-11-20\"}";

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
        when(clock.instant()).thenReturn(java.time.Instant.parse("2026-10-26T03:00:00Z"));
        when(clock.getZone()).thenReturn(java.time.ZoneId.of("Asia/Seoul"));
    }

    @Test
    @DisplayName("관리 API 전부: 인증 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다")
    void admin_security() throws Exception {
        String json = MediaType.APPLICATION_JSON_VALUE;
        for (String h : new String[]{null, MEMBER}) {
            int expected = h == null ? 401 : 403;
            org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder[] calls = {
                    get("/api/v1/admin/dues/rounds/preview?startDate=2099-11-02&endDate=2099-11-27"),
                    get("/api/v1/admin/dues/rounds"),
                    get("/api/v1/admin/dues/rounds/1"),
                    post("/api/v1/admin/dues/rounds").contentType(json).content(ROUND),
                    put("/api/v1/admin/dues/rounds/1").contentType(json).content(ROUND),
                    delete("/api/v1/admin/dues/rounds/1"),
                    put("/api/v1/admin/dues/rounds/1/members/5/payment").contentType(json).content("{\"checked\":true}"),
                    post("/api/v1/admin/dues/rounds/1/reminders").contentType(json).content("{}"),
                    get("/api/v1/admin/dues/accounts"),
                    put("/api/v1/admin/dues/accounts/3").contentType(json)
                            .content("{\"bankName\":\"은행\",\"accountNumber\":\"12345678\",\"accountHolder\":\"가\"}"),
            };
            for (var call : calls) {
                if (h != null) {
                    call.header("Authorization", h);
                }
                mvc.perform(call).andExpect(status().is(expected));
            }
        }
        verifyNoInteractions(roundService, roundFacade, pushService, accountService);
    }

    @Test
    @DisplayName("내 회비 API: 인증 없으면 401, 일반 부원은 허용 (ADMIN 전용이 아니다)")
    void me_security() throws Exception {
        when(myDuesService.current(22L)).thenReturn(List.of());
        mvc.perform(get("/api/v1/me/dues/current")).andExpect(status().isUnauthorized());
        mvc.perform(post("/api/v1/me/dues/rounds/1/opened")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/me/dues/current").header("Authorization", MEMBER))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data").isArray());
        verify(myDuesService).current(22L);
    }

    @Test
    @DisplayName("내 회비: 요청한 사용자의 id가 서비스로 간다 (다른 사용자의 id를 넘길 경로가 없다)")
    void me_usesAuthenticatedUser() throws Exception {
        mvc.perform(post("/api/v1/me/dues/rounds/9/opened").header("Authorization", MEMBER)).andExpect(status().isOk());
        mvc.perform(post("/api/v1/me/dues/rounds/9/confirm").header("Authorization", MEMBER)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/me/dues/history").header("Authorization", MEMBER)).andExpect(status().isOk());

        verify(myDuesService).opened(22L, 9L);
        verify(myDuesService).confirm(22L, 9L);
        verify(myDuesService).history(22L);
    }

    @Test
    @DisplayName("오류 코드의 상태 코드: INVALID_INPUT 400, OVERLAPPING_PERIOD 409, RESOURCE_NOT_FOUND 404, MEMBER_NOT_ACTIVE 409, REMINDER_ALREADY_SENT 409")
    void errorStatuses() throws Exception {
        when(roundFacade.create(any())).thenThrow(new BusinessException("OVERLAPPING_PERIOD", "겹침"));
        mvc.perform(post("/api/v1/admin/dues/rounds").header("Authorization", ADMIN)
                .contentType(MediaType.APPLICATION_JSON).content(ROUND)).andExpect(status().isConflict());

        doThrow(new BusinessException("INVALID_INPUT", "x")).when(roundService).delete(1L);
        mvc.perform(delete("/api/v1/admin/dues/rounds/1").header("Authorization", ADMIN)).andExpect(status().isBadRequest());

        when(roundService.detail(7L)).thenThrow(new BusinessException("RESOURCE_NOT_FOUND", "x"));
        mvc.perform(get("/api/v1/admin/dues/rounds/7").header("Authorization", ADMIN)).andExpect(status().isNotFound());

        when(roundService.setPayment(eq(1L), eq(5L), anyBoolean(), eq(11L)))
                .thenThrow(new BusinessException("MEMBER_NOT_ACTIVE", "x"));
        mvc.perform(put("/api/v1/admin/dues/rounds/1/members/5/payment").header("Authorization", ADMIN)
                .contentType(MediaType.APPLICATION_JSON).content("{\"checked\":true}")).andExpect(status().isConflict());

        when(pushService.sendManualReminder(eq(1L), any(), any(LocalDate.class)))
                .thenThrow(new BusinessException("REMINDER_ALREADY_SENT", "x"));
        mvc.perform(post("/api/v1/admin/dues/rounds/1/reminders").header("Authorization", ADMIN)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isConflict());
    }

    @Test
    @DisplayName("납부 시작일: 만들기와 수정 요청에서 읽고(없으면 null), 응답에 payStartDate와 collectionStarted가 나간다")
    void payStartDate_contract() throws Exception {
        var summary = DuesRoundResponses.Summary.builder().id(3L)
                .payStartDate(LocalDate.of(2099, 10, 28)).collectionStarted(false).build();
        when(roundFacade.create(any())).thenReturn(summary);
        when(roundFacade.update(eq(3L), any())).thenReturn(summary);
        String withPayStart = ROUND.replace("}", ",\"payStartDate\":\"2099-10-28\"}");

        mvc.perform(post("/api/v1/admin/dues/rounds").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(withPayStart))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.payStartDate").value("2099-10-28"))
                .andExpect(jsonPath("$.data.collectionStarted").value(false));
        mvc.perform(put("/api/v1/admin/dues/rounds/3").header("Authorization", ADMIN)
                .contentType(MediaType.APPLICATION_JSON).content(ROUND)).andExpect(status().isOk());

        verify(roundFacade).create(argThat(r -> LocalDate.of(2099, 10, 28).equals(r.getPayStartDate())));
        verify(roundFacade).update(eq(3L), argThat(r -> r.getPayStartDate() == null));

        mvc.perform(post("/api/v1/admin/dues/rounds").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(withPayStart.replace("2099-10-28", "10/28")))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
    }

    @Test
    @DisplayName("독촉: 본문이 없어도 되고(전체), groupId를 주면 서비스로 전달되며 sentCount를 돌려준다")
    void reminders_bodyOptional() throws Exception {
        when(pushService.sendManualReminder(eq(1L), isNull(), any(LocalDate.class))).thenReturn(4);
        when(pushService.sendManualReminder(eq(1L), eq(3L), any(LocalDate.class))).thenReturn(2);

        mvc.perform(post("/api/v1/admin/dues/rounds/1/reminders").header("Authorization", ADMIN))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.sentCount").value(4));
        mvc.perform(post("/api/v1/admin/dues/rounds/1/reminders").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content("{\"groupId\":3}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.sentCount").value(2));
    }

    @Test
    @DisplayName("미리보기: 문자열 쿼리를 그대로 서비스에 넘긴다 (형식 오류는 서비스가 INVALID_INPUT 400으로 처리)")
    void preview_passesStrings() throws Exception {
        when(roundService.preview("abc", "2099-11-27", null, null))
                .thenThrow(new BusinessException("INVALID_INPUT", "형식"));

        mvc.perform(get("/api/v1/admin/dues/rounds/preview?startDate=abc&endDate=2099-11-27").header("Authorization", ADMIN))
                .andExpect(status().isBadRequest());
    }

    @Test
    @DisplayName("임원 체크: checked가 빠지면 400")
    void payment_requiresChecked() throws Exception {
        mvc.perform(put("/api/v1/admin/dues/rounds/1/members/5/payment").header("Authorization", ADMIN)
                .contentType(MediaType.APPLICATION_JSON).content("{}")).andExpect(status().isBadRequest());
        verifyNoInteractions(roundService);
    }

    @Test
    @DisplayName("옛 /api/v1/admin/dues 경로와 겹치지 않는다: 새 경로는 새 컨트롤러로, 옛 경로는 옛 컨트롤러로")
    void legacyRoutesStillWork() throws Exception {
        when(legacyDuesService.getAll()).thenReturn(List.of());
        when(roundService.list()).thenReturn(List.of());
        when(accountService.list()).thenReturn(List.of());

        mvc.perform(get("/api/v1/admin/dues").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/dues/rounds").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(get("/api/v1/admin/dues/accounts").header("Authorization", ADMIN)).andExpect(status().isOk());
        mvc.perform(delete("/api/v1/admin/dues/5").header("Authorization", ADMIN)).andExpect(status().isOk());

        verify(roundService).list();
        verify(accountService).list();
        verify(legacyDuesService).getAll();
        verify(legacyDuesService).cancel(5L);
    }
}
