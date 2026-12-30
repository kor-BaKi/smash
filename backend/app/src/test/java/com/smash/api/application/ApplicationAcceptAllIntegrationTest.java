package com.smash.api.application;

import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.*;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.user.*;
import jakarta.persistence.EntityManager;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.*;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 진짜 DB(H2)에서 전체 합격과 지원서 목록의 "이미 부원" 처리를 확인한다. 테스트마다 실제로 커밋한다(트랜잭션 없음).
 * 동시 실행의 잠금은 H2의 FOR UPDATE로 확인한 것이라, 운영 MariaDB(InnoDB)의 잠금은 같은 설계를 따르지만 이 테스트가 직접 증명하지는 않는다.
 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@Import(ApplicationService.class)
class ApplicationAcceptAllIntegrationTest {

    @Autowired ApplicationService service;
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

    @AfterEach
    void clean() {
        availabilityRepository.deleteAll();
        applicationRepository.deleteAll();
        userRepository.deleteAll();
        groupRepository.deleteAll();
        formRepository.deleteAll();
    }

    private Application apply(String studentNo) {
        return applicationRepository.save(Application.builder()
                .form(form).name("지원" + studentNo).studentNo(studentNo)
                .department("체육").phone("010-0000-0000").availabilities("MON:SLOT_13_15").build());
    }

    private User member(String studentNo, Status status) {
        return userRepository.save(User.builder()
                .studentNo(studentNo).name("부원" + studentNo).password("pw").department("체육")
                .phone("010-1111-1111").joinTerm("2026-1").role(Role.MEMBER).status(status).build());
    }

    private ApplicationStatus statusOf(Application a) {
        return applicationRepository.findById(a.getId()).orElseThrow().getStatus();
    }

    @Test
    @DisplayName("전체 합격: 부원이 아닌 지원서는 합격하고 부원이 만들어지며, 이미 부원인 지원서는 건너뛰고 상태가 그대로이다")
    void acceptAll_acceptsNewAndSkipsExisting() {
        Application fresh1 = apply("2026001");
        Application fresh2 = apply("2026002");
        Application already = apply("2026003");
        member("2026003", Status.ACTIVE);

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isEqualTo(2);
        assertThat(result.getSkipped()).isEqualTo(1);
        assertThat(result.getSkippedAlreadyMember()).isEqualTo(1);
        assertThat(result.getSkippedApplicationIds()).containsExactly(already.getId());
        assertThat(statusOf(fresh1)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(statusOf(fresh2)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(statusOf(already)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(userRepository.findByStudentNo("2026001")).get()
                .satisfies(u -> assertThat(u.getStatus()).isEqualTo(Status.PENDING));
        assertThat(userRepository.findByStudentNo("2026002")).isPresent();
        assertThat(userRepository.findAll().stream().filter(u -> u.getStudentNo().equals("2026003")).count())
                .isEqualTo(1);
        assertThat(availabilityRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("전체 합격: 이미 합격했거나 불합격한 지원서는 대상이 아니다 (상태 그대로)")
    void acceptAll_ignoresNonPending() {
        Application accepted = apply("2026011");
        Application rejected = apply("2026012");
        Application pending = apply("2026013");
        service.accept(accepted.getId());
        service.reject(rejected.getId(), com.smash.domain.application.ApplicationStatus.PENDING);
        long usersBefore = userRepository.count();

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isEqualTo(1);
        assertThat(result.getSkipped()).isZero();
        assertThat(statusOf(accepted)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(statusOf(rejected)).isEqualTo(ApplicationStatus.REJECTED);
        assertThat(statusOf(pending)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(userRepository.count()).isEqualTo(usersBefore + 1);
    }

    @Test
    @DisplayName("전체 합격: 상태가 승인 대기나 거절인 계정이 있는 학번도 이미 부원이다 (개별 합격과 같은 기준)")
    void acceptAll_anyExistingUserStatusCounts() {
        Application a = apply("2026021");
        Application b = apply("2026022");
        member("2026021", Status.PENDING);
        member("2026022", Status.REJECTED);

        AcceptAllResponse result = service.acceptAll();

        assertThat(result.getAccepted()).isZero();
        assertThat(result.getSkipped()).isEqualTo(2);
        assertThat(statusOf(a)).isEqualTo(ApplicationStatus.PENDING);
        assertThat(statusOf(b)).isEqualTo(ApplicationStatus.PENDING);
    }

    @Test
    @DisplayName("전체 합격을 두 번 연속 하면 두 번째는 할 일이 없다")
    void acceptAll_twiceIsIdempotent() {
        apply("2026031");
        apply("2026032");
        assertThat(service.acceptAll().getAccepted()).isEqualTo(2);
        AcceptAllResponse second = service.acceptAll();
        assertThat(second.getAccepted()).isZero();
        assertThat(second.getSkipped()).isZero();
        assertThat(userRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("전체 합격이 동시에 두 번 실행돼도 같은 지원서에서 부원이 두 번 만들어지지 않는다")
    void acceptAll_concurrent_noDuplicateUsers() throws Exception {
        for (int i = 1; i <= 6; i++) apply("20260" + (40 + i));
        ExecutorService pool = Executors.newFixedThreadPool(2);
        CountDownLatch start = new CountDownLatch(1);
        List<Future<Object>> futures = new ArrayList<>();
        for (int t = 0; t < 2; t++) {
            futures.add(pool.submit(() -> {
                start.await();
                try {
                    return service.acceptAll();
                } catch (Throwable e) {
                    return e;
                }
            }));
        }
        start.countDown();
        int acceptedTotal = 0;
        List<Throwable> errors = new ArrayList<>();
        for (Future<Object> f : futures) {
            Object r = f.get(30, TimeUnit.SECONDS);
            if (r instanceof AcceptAllResponse ok) acceptedTotal += ok.getAccepted();
            else errors.add((Throwable) r);
        }
        pool.shutdownNow();

        assertThat(errors).as("동시 실행에서도 오류 없이 끝난다").isEmpty();
        assertThat(acceptedTotal).as("두 요청의 합격 수 합이 지원서 수와 같다").isEqualTo(6);
        assertThat(userRepository.count()).isEqualTo(6);
        assertThat(userRepository.findAll().stream().map(User::getStudentNo).distinct().count()).isEqualTo(6);
    }

    @Test
    @DisplayName("목록과 상세의 alreadyMember: 같은 학번의 계정이 있으면 true")
    void listAndDetail_alreadyMemberFlag() {
        Application fresh = apply("2026051");
        Application already = apply("2026052");
        member("2026052", Status.ACTIVE);

        List<ApplicationResponse> list = service.getApplications();
        assertThat(list).hasSize(2);
        assertThat(list.stream().filter(r -> r.getId().equals(already.getId())).findFirst().orElseThrow()
                .isAlreadyMember()).isTrue();
        assertThat(list.stream().filter(r -> r.getId().equals(fresh.getId())).findFirst().orElseThrow()
                .isAlreadyMember()).isFalse();
        assertThat(service.getApplication(already.getId()).isAlreadyMember()).isTrue();
        assertThat(service.getApplication(fresh.getId()).isAlreadyMember()).isFalse();
    }

    @Test
    @DisplayName("목록은 지원서마다 users를 조회하지 않는다 (지원서가 3개일 때와 40개일 때 쿼리 수가 같다)")
    void list_noNPlusOne() {
        Statistics stats = em.getEntityManagerFactory().unwrap(SessionFactory.class).getStatistics();
        for (int i = 1; i <= 3; i++) apply("2027" + String.format("%03d", i));
        stats.clear();
        service.getApplications();
        long small = stats.getPrepareStatementCount();

        for (int i = 4; i <= 40; i++) {
            apply("2027" + String.format("%03d", i));
            if (i % 2 == 0) member("2027" + String.format("%03d", i), Status.ACTIVE);
        }
        stats.clear();
        List<ApplicationResponse> list = service.getApplications();
        long large = stats.getPrepareStatementCount();

        assertThat(list).hasSize(40);
        assertThat(large).as("쿼리 수는 지원서 수와 무관하다").isEqualTo(small);
    }

    @Test
    @DisplayName("개별 합격: 이미 부원이면 기존대로 거절하고 상태를 바꾸지 않는다")
    void accept_alreadyMember_unchanged() {
        Application already = apply("2026061");
        member("2026061", Status.ACTIVE);

        Throwable e = catchThrowable(() -> service.accept(already.getId()));

        assertThat(e).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) e).getCode()).isEqualTo("ALREADY_EXISTS");
        assertThat(statusOf(already)).isEqualTo(ApplicationStatus.PENDING);
    }

    @Test
    @DisplayName("개별 합격과 불합격, 불합격 취소는 기존대로 동작한다")
    void individualAcceptRejectCancel_unchanged() {
        Application a = apply("2026071");
        Application b = apply("2026072");

        service.accept(a.getId());
        assertThat(statusOf(a)).isEqualTo(ApplicationStatus.ACCEPTED);
        assertThat(userRepository.findByStudentNo("2026071")).isPresent();

        service.reject(b.getId(), com.smash.domain.application.ApplicationStatus.PENDING);
        assertThat(statusOf(b)).isEqualTo(ApplicationStatus.REJECTED);
        service.cancelReject(b.getId());
        assertThat(statusOf(b)).isEqualTo(ApplicationStatus.PENDING);
    }
}
