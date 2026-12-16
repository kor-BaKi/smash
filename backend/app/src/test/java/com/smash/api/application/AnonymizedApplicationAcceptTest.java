package com.smash.api.application;

import com.smash.api.auth.WithdrawalService;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.application.ApplicationStatus;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 탈퇴해서 익명화된 지원서(학번 withdraw-app-{id})는 합격 처리(단건, 전체)에서 제외된다. 진짜 DB(H2)에서 확인한다.
 * 거절하거나 건너뛴 경우 지원서 상태와 계정, 가능 요일이 바뀌지 않아야 한다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    ApplicationService.class, WithdrawalService.class, LoginAttemptService.class,
    AnonymizedApplicationAcceptTest.Config.class
})
class AnonymizedApplicationAcceptTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired ApplicationService service;
    @Autowired WithdrawalService withdrawalService;
    @Autowired ApplicationFormRepository formRepository;
    @Autowired ApplicationRepository applicationRepository;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
    @Autowired EntityManager em;

    private ApplicationForm form;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        form = formRepository.save(ApplicationForm.builder().isActive(true).build());
    }

    private Application apply(String studentNo) {
        return applicationRepository.save(Application.builder()
                .form(form).name("지원" + studentNo).studentNo(studentNo)
                .department("체육").phone("010-0000-0000").availabilities("MON:SLOT_13_15").build());
    }

    /** 탈퇴로 익명화된 처리 대기 지원서 */
    private Application anonymizedPending(String studentNo) {
        Application a = apply(studentNo);
        a.anonymize();
        em.flush();
        return a;
    }

    private ApplicationStatus statusOf(Application a) {
        em.flush();
        em.clear();
        return applicationRepository.findById(a.getId()).orElseThrow().getStatus();
    }

    @Test
    @DisplayName("단건 합격: 익명화된 지원서는 APPLICATION_ANONYMIZED로 거절되고 상태와 계정이 그대로이다")
    void accept_anonymized_rejected() {
        Application anon = anonymizedPending("2026001");
        long usersBefore = userRepository.count();

        Throwable thrown = catchThrowable(() -> service.accept(anon.getId()));

        assertThat(thrown).isInstanceOf(BusinessException.class)
                .hasMessage("탈퇴한 지원자의 지원서는 합격 처리할 수 없습니다.");
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("APPLICATION_ANONYMIZED");
        assertThat(statusOf(anon)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(userRepository.count()).isEqualTo(usersBefore);
        assertThat(userRepository.findByStudentNo("withdraw-app-" + anon.getId())).isEmpty();
        assertThat(availabilityRepository.count()).isZero();
    }

    @Test
    @DisplayName("단건 합격: 보통 지원서는 지금처럼 합격하고 계정이 만들어진다")
    void accept_normal_stillWorks() {
        Application normal = apply("2026002");

        service.accept(normal.getId());

        assertThat(statusOf(normal)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(userRepository.findByStudentNo("2026002")).isPresent();
        assertThat(availabilityRepository.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("경계: 학번이 withdraw-app으로 시작하지만 접두사 전체(withdraw-app-)가 아니면 익명화가 아니다")
    void boundary_prefixMustMatchExactly() {
        assertThat(apply("withdraw-app").isAnonymized()).isFalse();
        assertThat(apply("withdraw-apple1").isAnonymized()).isFalse();
        assertThat(apply("2026003").isAnonymized()).isFalse();
        Application anon = apply("2026004");
        anon.anonymize();
        assertThat(anon.isAnonymized()).isTrue();
        assertThat(anon.getStudentNo()).isEqualTo("withdraw-app-" + anon.getId());
        assertThat(anon.getName()).isEqualTo("탈퇴한 지원자");
    }

    @Test
    @DisplayName("전체 합격: 익명화된 지원서는 건너뛰고 나머지는 지금처럼 처리하며, 건너뛴 이유별 건수를 준다")
    void acceptAll_skipsAnonymized() {
        Application fresh = apply("2026011");
        Application anon = anonymizedPending("2026012");
        Application alreadyMember = apply("2026013");
        userRepository.save(User.builder().studentNo("2026013").name("부원").password("pw").department("체육")
                .phone("010-1111-1111").role(Role.MEMBER).status(Status.ACTIVE).build());
        long usersBefore = userRepository.count();

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isEqualTo(1);
        assertThat(result.getSkipped()).isEqualTo(2);
        assertThat(result.getSkippedAlreadyMember()).isEqualTo(1);
        assertThat(result.getSkippedAnonymized()).isEqualTo(1);
        assertThat(result.getSkippedApplicationIds()).containsExactlyInAnyOrder(anon.getId(), alreadyMember.getId());
        assertThat(statusOf(fresh)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(statusOf(anon)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(statusOf(alreadyMember)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(userRepository.count()).isEqualTo(usersBefore + 1);
        assertThat(userRepository.findByStudentNo("withdraw-app-" + anon.getId())).isEmpty();
        assertThat(result.getSkipped()).isEqualTo(result.getSkippedAlreadyMember() + result.getSkippedAnonymized());
    }

    @Test
    @DisplayName("전체 합격: 익명화된 지원서만 있으면 아무것도 만들지 않는다")
    void acceptAll_onlyAnonymized() {
        Application anon = anonymizedPending("2026021");
        long usersBefore = userRepository.count();

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isZero();
        assertThat(result.getSkipped()).isEqualTo(1);
        assertThat(result.getSkippedAnonymized()).isEqualTo(1);
        assertThat(result.getSkippedAlreadyMember()).isZero();
        assertThat(statusOf(anon)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(userRepository.count()).isEqualTo(usersBefore);
    }

    @Test
    @DisplayName("전체 합격: 익명화된 지원서가 없으면 이전과 같은 응답이다 (skippedAnonymized 0)")
    void acceptAll_noAnonymized_sameAsBefore() {
        apply("2026031");

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isEqualTo(1);
        assertThat(result.getSkipped()).isZero();
        assertThat(result.getSkippedAnonymized()).isZero();
        assertThat(result.getSkippedApplicationIds()).isEmpty();
    }

    @Test
    @DisplayName("실제 탈퇴 흐름: 처리 대기 지원서를 둔 채 탈퇴하면 그 지원서는 합격 처리되지 않는다 (단건, 전체 모두)")
    void realWithdrawalThenAccept() {
        User member = userRepository.save(User.builder().studentNo("2026041").name("부원").password("pw")
                .department("체육").phone("010-1111-1111").role(Role.MEMBER).status(Status.ACTIVE).build());
        Application pending = apply("2026041");
        em.flush();

        withdrawalService.eraseAccount(member);
        em.flush();
        em.clear();

        Application after = applicationRepository.findById(pending.getId()).orElseThrow();
        assertThat(after.getStudentNo()).isEqualTo("withdraw-app-" + pending.getId());
        assertThat(after.getStatus()).isEqualTo(ApplicationStatus.PENDING);
        long usersBefore = userRepository.count();

        Throwable thrown = catchThrowable(() -> service.accept(pending.getId()));
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("APPLICATION_ANONYMIZED");
        AcceptAllResponse result = service.acceptAll();
        assertThat(result.getAccepted()).isZero();
        assertThat(result.getSkippedAnonymized()).isEqualTo(1);
        assertThat(userRepository.count()).isEqualTo(usersBefore);
    }

    @Test
    @DisplayName("목록 조회는 지금과 같다: 익명화된 지원서도 이름과 학번이 익명 값으로 그대로 나온다")
    void listUnchanged_showsAnonymizedApplication() {
        Application anon = anonymizedPending("2026051");

        List<ApplicationResponse> list = service.getApplications();

        assertThat(list).hasSize(1);
        assertThat(list.get(0).getId()).isEqualTo(anon.getId());
        assertThat(list.get(0).getName()).isEqualTo("탈퇴한 지원자");
        assertThat(list.get(0).getStudentNo()).isEqualTo("withdraw-app-" + anon.getId());
        assertThat(list.get(0).getStatus()).isEqualTo("PENDING");
        assertThat(list.get(0).isAlreadyMember()).isFalse();
    }
}
