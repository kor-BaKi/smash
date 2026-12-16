package com.smash.api.admin;

import com.smash.api.auth.WithdrawalService;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.GlobalExceptionHandler;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.method.annotation.AuthenticationPrincipalArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * DELETE /api/v1/admin/members/{userId}를 컨트롤러부터 DB(H2)까지 실제로 거친다 (서비스를 목으로 바꾸지 않는다).
 * 컨트롤러가 서비스를 부르지 않고 성공만 돌려주던 문제가 다시 생기면 여기서 잡힌다: 200만 보지 않고 DB에서 계정이 바뀌었는지 읽는다.
 * 로그인한 임원의 id는 JWT 주체(@AuthenticationPrincipal)로 들어온다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    AdminMemberController.class, AdminMemberService.class, WithdrawalService.class,
    LoginAttemptService.class, MemberDeleteEndToEndTest.Config.class
})
class MemberDeleteEndToEndTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired AdminMemberController controller;
    @Autowired UserRepository userRepository;
    @Autowired EntityManager em;
    private MockMvc mvc;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        mvc = MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new AuthenticationPrincipalArgumentResolver())
                .build();
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    private void loginAs(Long adminId) {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(adminId, null, List.of()));
    }

    private User user(String studentNo, Role role, Status status) {
        return userRepository.save(User.builder()
                .studentNo(studentNo).name("이름" + studentNo).password("pw").department("체육")
                .phone("010-1111-1111").joinTerm("2026-1").role(role).status(status).build());
    }

    private User reload(User u) {
        em.flush();
        em.clear();
        return userRepository.findById(u.getId()).orElseThrow();
    }

    private void assertUntouched(User before, String studentNo, Role role) {
        User after = reload(before);
        assertThat(after.getStudentNo()).isEqualTo(studentNo);
        assertThat(after.getDeletedAt()).isNull();
        assertThat(after.getName()).isEqualTo(before.getName());
        assertThat(after.getRole()).isEqualTo(role);
        assertThat(after.getPassword()).isNotNull();
    }

    @Test
    @DisplayName("ACTIVE 부원 삭제: 200이고 DB에서 계정이 실제로 익명화되고 삭제 처리된다")
    void activeMember_deleted() throws Exception {
        User admin = user("2026001", Role.ADMIN, Status.ACTIVE);
        user("2026002", Role.ADMIN, Status.ACTIVE);
        User member = user("2026003", Role.MEMBER, Status.ACTIVE);
        loginAs(admin.getId());

        mvc.perform(delete("/api/v1/admin/members/" + member.getId()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));

        User after = reload(member);
        assertThat(after.getStudentNo()).isEqualTo("withdrawn-" + member.getId());
        assertThat(after.getDeletedAt()).isNotNull();
        assertThat(after.getName()).isEqualTo("탈퇴한 회원");
        assertThat(after.getPassword()).isNull();
        assertThat(userRepository.findAllMembers()).extracting(User::getId).doesNotContain(member.getId());
    }

    @Test
    @DisplayName("가입 대기(PENDING) 계정도 이 경로로 지워진다 (현재 동작 그대로)")
    void pendingMember_deleted() throws Exception {
        User admin = user("2026011", Role.ADMIN, Status.ACTIVE);
        User pending = user("2026012", Role.MEMBER, Status.PENDING);
        loginAs(admin.getId());

        mvc.perform(delete("/api/v1/admin/members/" + pending.getId())).andExpect(status().isOk());

        assertThat(reload(pending).getDeletedAt()).isNotNull();
    }

    @Test
    @DisplayName("본인 삭제 요청은 400 INVALID_REQUEST로 거절되고 DB가 바뀌지 않는다")
    void self_rejected() throws Exception {
        User admin = user("2026021", Role.ADMIN, Status.ACTIVE);
        user("2026022", Role.ADMIN, Status.ACTIVE);
        loginAs(admin.getId());

        mvc.perform(delete("/api/v1/admin/members/" + admin.getId()))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.success").value(false))
                .andExpect(jsonPath("$.error.code").value("INVALID_REQUEST"))
                .andExpect(jsonPath("$.error.message").value("본인 계정은 설정의 회원 탈퇴를 이용해 주세요."));

        assertUntouched(admin, "2026021", Role.ADMIN);
    }

    @Test
    @DisplayName("마지막 임원 삭제 요청은 400 LAST_ADMIN으로 거절되고 DB가 바뀌지 않는다")
    void lastAdmin_rejected() throws Exception {
        User onlyAdmin = user("2026031", Role.ADMIN, Status.ACTIVE);
        user("2026032", Role.MEMBER, Status.ACTIVE);
        loginAs(987_654L);

        mvc.perform(delete("/api/v1/admin/members/" + onlyAdmin.getId()))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("LAST_ADMIN"))
                .andExpect(jsonPath("$.error.message")
                        .value("마지막 임원은 탈퇴할 수 없습니다. 다른 임원을 먼저 지정해 주세요."));

        assertUntouched(onlyAdmin, "2026031", Role.ADMIN);
    }

    @Test
    @DisplayName("임원이 둘이면 다른 임원은 지울 수 있다")
    void otherAdmin_deleted_whenTwoAdmins() throws Exception {
        User admin = user("2026041", Role.ADMIN, Status.ACTIVE);
        User other = user("2026042", Role.ADMIN, Status.ACTIVE);
        loginAs(admin.getId());

        mvc.perform(delete("/api/v1/admin/members/" + other.getId())).andExpect(status().isOk());

        assertThat(reload(other).getDeletedAt()).isNotNull();
    }

    @Test
    @DisplayName("존재하지 않는 id는 지금처럼 404 RESOURCE_NOT_FOUND (존재하지 않는 부원입니다.)")
    void missing_notFound() throws Exception {
        User admin = user("2026051", Role.ADMIN, Status.ACTIVE);
        loginAs(admin.getId());

        mvc.perform(delete("/api/v1/admin/members/424242"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"))
                .andExpect(jsonPath("$.error.message").value("존재하지 않는 부원입니다."));
    }

    @Test
    @DisplayName("이미 삭제된 계정은 지금처럼 404 RESOURCE_NOT_FOUND (이미 삭제된 계정입니다.)이고 다시 바뀌지 않는다")
    void alreadyDeleted_notFound() throws Exception {
        User admin = user("2026061", Role.ADMIN, Status.ACTIVE);
        User member = user("2026062", Role.MEMBER, Status.ACTIVE);
        loginAs(admin.getId());
        mvc.perform(delete("/api/v1/admin/members/" + member.getId())).andExpect(status().isOk());
        var deletedAt = reload(member).getDeletedAt();

        mvc.perform(delete("/api/v1/admin/members/" + member.getId()))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.error.code").value("RESOURCE_NOT_FOUND"))
                .andExpect(jsonPath("$.error.message").value("이미 삭제된 계정입니다."));

        User after = reload(member);
        assertThat(after.getDeletedAt()).isEqualTo(deletedAt);
        assertThat(after.getStudentNo()).isEqualTo("withdrawn-" + member.getId());
    }
}
