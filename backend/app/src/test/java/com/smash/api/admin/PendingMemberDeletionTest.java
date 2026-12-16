package com.smash.api.admin;

import com.smash.api.auth.WithdrawalService;
import com.smash.api.auth.MemberRegisterResponse;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.application.Application;
import com.smash.domain.application.ApplicationForm;
import com.smash.domain.application.ApplicationFormRepository;
import com.smash.domain.application.ApplicationRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeAll;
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
 * 가입 대기 계정 전용 삭제(deletePendingMember)를 진짜 DB(H2)에서 확인한다.
 * 가입 대기 목록(getPendingApplicants)에 나오는 사람만 지울 수 있고, 거절하는 경우에는 계정이 바뀌지 않는다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    AdminMemberService.class, WithdrawalService.class, LoginAttemptService.class,
    PendingMemberDeletionTest.Config.class
})
class PendingMemberDeletionTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired AdminMemberService service;
    @Autowired UserRepository userRepository;
    @Autowired ApplicationRepository applicationRepository;
    @Autowired ApplicationFormRepository formRepository;
    @Autowired EntityManager em;

    private static final Long OTHER_ADMIN_ID = 999_999L;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private User user(String studentNo, Status status, Role role) {
        return userRepository.save(User.builder()
                .studentNo(studentNo).name("이름" + studentNo).password("pw").department("체육")
                .phone("010-1111-1111").joinTerm("2026-1").role(role).status(status).build());
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    /** DB에서 다시 읽어 아무것도 바뀌지 않았는지 본다 */
    private void assertUntouched(User before, String studentNo, Status status) {
        em.flush();
        em.clear();
        User after = userRepository.findById(before.getId()).orElseThrow();
        assertThat(after.getStudentNo()).isEqualTo(studentNo);
        assertThat(after.getStatus()).isEqualTo(status);
        assertThat(after.getDeletedAt()).isNull();
        assertThat(after.getName()).isEqualTo(before.getName());
        assertThat(after.getPassword()).isNotNull();
    }

    @Test
    @DisplayName("가입 전(PENDING) 계정은 지워지고 익명화되며, 가입 대기 목록에서 사라진다")
    void pending_deleted() {
        User pending = user("2026001", Status.PENDING, Role.MEMBER);

        service.deletePendingMember(pending.getId(), OTHER_ADMIN_ID);

        em.flush();
        em.clear();
        User after = userRepository.findById(pending.getId()).orElseThrow();
        assertThat(after.getDeletedAt()).isNotNull();
        assertThat(after.getStudentNo()).isEqualTo("withdrawn-" + pending.getId());
        assertThat(after.getName()).isEqualTo("탈퇴한 회원");
        assertThat(service.getPendingApplicants()).extracting(MemberRegisterResponse::getId)
                .doesNotContain(pending.getId());
    }

    @Test
    @DisplayName("불합격(REJECTED) 계정도 지울 수 있다")
    void rejected_deleted() {
        User rejected = user("2026002", Status.REJECTED, Role.MEMBER);

        service.deletePendingMember(rejected.getId(), OTHER_ADMIN_ID);

        em.flush();
        em.clear();
        assertThat(userRepository.findById(rejected.getId()).orElseThrow().getDeletedAt()).isNotNull();
    }

    @Test
    @DisplayName("지우면 그 학번의 지원서도 기존 삭제와 같은 방식으로 익명화된다")
    void pending_deleteAnonymizesApplication() {
        ApplicationForm form = formRepository.save(ApplicationForm.builder().isActive(true).build());
        User pending = user("2026003", Status.PENDING, Role.MEMBER);
        Application app = applicationRepository.save(Application.builder()
                .form(form).name("지원자").studentNo("2026003").department("체육")
                .phone("010-0000-0000").availabilities("MON:SLOT_13_15").build());

        service.deletePendingMember(pending.getId(), OTHER_ADMIN_ID);

        em.flush();
        em.clear();
        Application after = applicationRepository.findById(app.getId()).orElseThrow();
        assertThat(after.getStudentNo()).isEqualTo("withdraw-app-" + app.getId());
        assertThat(after.getName()).isEqualTo("탈퇴한 지원자");
    }

    @Test
    @DisplayName("활동 중인 부원(ACTIVE)은 MEMBER_NOT_PENDING으로 거절되고 계정이 바뀌지 않는다")
    void active_rejected_untouched() {
        User active = user("2026004", Status.ACTIVE, Role.MEMBER);

        Throwable thrown = catchThrowable(
                () -> service.deletePendingMember(active.getId(), OTHER_ADMIN_ID));

        assertBusiness(thrown, "MEMBER_NOT_PENDING");
        assertThat(thrown).hasMessageContaining("가입 대기 중인 계정만");
        assertUntouched(active, "2026004", Status.ACTIVE);
    }

    @Test
    @DisplayName("임원 계정(ACTIVE)도 거절된다")
    void activeAdmin_rejected() {
        User admin = user("2026005", Status.ACTIVE, Role.ADMIN);

        Throwable thrown = catchThrowable(
                () -> service.deletePendingMember(admin.getId(), OTHER_ADMIN_ID));

        assertBusiness(thrown, "MEMBER_NOT_PENDING");
        assertUntouched(admin, "2026005", Status.ACTIVE);
    }

    @Test
    @DisplayName("이미 삭제된 계정은 ALREADY_DELETED이고 다시 바뀌지 않는다")
    void alreadyDeleted_rejected() {
        User pending = user("2026006", Status.PENDING, Role.MEMBER);
        service.deletePendingMember(pending.getId(), OTHER_ADMIN_ID);
        em.flush();
        em.clear();
        User deleted = userRepository.findById(pending.getId()).orElseThrow();
        var deletedAt = deleted.getDeletedAt();

        Throwable thrown = catchThrowable(
                () -> service.deletePendingMember(pending.getId(), OTHER_ADMIN_ID));

        assertBusiness(thrown, "ALREADY_DELETED");
        em.flush();
        em.clear();
        User after = userRepository.findById(pending.getId()).orElseThrow();
        assertThat(after.getDeletedAt()).isEqualTo(deletedAt);
        assertThat(after.getStudentNo()).isEqualTo("withdrawn-" + pending.getId());
    }

    @Test
    @DisplayName("존재하지 않는 id는 RESOURCE_NOT_FOUND (삭제됨, 대기 아님과 구분된다)")
    void missing_rejected() {
        Throwable thrown = catchThrowable(
                () -> service.deletePendingMember(424_242L, OTHER_ADMIN_ID));

        assertBusiness(thrown, "RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("세 가지 거절 코드는 서로 다르다")
    void rejectionCodesAreDistinct() {
        User active = user("2026007", Status.ACTIVE, Role.MEMBER);
        User gone = user("2026008", Status.PENDING, Role.MEMBER);
        service.deletePendingMember(gone.getId(), OTHER_ADMIN_ID);

        String notPending = ((BusinessException) catchThrowable(
                () -> service.deletePendingMember(active.getId(), OTHER_ADMIN_ID))).getCode();
        String deleted = ((BusinessException) catchThrowable(
                () -> service.deletePendingMember(gone.getId(), OTHER_ADMIN_ID))).getCode();
        String missing = ((BusinessException) catchThrowable(
                () -> service.deletePendingMember(777_777L, OTHER_ADMIN_ID))).getCode();

        assertThat(List.of(notPending, deleted, missing)).doesNotHaveDuplicates();
    }

    @Test
    @DisplayName("본인 계정은 이 경로로도 지울 수 없다 (INVALID_REQUEST)")
    void self_rejected() {
        User pendingAdmin = user("2026009", Status.PENDING, Role.ADMIN);

        Throwable thrown = catchThrowable(
                () -> service.deletePendingMember(pendingAdmin.getId(), pendingAdmin.getId()));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertUntouched(pendingAdmin, "2026009", Status.PENDING);
    }

    @Test
    @DisplayName("가입 대기 목록에 나오는 사람은 모두 지울 수 있고, 목록에 없는 사람은 지울 수 없다")
    void exactlyThePendingListIsDeletable() {
        User p1 = user("2026101", Status.PENDING, Role.MEMBER);
        User p2 = user("2026102", Status.REJECTED, Role.MEMBER);
        User a1 = user("2026103", Status.ACTIVE, Role.MEMBER);
        User a2 = user("2026104", Status.ACTIVE, Role.ADMIN);
        User gone = user("2026105", Status.PENDING, Role.MEMBER);
        service.deletePendingMember(gone.getId(), OTHER_ADMIN_ID);
        em.flush();
        em.clear();

        List<Long> listed = service.getPendingApplicants().stream()
                .map(MemberRegisterResponse::getId).toList();
        assertThat(listed).containsExactlyInAnyOrder(p1.getId(), p2.getId());

        for (User u : List.of(p1, p2, a1, a2, gone)) {
            Throwable thrown = catchThrowable(
                    () -> service.deletePendingMember(u.getId(), OTHER_ADMIN_ID));
            if (listed.contains(u.getId())) {
                assertThat(thrown).as("목록에 있는 사람 %s", u.getStudentNo()).isNull();
            } else {
                assertThat(thrown).as("목록에 없는 사람 %s", u.getStudentNo()).isInstanceOf(BusinessException.class);
            }
        }
        em.flush();
        em.clear();
        assertThat(service.getPendingApplicants()).isEmpty();
        assertThat(userRepository.findById(a1.getId()).orElseThrow().getDeletedAt()).isNull();
        assertThat(userRepository.findById(a2.getId()).orElseThrow().getDeletedAt()).isNull();
    }

    @Test
    @DisplayName("기존 deleteMember는 그대로다: ACTIVE 부원도 지운다 (부원 관리가 계속 쓴다)")
    void existingDeleteMember_unchanged() {
        User active = user("2026201", Status.ACTIVE, Role.MEMBER);
        user("2026202", Status.ACTIVE, Role.ADMIN);
        user("2026203", Status.ACTIVE, Role.ADMIN);

        service.deleteMember(active.getId(), OTHER_ADMIN_ID);

        em.flush();
        em.clear();
        assertThat(userRepository.findById(active.getId()).orElseThrow().getDeletedAt()).isNotNull();
    }
}
