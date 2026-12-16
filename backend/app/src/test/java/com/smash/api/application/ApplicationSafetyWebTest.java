package com.smash.api.application;

import com.smash.common.exception.BusinessException;
import com.smash.common.exception.GlobalExceptionHandler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.List;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** 지원서 API의 HTTP 응답: 상태 코드와 에러 코드, 문구, 응답 필드 (서비스는 목) */
class ApplicationSafetyWebTest {

    private final ApplicationService service = mock(ApplicationService.class);
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        mvc = MockMvcBuilders.standaloneSetup(new ApplicationController(service, mock(com.smash.domain.user.UserRepository.class)))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @Test
    @DisplayName("합격: 익명화된 지원서는 409 APPLICATION_ANONYMIZED와 한국어 문구")
    void accept_anonymized_is409() throws Exception {
        org.mockito.Mockito.doThrow(new BusinessException(
                "APPLICATION_ANONYMIZED", "탈퇴한 지원자의 지원서는 합격 처리할 수 없습니다."))
                .when(service).accept(5L);

        mvc.perform(patch("/api/v1/admin/applications/5/accept"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("APPLICATION_ANONYMIZED"))
                .andExpect(jsonPath("$.error.message").value("탈퇴한 지원자의 지원서는 합격 처리할 수 없습니다."));
    }

    @Test
    @DisplayName("전체 합격 응답: 기존 필드(accepted, skipped, skippedAlreadyMember, skippedApplicationIds)가 그대로이고 skippedAnonymized가 더해진다")
    void acceptAll_responseFields() throws Exception {
        when(service.acceptAll()).thenReturn(AcceptAllResponse.builder()
                .accepted(3).skipped(2).skippedAlreadyMember(1).skippedAnonymized(1)
                .skippedApplicationIds(List.of(8L, 9L)).build());

        mvc.perform(patch("/api/v1/admin/applications/accept-all"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.accepted").value(3))
                .andExpect(jsonPath("$.data.skipped").value(2))
                .andExpect(jsonPath("$.data.skippedAlreadyMember").value(1))
                .andExpect(jsonPath("$.data.skippedAnonymized").value(1))
                .andExpect(jsonPath("$.data.skippedApplicationIds[0]").value(8));
    }

    @Test
    @DisplayName("질문 삭제: 답변이 있는 질문은 409 QUESTION_HAS_ANSWERS와 한국어 문구")
    void deleteQuestion_hasAnswers_is409() throws Exception {
        when(service.deleteQuestion(4L)).thenThrow(new BusinessException(
                "QUESTION_HAS_ANSWERS", "이미 답변이 있는 질문은 삭제할 수 없습니다."));

        mvc.perform(delete("/api/v1/admin/application-form/questions/4"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("QUESTION_HAS_ANSWERS"))
                .andExpect(jsonPath("$.error.message").value("이미 답변이 있는 질문은 삭제할 수 없습니다."));
    }
}
