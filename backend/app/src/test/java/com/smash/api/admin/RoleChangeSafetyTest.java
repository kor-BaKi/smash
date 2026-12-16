package com.smash.api.admin;

import com.smash.api.auth.WithdrawalService;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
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

import org.springframework.test.util.ReflectionTestUtils;

import java.time.LocalDateTime;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 역할 변경에서 마지막 임원을 지킨다 (진짜 DB(H2)). 삭제, 탈퇴가 쓰는 "마지막 임원" 기준과 같은 기준을 쓴다.
 * 거절하면 역할이 바뀌지 않아야 하고, 그 밖의 현재 동작(같은 역할, 없는 id, 삭제된 계정)은 그대로이다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    AdminMemberService.class, WithdrawalService.class, LoginAttemptService.class,
    RoleChangeSafetyTest.Config.class
})
class RoleChangeSafetyTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired AdminMemberService service;
    @Autowired WithdrawalService withdrawalService;
    @Autowired UserRepository userRepository;
    @Autowired EntityManager em;

    private static final Long CALLER = 999_999L;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private User user(String studentNo, Role role, Status status) {
        return userRepository.save(User.builder()
                .studentNo(studentNo).name("이름" + studentNo).password("pw").department("체육")
                .phone("010-1111-1111").joinTerm("2026-1").role(role).status(status).build());
    }

    private Role roleInDb(User u) {
        em.flush();
        em.clear();
        return userRepository.findById(u.getId()).orElseThrow().getRole();
    }

    private void assertLastAdmin(Throwable thrown) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("LAST_ADMIN");
    }

    @Test
    @DisplayName("임원이 둘이면 한 명을 일반 부원으로 내릴 수 있다")
    void twoAdmins_demoteOne_ok() {
        User a = user("2026001", Role.ADMIN, Status.ACTIVE);
        user("2026002", Role.ADMIN, Status.ACTIVE);

        service.changeRole(a.getId(), "MEMBER");

        assertThat(roleInDb(a)).isEqualTo(Role.MEMBER);
    }

    @Test
    @DisplayName("마지막 임원을 일반 부원으로 내리면 LAST_ADMIN으로 거절되고 역할이 바뀌지 않는다")
    void lastAdmin_demote_rejected() {
        User only = user("2026011", Role.ADMIN, Status.ACTIVE);
        user("2026012", Role.MEMBER, Status.ACTIVE);

        Throwable thrown = catchThrowable(() -> service.changeRole(only.getId(), "MEMBER"));

        assertLastAdmin(thrown);
        assertThat(thrown).hasMessage("마지막 임원은 일반 부원으로 바꿀 수 없습니다. 다른 임원을 먼저 지정해 주세요.");
        assertThat(roleInDb(only)).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("경계: 삭제된 임원은 세지 않는다 (임원 둘 중 하나가 삭제되었으면 남은 한 명은 마지막 임원)")
    void deletedAdminNotCounted() {
        User deleted = user("2026021", Role.ADMIN, Status.ACTIVE);
        User remaining = user("2026022", Role.ADMIN, Status.ACTIVE);
        ReflectionTestUtils.setField(deleted, "deletedAt", LocalDateTime.now());
        em.flush();

        Throwable thrown = catchThrowable(() -> service.changeRole(remaining.getId(), "MEMBER"));

        assertLastAdmin(thrown);
        assertThat(roleInDb(remaining)).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("경계: 활동 중이 아닌 임원 계정(가입 대기)은 세지 않는다")
    void pendingAdminNotCounted() {
        user("2026031", Role.ADMIN, Status.PENDING);
        User active = user("2026032", Role.ADMIN, Status.ACTIVE);

        Throwable thrown = catchThrowable(() -> service.changeRole(active.getId(), "MEMBER"));

        assertLastAdmin(thrown);
        assertThat(roleInDb(active)).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("임원이 하나여도 같은 역할로 바꾸는 요청(ADMIN → ADMIN)은 지금처럼 성공한다")
    void lastAdmin_sameRole_ok() {
        User only = user("2026041", Role.ADMIN, Status.ACTIVE);

        service.changeRole(only.getId(), "ADMIN");

        assertThat(roleInDb(only)).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("일반 부원을 임원으로 올리거나 일반 부원을 MEMBER로 두는 요청은 지금처럼 성공한다")
    void promoteAndSameMember_ok() {
        User m = user("2026051", Role.MEMBER, Status.ACTIVE);
        service.changeRole(m.getId(), "MEMBER");
        assertThat(roleInDb(m)).isEqualTo(Role.MEMBER);

        service.changeRole(m.getId(), "ADMIN");
        assertThat(roleInDb(m)).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("존재하지 않는 id는 지금처럼 RESOURCE_NOT_FOUND")
    void missing_notFound() {
        Throwable thrown = catchThrowable(() -> service.changeRole(424_242L, "MEMBER"));

        assertThat(((BusinessException) thrown).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    @DisplayName("현재 동작 그대로: 삭제된 계정의 역할도 막힘 없이 바뀐다 (이번 보호는 활동 중인 임원에게만 적용)")
    void deletedAccount_behaviorUnchanged() {
        User gone = user("2026061", Role.ADMIN, Status.ACTIVE);
        user("2026062", Role.ADMIN, Status.ACTIVE);
        // 탈퇴 처리(withdraw)는 역할을 MEMBER로 되돌리므로, 임원 역할이 남은 삭제 계정을 직접 만든다
        ReflectionTestUtils.setField(gone, "deletedAt", LocalDateTime.now());
        em.flush();

        service.changeRole(gone.getId(), "MEMBER");

        assertThat(roleInDb(gone)).isEqualTo(Role.MEMBER);
    }

    @Test
    @DisplayName("현재 동작 그대로: 알 수 없는 역할 문자열은 IllegalArgumentException이다 (이번에 바꾸지 않았다)")
    void unknownRole_behaviorUnchanged() {
        User m = user("2026071", Role.MEMBER, Status.ACTIVE);

        Throwable thrown = catchThrowable(() -> service.changeRole(m.getId(), "SUPER"));

        assertThat(thrown).isInstanceOf(IllegalArgumentException.class);
        assertThat(roleInDb(m)).isEqualTo(Role.MEMBER);
    }

    @Test
    @DisplayName("삭제와 역할 변경이 같은 기준을 쓴다: 임원이 하나면 둘 다 LAST_ADMIN, 둘이면 둘 다 가능")
    void deleteAndRoleChange_agree() {
        User only = user("2026081", Role.ADMIN, Status.ACTIVE);

        assertLastAdmin(catchThrowable(() -> service.deleteMember(only.getId(), CALLER)));
        assertLastAdmin(catchThrowable(() -> service.changeRole(only.getId(), "MEMBER")));
        assertThat(withdrawalService.isLastAdmin(only)).isTrue();

        User second = user("2026082", Role.ADMIN, Status.ACTIVE);
        assertThat(withdrawalService.isLastAdmin(only)).isFalse();
        service.changeRole(second.getId(), "MEMBER");
        em.flush();
        em.clear();
        assertThat(withdrawalService.isLastAdmin(userRepository.findById(only.getId()).orElseThrow())).isTrue();
        assertLastAdmin(catchThrowable(() -> service.deleteMember(only.getId(), CALLER)));
    }

    @Test
    @DisplayName("임원이 아닌 계정은 마지막 임원이 아니다")
    void member_isNeverLastAdmin() {
        User m = user("2026091", Role.MEMBER, Status.ACTIVE);
        assertThat(withdrawalService.isLastAdmin(m)).isFalse();
    }
}
