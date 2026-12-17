package com.smash.api.group;

import com.smash.api.admin.AdminMemberService;
import com.smash.api.auth.WithdrawalService;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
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

import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 조장/부조장 지정의 검증과 임원 강등 시 자리 정리 (진짜 DB(H2)).
 * 조장과 부조장은 활동 중인(ACTIVE) 임원만 맡고, 둘은 같은 사람일 수 없다 (어느 쪽을 먼저 지정하든).
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    GroupService.class, AdminMemberService.class, WithdrawalService.class, LoginAttemptService.class,
    GroupLeaderSafetyIntegrationTest.Config.class
})
class GroupLeaderSafetyIntegrationTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired GroupService groupService;
    @Autowired AdminMemberService adminMemberService;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired EntityManager em;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private int seq = 0;

    private User user(String name, Role role, Status status) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%03d", seq)).name(name).password("pw")
                .department("체육").phone("010-1111-1111").joinTerm("2026-1")
                .role(role).status(status).build());
    }

    private User admin(String name) {
        return user(name, Role.ADMIN, Status.ACTIVE);
    }

    private Group group(DayOfWeek day) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).build());
    }

    private Group reload(Group g) {
        em.flush();
        em.clear();
        return groupRepository.findById(g.getId()).orElseThrow();
    }

    private GroupRequest.LeaderRequest leaderRequest(Long userId) {
        GroupRequest.LeaderRequest r = new GroupRequest.LeaderRequest();
        ReflectionTestUtils.setField(r, "leaderUserId", userId);
        return r;
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    // ---------------------------------------------------------------- 조장

    @Test
    @DisplayName("조장 지정: 활동 중인 임원은 지정되고, 다시 같은 사람을 지정해도 성공한다")
    void leader_activeAdmin_ok() {
        Group g = group(DayOfWeek.MON);
        User a = admin("임원");

        groupService.assignLeader(g.getId(), leaderRequest(a.getId()));
        groupService.assignLeader(g.getId(), leaderRequest(a.getId()));

        assertThat(reload(g).getLeaderUserId()).isEqualTo(a.getId());
    }

    @Test
    @DisplayName("조장 지정: 일반 부원은 400 INVALID_REQUEST이고 조장이 바뀌지 않는다")
    void leader_member_400() {
        Group g = group(DayOfWeek.MON);
        User current = admin("기존 조장");
        g.assignLeader(current.getId());
        User member = user("부원", Role.MEMBER, Status.ACTIVE);

        Throwable thrown = catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(member.getId())));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(reload(g).getLeaderUserId()).isEqualTo(current.getId());
    }

    @Test
    @DisplayName("조장 지정: 없는 유저와 삭제된 계정은 404 RESOURCE_NOT_FOUND, 없는 조도 404")
    void leader_missingDeletedGroup_404() {
        Group g = group(DayOfWeek.MON);
        User deleted = admin("삭제된 임원");
        deleted.withdraw();
        em.flush();

        assertBusiness(catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(999999L))), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(deleted.getId()))), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> groupService.assignLeader(999999L, leaderRequest(1L))), "RESOURCE_NOT_FOUND");
        assertThat(reload(g).getLeaderUserId()).isNull();
    }

    @Test
    @DisplayName("조장 지정: 활동 중이 아닌(가입 전, 불합격) 임원 계정은 409 MEMBER_NOT_ACTIVE")
    void leader_notActive_409() {
        Group g = group(DayOfWeek.MON);
        User pending = user("가입 전 임원", Role.ADMIN, Status.PENDING);
        User rejected = user("불합격 임원", Role.ADMIN, Status.REJECTED);

        assertBusiness(catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(pending.getId()))), "MEMBER_NOT_ACTIVE");
        assertBusiness(catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(rejected.getId()))), "MEMBER_NOT_ACTIVE");
        assertThat(reload(g).getLeaderUserId()).isNull();
    }

    @Test
    @DisplayName("조장 지정: 이미 그 조의 부조장인 사람은 400 INVALID_REQUEST")
    void leader_alreadyVice_400() {
        Group g = group(DayOfWeek.MON);
        User a = admin("임원");
        groupService.assignViceLeader(g.getId(), a.getId());

        Throwable thrown = catchThrowable(() -> groupService.assignLeader(g.getId(), leaderRequest(a.getId())));

        assertBusiness(thrown, "INVALID_REQUEST");
        Group after = reload(g);
        assertThat(after.getLeaderUserId()).isNull();
        assertThat(after.getViceLeaderUserId()).isEqualTo(a.getId());
    }

    // ---------------------------------------------------------------- 부조장

    @Test
    @DisplayName("부조장 지정: 활동 중인 임원은 지정된다")
    void vice_activeAdmin_ok() {
        Group g = group(DayOfWeek.MON);
        User a = admin("임원");

        groupService.assignViceLeader(g.getId(), a.getId());

        assertThat(reload(g).getViceLeaderUserId()).isEqualTo(a.getId());
    }

    @Test
    @DisplayName("부조장 지정: 일반 부원 400, 없는 유저와 삭제된 계정 404, 활동 중이 아닌 계정 409")
    void vice_rejections() {
        Group g = group(DayOfWeek.MON);
        User member = user("부원", Role.MEMBER, Status.ACTIVE);
        User deleted = admin("삭제된 임원");
        deleted.withdraw();
        User pending = user("가입 전 임원", Role.ADMIN, Status.PENDING);
        em.flush();

        assertBusiness(catchThrowable(() -> groupService.assignViceLeader(g.getId(), member.getId())), "INVALID_REQUEST");
        assertBusiness(catchThrowable(() -> groupService.assignViceLeader(g.getId(), 999999L)), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> groupService.assignViceLeader(g.getId(), deleted.getId())), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> groupService.assignViceLeader(g.getId(), pending.getId())), "MEMBER_NOT_ACTIVE");
        assertThat(reload(g).getViceLeaderUserId()).isNull();
    }

    @Test
    @DisplayName("부조장 지정: 그 조의 조장인 사람은 400 INVALID_REQUEST (조장을 먼저 지정한 경우)")
    void vice_alreadyLeader_400() {
        Group g = group(DayOfWeek.MON);
        User a = admin("임원");
        groupService.assignLeader(g.getId(), leaderRequest(a.getId()));

        Throwable thrown = catchThrowable(() -> groupService.assignViceLeader(g.getId(), a.getId()));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(reload(g).getViceLeaderUserId()).isNull();
    }

    @Test
    @DisplayName("다른 조에서는 같은 임원이 조장과 부조장을 맡을 수 있다 (같은 조에서만 막는다)")
    void sameAdminInDifferentGroups_allowed() {
        Group g1 = group(DayOfWeek.MON);
        Group g2 = group(DayOfWeek.TUE);
        User a = admin("임원");

        groupService.assignLeader(g1.getId(), leaderRequest(a.getId()));
        groupService.assignViceLeader(g2.getId(), a.getId());

        assertThat(reload(g1).getLeaderUserId()).isEqualTo(a.getId());
        assertThat(reload(g2).getViceLeaderUserId()).isEqualTo(a.getId());
    }

    // ---------------------------------------------------------------- 임원 강등

    @Test
    @DisplayName("임원을 부원으로 바꾸면 그 사람이 맡은 모든 조의 조장/부조장 자리가 비워지고 다른 사람의 자리는 그대로이다")
    void demotion_clearsSlots() {
        Group g1 = group(DayOfWeek.MON);
        Group g2 = group(DayOfWeek.TUE);
        Group g3 = group(DayOfWeek.WED);
        User demoted = admin("강등될 임원");
        User other = admin("다른 임원");
        g1.assignLeader(demoted.getId());
        g2.assignViceLeader(demoted.getId());
        g2.assignLeader(other.getId());
        g3.assignViceLeader(other.getId());
        em.flush();

        adminMemberService.changeRole(demoted.getId(), "MEMBER");
        em.flush();
        em.clear();

        assertThat(userRepository.findById(demoted.getId()).orElseThrow().getRole()).isEqualTo(Role.MEMBER);
        assertThat(groupRepository.findById(g1.getId()).orElseThrow().getLeaderUserId()).isNull();
        Group after2 = groupRepository.findById(g2.getId()).orElseThrow();
        assertThat(after2.getViceLeaderUserId()).isNull();
        assertThat(after2.getLeaderUserId()).isEqualTo(other.getId());
        assertThat(groupRepository.findById(g3.getId()).orElseThrow().getViceLeaderUserId()).isEqualTo(other.getId());
    }

    @Test
    @DisplayName("마지막 임원은 여전히 강등되지 않고(LAST_ADMIN) 자리도 그대로이다")
    void demotion_lastAdmin_slotsKept() {
        Group g = group(DayOfWeek.MON);
        User onlyAdmin = admin("마지막 임원");
        g.assignLeader(onlyAdmin.getId());
        em.flush();

        Throwable thrown = catchThrowable(() -> adminMemberService.changeRole(onlyAdmin.getId(), "MEMBER"));

        assertBusiness(thrown, "LAST_ADMIN");
        assertThat(reload(g).getLeaderUserId()).isEqualTo(onlyAdmin.getId());
        assertThat(userRepository.findById(onlyAdmin.getId()).orElseThrow().getRole()).isEqualTo(Role.ADMIN);
    }

    @Test
    @DisplayName("부원을 임원으로 올리는 것은 조장/부조장 자리를 건드리지 않는다")
    void promotion_doesNotTouchSlots() {
        Group g = group(DayOfWeek.MON);
        User admin = admin("임원");
        User member = user("부원", Role.MEMBER, Status.ACTIVE);
        g.assignLeader(admin.getId());
        em.flush();

        adminMemberService.changeRole(member.getId(), "ADMIN");

        assertThat(reload(g).getLeaderUserId()).isEqualTo(admin.getId());
        assertThat(userRepository.findById(member.getId()).orElseThrow().getRole()).isEqualTo(Role.ADMIN);
    }
}
