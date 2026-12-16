package com.smash.api.application;

import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationAnswer;
import com.smash.domain.application.ApplicationAnswerRepository;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.application.FormQuestion;
import com.smash.domain.application.FormQuestionRepository;
import com.smash.domain.application.QuestionType;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;

import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 질문 삭제: 이미 받은 답변이 있는 질문은 409 QUESTION_HAS_ANSWERS로 거절하고 질문과 답변은 그대로 둔다 (진짜 DB(H2)).
 * 거절하지 않으면 답변이 질문 행을 가리키는 외래 키 때문에 DB 오류가 난다(이 수정 전에는 서버 오류 500).
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(ApplicationService.class)
class QuestionDeletionTest {

    @Autowired ApplicationService service;
    @Autowired ApplicationFormRepository formRepository;
    @Autowired FormQuestionRepository questionRepository;
    @Autowired ApplicationRepository applicationRepository;
    @Autowired ApplicationAnswerRepository answerRepository;
    @Autowired EntityManager em;

    private ApplicationForm form;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        form = formRepository.save(ApplicationForm.builder().isActive(true).build());
    }

    private FormQuestion question(String content, int order) {
        return questionRepository.save(FormQuestion.builder().form(form).content(content)
                .questionType(QuestionType.TEXT).isRequired(true).orderIndex(order).build());
    }

    private ApplicationAnswer answer(FormQuestion q, String studentNo, String text) {
        Application app = applicationRepository.save(Application.builder()
                .form(form).name("지원" + studentNo).studentNo(studentNo).department("체육")
                .phone("010-0000-0000").availabilities("MON:SLOT_13_15").build());
        return answerRepository.save(ApplicationAnswer.builder().application(app).question(q).answer(text).build());
    }

    @Test
    @DisplayName("답변이 있는 질문을 지우면 409 QUESTION_HAS_ANSWERS로 거절된다")
    void withAnswers_rejected() {
        FormQuestion q = question("지원 동기", 0);
        answer(q, "2026001", "열심히 하겠습니다");
        em.flush();
        em.clear();

        Throwable thrown = catchThrowable(() -> service.deleteQuestion(q.getId()));

        assertThat(thrown).isInstanceOf(BusinessException.class)
                .hasMessage("이미 답변이 있는 질문은 삭제할 수 없습니다.");
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("QUESTION_HAS_ANSWERS");
    }

    @Test
    @DisplayName("거절하면 질문과 답변과 질문 순서가 그대로이다")
    void withAnswers_dbUnchanged() {
        FormQuestion first = question("첫째", 0);
        FormQuestion second = question("둘째", 1);
        FormQuestion third = question("셋째", 2);
        answer(second, "2026011", "답1");
        answer(second, "2026012", "답2");
        em.flush();
        em.clear();

        catchThrowable(() -> service.deleteQuestion(second.getId()));

        em.flush();
        em.clear();
        assertThat(questionRepository.findByFormOrderByOrderIndex(form))
                .extracting(FormQuestion::getContent).containsExactly("첫째", "둘째", "셋째");
        assertThat(questionRepository.findByFormOrderByOrderIndex(form))
                .extracting(FormQuestion::getOrderIndex).containsExactly(0, 1, 2);
        assertThat(answerRepository.count()).isEqualTo(2);
        assertThat(answerRepository.findAll()).extracting(ApplicationAnswer::getAnswer)
                .containsExactlyInAnyOrder("답1", "답2");
    }

    @Test
    @DisplayName("답변이 하나뿐이어도(경계) 거절된다")
    void singleAnswer_rejected() {
        FormQuestion q = question("하나", 0);
        answer(q, "2026021", "답");
        em.flush();
        em.clear();

        Throwable thrown = catchThrowable(() -> service.deleteQuestion(q.getId()));

        assertThat(((BusinessException) thrown).getCode()).isEqualTo("QUESTION_HAS_ANSWERS");
        assertThat(questionRepository.findById(q.getId())).isPresent();
    }

    @Test
    @DisplayName("답변이 없는 질문은 지금처럼 지워지고 남은 질문의 순서가 다시 매겨진다")
    void withoutAnswers_deleted() {
        FormQuestion first = question("첫째", 0);
        FormQuestion second = question("둘째", 1);
        FormQuestion third = question("셋째", 2);
        em.flush();
        em.clear();

        ApplicationFormResponse response = service.deleteQuestion(second.getId());

        assertThat(response.getQuestions()).extracting(ApplicationFormResponse.QuestionResponse::getContent)
                .containsExactly("첫째", "셋째");
        assertThat(response.getQuestions()).extracting(ApplicationFormResponse.QuestionResponse::getOrderIndex)
                .containsExactly(0, 1);
        em.flush();
        em.clear();
        assertThat(questionRepository.findById(second.getId())).isEmpty();
    }

    @Test
    @DisplayName("다른 질문의 답변은 영향이 없다: 답변이 없는 질문은 다른 질문에 답변이 있어도 지워진다")
    void otherQuestionAnswered_doesNotBlock() {
        FormQuestion answered = question("답변 있음", 0);
        FormQuestion empty = question("답변 없음", 1);
        answer(answered, "2026031", "답");
        em.flush();
        em.clear();

        service.deleteQuestion(empty.getId());

        em.flush();
        em.clear();
        assertThat(questionRepository.findById(empty.getId())).isEmpty();
        assertThat(questionRepository.findById(answered.getId())).isPresent();
        assertThat(answerRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("존재하지 않는 질문은 지금처럼 RESOURCE_NOT_FOUND")
    void missing_notFound() {
        Throwable thrown = catchThrowable(() -> service.deleteQuestion(424_242L));

        assertThat(((BusinessException) thrown).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("지원서를 지우면(탈퇴 익명화로 답변이 정리되면) 질문을 다시 지울 수 있다")
    void afterAnswersRemoved_deletable() {
        FormQuestion q = question("지원 동기", 0);
        ApplicationAnswer a = answer(q, "2026041", "답");
        em.flush();
        answerRepository.deleteByApplication(a.getApplication());
        em.flush();
        em.clear();

        service.deleteQuestion(q.getId());

        em.flush();
        em.clear();
        assertThat(questionRepository.findById(q.getId())).isEmpty();
    }
}
