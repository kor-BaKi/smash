package com.smash.api.semester;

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

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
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
 * 학기의 HTTP 계약: 실제 보안 설정(관리 API는 ADMIN만, 부원용 읽기는 로그인한 누구나), 응답 모양, 오류 코드의 상태 코드 (서비스는 목).
 */
@WebMvcTest(SemesterController.class)
@Import({SecurityConfig.class, JwtAuthenticationFilter.class, GlobalExceptionHandler.class})
class SemesterWebTest {

    @Autowired MockMvc mvc;
    @MockitoBean SemesterService semesterService;
    @MockitoBean SemesterFacade semesterFacade;
    @MockitoBean JwtProvider jwtProvider;
    @MockitoBean UserRepository userRepository;

    private static final String ADMIN = "Bearer admin";
    private static final String MEMBER = "Bearer member";
    private static final String BODY = "{\"startDate\":\"2099-09-02\",\"endDate\":\"2099-12-16\"}";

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

    private SemesterResponse semester(long id) {
        return SemesterResponse.builder().id(id)
                .startDate(LocalDate.of(2099, 9, 2)).endDate(LocalDate.of(2099, 12, 16))
                .status(SemesterStatus.UPCOMING).build();
    }

    @Test
    @DisplayName("관리 API: 인증이 없으면 401, 일반 부원은 403이고 서비스를 부르지 않는다 (목록, 추가, 수정, 삭제)")
    void admin_security() throws Exception {
        mvc.perform(get("/api/v1/admin/semesters")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/v1/admin/semesters").header("Authorization", MEMBER)).andExpect(status().isForbidden());
        mvc.perform(post("/api/v1/admin/semesters").header("Authorization", MEMBER)
                .contentType(MediaType.APPLICATION_JSON).content(BODY)).andExpect(status().isForbidden());
        mvc.perform(put("/api/v1/admin/semesters/1").header("Authorization", MEMBER)
                .contentType(MediaType.APPLICATION_JSON).content(BODY)).andExpect(status().isForbidden());
        mvc.perform(delete("/api/v1/admin/semesters/1").header("Authorization", MEMBER))
                .andExpect(status().isForbidden());

        verify(semesterService, never()).getAll();
        verify(semesterFacade, never()).add(any());
        verify(semesterFacade, never()).update(any(), any());
        verify(semesterFacade, never()).delete(any());
    }

    @Test
    @DisplayName("목록: 임원은 200, 항목에 id, startDate, endDate, status가 있다")
    void list_shape() throws Exception {
        when(semesterService.getAll()).thenReturn(List.of(semester(5)));

        mvc.perform(get("/api/v1/admin/semesters").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data[0].id").value(5))
                .andExpect(jsonPath("$.data[0].startDate").value("2099-09-02"))
                .andExpect(jsonPath("$.data[0].endDate").value("2099-12-16"))
                .andExpect(jsonPath("$.data[0].status").value("UPCOMING"));
    }

    @Test
    @DisplayName("추가와 수정: 임원은 200이고 저장한 학기를 돌려준다")
    void addAndUpdate_ok() throws Exception {
        when(semesterFacade.add(any())).thenReturn(semester(7));
        when(semesterFacade.update(eq(7L), any())).thenReturn(semester(7));

        mvc.perform(post("/api/v1/admin/semesters").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.id").value(7))
                .andExpect(jsonPath("$.data.status").value("UPCOMING"));
        mvc.perform(put("/api/v1/admin/semesters/7").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.id").value(7));
    }

    @Test
    @DisplayName("삭제: 임원은 200")
    void delete_ok() throws Exception {
        mvc.perform(delete("/api/v1/admin/semesters/7").header("Authorization", ADMIN))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        verify(semesterFacade).delete(7L);
    }

    @Test
    @DisplayName("오류 코드와 상태: INVALID_INPUT은 400, OVERLAPPING_PERIOD는 409, RESOURCE_NOT_FOUND는 404")
    void errorStatuses() throws Exception {
        doThrow(new BusinessException("INVALID_INPUT", "x")).when(semesterFacade).add(any());
        mvc.perform(post("/api/v1/admin/semesters").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));

        doThrow(new BusinessException("OVERLAPPING_PERIOD", "x")).when(semesterFacade).add(any());
        mvc.perform(post("/api/v1/admin/semesters").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("OVERLAPPING_PERIOD"));

        doThrow(new BusinessException("RESOURCE_NOT_FOUND", "x")).when(semesterFacade).update(eq(99L), any());
        mvc.perform(put("/api/v1/admin/semesters/99").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isNotFound());
    }

    @Test
    @DisplayName("날짜 형식 오류, 빠진 값, 본문 없음은 400 INVALID_INPUT이고 서비스를 부르지 않는다")
    void badInput_400() throws Exception {
        for (String body : new String[]{
                "{\"startDate\":\"2099/09/02\",\"endDate\":\"2099-12-16\"}",
                "{\"startDate\":\"abc\",\"endDate\":\"2099-12-16\"}",
                "{\"startDate\":\"2099-09-02\"}",
                "{\"endDate\":\"2099-12-16\"}",
                "{}"}) {
            mvc.perform(post("/api/v1/admin/semesters").header("Authorization", ADMIN)
                            .contentType(MediaType.APPLICATION_JSON).content(body))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.error.code").value("INVALID_INPUT"));
            mvc.perform(put("/api/v1/admin/semesters/1").header("Authorization", ADMIN)
                            .contentType(MediaType.APPLICATION_JSON).content(body))
                    .andExpect(status().isBadRequest());
        }
        mvc.perform(post("/api/v1/admin/semesters").header("Authorization", ADMIN)
                        .contentType(MediaType.APPLICATION_JSON))
                .andExpect(status().isBadRequest());
        verify(semesterFacade, never()).add(any());
        verify(semesterFacade, never()).update(any(), any());
    }

    // ---------------------------------------------------------------- 부원용 읽기

    @Test
    @DisplayName("부원용 읽기: 인증이 없으면 401")
    void current_unauthorized() throws Exception {
        mvc.perform(get("/api/v1/semesters/current")).andExpect(status().isUnauthorized());
    }

    @Test
    @DisplayName("부원용 읽기: 일반 부원도 200이고 admin 경로 밖이다 (모양: registered, inSemester, current, next, today)")
    void current_memberAllowed_shape() throws Exception {
        SemesterCurrentResponse res = SemesterCurrentResponse.builder()
                .registered(true).inSemester(false)
                .current(null)
                .next(SemesterCurrentResponse.Range.builder()
                        .startDate(LocalDate.of(2027, 3, 2)).endDate(LocalDate.of(2027, 6, 18)).build())
                .today(LocalDate.of(2026, 12, 22))
                .build();
        when(semesterService.getCurrent()).thenReturn(res);

        mvc.perform(get("/api/v1/semesters/current").header("Authorization", MEMBER))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.data.registered").value(true))
                .andExpect(jsonPath("$.data.inSemester").value(false))
                .andExpect(jsonPath("$.data.current").doesNotExist())
                .andExpect(jsonPath("$.data.next.startDate").value("2027-03-02"))
                .andExpect(jsonPath("$.data.next.endDate").value("2027-06-18"))
                .andExpect(jsonPath("$.data.today").value("2026-12-22"));
    }

    @Test
    @DisplayName("부원용 읽기: 학기 0개이면 registered=false, inSemester=true, current와 next는 null")
    void current_noSemester_shape() throws Exception {
        when(semesterService.getCurrent()).thenReturn(SemesterCurrentResponse.builder()
                .registered(false).inSemester(true).today(LocalDate.of(2026, 12, 22)).build());

        mvc.perform(get("/api/v1/semesters/current").header("Authorization", MEMBER))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.registered").value(false))
                .andExpect(jsonPath("$.data.inSemester").value(true))
                .andExpect(jsonPath("$.data.current").value((Object) null))
                .andExpect(jsonPath("$.data.next").value((Object) null));
    }
}
