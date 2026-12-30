package com.smash.common.exception;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RestController;

import java.sql.SQLException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 다른 요청과 겹쳐 DB가 거절한 요청의 응답과 로그 */
@ExtendWith(OutputCaptureExtension.class)
class DbConflictResponseTest {

    private static RuntimeException error;

    @RestController
    static class Fake {
        @PostMapping("/things/{id}")
        void thing() {
            throw error;
        }

        @PostMapping("/api/v1/auth/refresh")
        void refresh() {
            throw error;
        }
    }

    private final MockMvc mvc = MockMvcBuilders.standaloneSetup(new Fake())
            .setControllerAdvice(new GlobalExceptionHandler()).build();

    private static RuntimeException db(int code) {
        return new DataIntegrityViolationException("Duplicate entry '20990001'",
                new SQLException("Duplicate entry '20990001' for key 'student_no'", "HY000", code));
    }

    @ParameterizedTest
    @ValueSource(ints = {1020, 1205, 1213, 1062, 1451, 1452})
    @DisplayName("겹쳐서 난 DB 오류는 409이고, 로그에는 주소의 틀과 번호만 남는다")
    void conflict(int code, CapturedOutput output) throws Exception {
        error = db(code);
        mvc.perform(post("/things/20990001")).andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("CONCURRENT_REQUEST"))
                .andExpect(jsonPath("$.error.message").value("다른 요청과 겹쳤어요. 잠시 후 다시 시도해 주세요."));
        assertThat(output.getAll()).contains("POST /things/{id} 원인=" + code).doesNotContain("20990001");
    }

    @Test
    @DisplayName("하이버네이트가 먼저 알아챈 겹침도 409다")
    void optimistic() throws Exception {
        error = new ObjectOptimisticLockingFailureException("Application", 1L);
        mvc.perform(post("/things/1")).andExpect(status().isConflict());
    }

    @Test
    @DisplayName("로그인 유지 정보 갱신은 503이다: 4xx면 앱이 로그아웃한다")
    void refreshIsNot4xx() throws Exception {
        error = db(1213);
        mvc.perform(post("/api/v1/auth/refresh")).andExpect(status().isServiceUnavailable())
                .andExpect(jsonPath("$.error.code").value("CONCURRENT_REQUEST"));
    }

    @Test
    @DisplayName("겹침이 아닌 DB 오류는 지금처럼 500이다")
    void otherErrorsStay500() throws Exception {
        error = db(1406); // 너무 긴 값
        mvc.perform(post("/things/1")).andExpect(status().isInternalServerError())
                .andExpect(jsonPath("$.error.code").value("SERVER_ERROR"));
    }
}
