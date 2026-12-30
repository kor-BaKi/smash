package com.smash.api.application;

import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationAnswer;
import com.smash.domain.application.ApplicationAnswerRepository;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationMemo;
import com.smash.domain.application.ApplicationMemoRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.application.FormQuestion;
import com.smash.domain.application.FormQuestionRepository;
import com.smash.domain.application.QuestionType;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import org.apache.poi.ss.usermodel.Workbook;
import org.apache.poi.xssf.usermodel.XSSFWorkbook;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.io.ByteArrayInputStream;
import java.time.Clock;
import java.time.LocalDate;
import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.doThrow;

/** 진짜 커밋으로 확인한다: 삭제는 한 건씩 따로 커밋한다 */
@DataJpaTest
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@ExtendWith(OutputCaptureExtension.class)
class ExpiredApplicationCleanerTest {

    private static final LocalDate TODAY = LocalDate.of(2027, 7, 2);
    private static final LocalDateTime OLD = LocalDateTime.of(2026, 1, 1, 12, 0);

    @Autowired ApplicationRepository applications;
    @Autowired ApplicationAnswerRepository answers;
    @MockitoSpyBean ApplicationMemoRepository memos;
    @Autowired ApplicationFormRepository forms;
    @Autowired FormQuestionRepository questions;
    @Autowired UserRepository users;
    @Autowired MemberAvailabilityRepository availabilities;
    @Autowired GroupRepository groups;
    @Autowired PlatformTransactionManager transactionManager;
    @Autowired JdbcTemplate db;

    private ExpiredApplicationCleaner cleaner;
    private ApplicationForm form;
    private FormQuestion question;
    private User admin;

    @BeforeEach
    void setUp() {
        cleaner = new ExpiredApplicationCleaner(applications, answers, memos, users, transactionManager, Clock.systemDefaultZone());
        form = forms.save(ApplicationForm.builder().isActive(true).build());
        question = questions.save(FormQuestion.builder().form(form).content("질문").questionType(QuestionType.values()[0])
                .isRequired(false).orderIndex(0).build());
        admin = users.save(User.builder().studentNo("admin").name("임원").role(Role.ADMIN).status(Status.ACTIVE).build());
    }

    @AfterEach
    void clean() {
        memos.deleteAll();
        answers.deleteAll();
        applications.deleteAll();
        questions.deleteAll();
        forms.deleteAll();
        users.deleteAll();
    }

    /** 답변과 메모가 하나씩 달린 지원서 */
    private Application apply(String studentNo, LocalDateTime createdAt) {
        Application a = applications.save(Application.builder().form(form).name("비밀이름").studentNo(studentNo)
                .department("d").phone("p").availabilities("MON:SLOT_13_15").build());
        answers.save(ApplicationAnswer.builder().application(a).question(question).answer("답").build());
        memos.save(ApplicationMemo.builder().application(a).admin(admin).content("메모").build());
        db.update("UPDATE application SET created_at = ? WHERE id = ?", createdAt, a.getId());
        return a;
    }

    @ParameterizedTest(name = "{0} 제출, {1} 실행 → 지움 {2}")
    @CsvSource({
            "2027-01-01, 2027-06-30, false", // 6개월 하루 전
            "2027-01-01, 2027-07-01, false", // 정확히 6개월: 이날까지 남긴다
            "2027-01-01, 2027-07-02, true",
            "2026-08-31, 2027-02-28, false", // 2월 31일이 없으면 2월의 마지막 날로 센다
            "2026-08-31, 2027-03-01, true",
            "2027-08-31, 2028-02-28, false", // 윤년은 2월 29일
            "2027-08-31, 2028-02-29, false",
            "2027-08-31, 2028-03-01, true",
            "2027-02-28, 2027-08-28, false",
            "2027-02-28, 2027-08-29, true",
            "2027-02-28, 2027-08-31, true",  // 오늘에서 6개월을 빼기만 하면 놓치는 날
            "2027-03-01, 2027-08-31, false"})
    @DisplayName("경계: 6개월 뒤 날짜까지 남기고 그다음 날 지운다 (제출 시각과 상관없다)")
    void boundary(LocalDate created, LocalDate today, boolean deleted) {
        apply("first", created.atStartOfDay());
        apply("last", created.atTime(23, 59, 59));

        assertThat(cleaner.clean(today)).isEqualTo(deleted ? 2 : 0);
        assertThat(applications.count()).isEqualTo(deleted ? 0 : 2);
    }

    @Test
    @DisplayName("상태와 상관없이 답변과 메모까지 지우고, 양식과 질문은 남긴다. 놓친 날의 것도 함께 지운다")
    void deletesWithChildren(CapturedOutput output) {
        apply("s1", OLD);
        Application accepted = apply("s2", OLD.minusMonths(3));
        Application rejected = apply("s3", OLD.minusYears(1));
        db.update("UPDATE application SET status = 'ACCEPTED' WHERE id = ?", accepted.getId());
        db.update("UPDATE application SET status = 'REJECTED' WHERE id = ?", rejected.getId());

        assertThat(cleaner.clean(TODAY)).isEqualTo(3);

        assertThat(applications.count() + answers.count() + memos.count()).isZero();
        assertThat(forms.count()).isEqualTo(1);
        assertThat(questions.count()).isEqualTo(1);
        assertThat(output.getOut()).contains("오래된 지원서 삭제: 3건").doesNotContain("비밀이름");
    }

    @Test
    @DisplayName("계정이 있는 학번, 이미 익명인 지원서, 아직 기한이 안 된 지원서는 답변과 메모까지 그대로 둔다")
    void keepsOthers() {
        users.save(User.builder().studentNo("member").name("n").role(Role.MEMBER).status(Status.ACTIVE).build());
        users.save(User.builder().studentNo("rejected").name("n").role(Role.MEMBER).status(Status.REJECTED).build());
        apply("member", OLD);
        apply("rejected", OLD);
        apply(Application.ANONYMIZED_STUDENT_NO_PREFIX + "7", OLD);
        apply("recent", TODAY.minusMonths(1).atStartOfDay());

        assertThat(cleaner.clean(TODAY)).isZero();

        assertThat(applications.count()).isEqualTo(4);
        assertThat(answers.count()).isEqualTo(4);
        assertThat(memos.count()).isEqualTo(4);
    }

    @Test
    @DisplayName("한 건이 실패하면 그 지원서는 답변까지 그대로 남고, 나머지는 지운다. 로그에는 건수만 남긴다")
    void oneFailureDoesNotStopTheRest(CapturedOutput output) {
        apply("s1", OLD);
        Application broken = apply("s2", OLD);
        apply("s3", OLD);
        doThrow(new IllegalStateException("비밀이름")).when(memos).deleteAllOfApplication(broken.getId());

        assertThat(cleaner.clean(TODAY)).isEqualTo(2);

        assertThat(applications.findAll()).extracting(Application::getStudentNo).containsExactly("s2");
        assertThat(answers.count()).isEqualTo(1);
        assertThat(memos.count()).isEqualTo(1);
        assertThat(output.getOut()).contains("오래된 지원서 삭제: 2건, 실패 1건").doesNotContain("비밀이름");
    }

    @Test
    @DisplayName("지운 뒤에도 지원서 목록과 엑셀이 열린다 (모두 지워졌을 때와 일부만 남았을 때)")
    void screensStillWork() throws Exception {
        ApplicationService service = new ApplicationService(forms, questions, applications, answers, users,
                availabilities, groups, memos);
        apply("old", OLD);
        Application recent = apply("recent", TODAY.minusDays(1).atStartOfDay());

        cleaner.clean(TODAY);
        assertThat(service.getApplications()).extracting(ApplicationResponse::getId).containsExactly(recent.getId());
        assertThat(rows(service.exportToExcel())).isEqualTo(2); // 제목 줄과 한 명

        cleaner.clean(TODAY.plusYears(1));
        assertThat(service.getApplications()).isEmpty();
        assertThat(rows(service.exportToExcel())).isEqualTo(1);
    }

    private static int rows(byte[] excel) throws Exception {
        try (Workbook book = new XSSFWorkbook(new ByteArrayInputStream(excel))) {
            return book.getSheetAt(0).getPhysicalNumberOfRows();
        }
    }

    @Test
    @DisplayName("매일 새벽 4시(Asia/Seoul)에 돈다")
    void schedule() throws Exception {
        Scheduled scheduled = ExpiredApplicationCleaner.class.getMethod("runDaily").getAnnotation(Scheduled.class);
        assertThat(scheduled.cron()).isEqualTo("0 0 4 * * *");
        assertThat(scheduled.zone()).isEqualTo("Asia/Seoul");
    }
}
