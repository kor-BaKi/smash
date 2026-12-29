package com.smash.api.assignment;

import com.smash.api.admin.AdminMemberService;
import com.smash.api.auth.WithdrawRequest;
import com.smash.api.auth.WithdrawalService;
import com.smash.auth.LoginAttemptService;
import com.smash.common.crypto.FieldCrypto;
import com.smash.common.exception.BusinessException;
import com.smash.domain.availability.MemberAvailability;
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
import org.springframework.test.util.ReflectionTestUtils;

import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 조를 떠나거나 임원이 아니게 된 사람의 조장, 부조장 자리를 비우는 규칙을 진짜 DB(H2)로 확인한다.
 * 조를 옮기면 떠나는 소속 조의 자리만, 강등, 탈퇴, 삭제는 모든 조의 자리를 비운다.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({
    AssignmentService.class, AdminMemberService.class, WithdrawalService.class, LoginAttemptService.class,
    LeaderSlotClearTest.Config.class
})
class LeaderSlotClearTest {

    static class Config {
        @Bean
        PasswordEncoder passwordEncoder() {
            return new BCryptPasswordEncoder();
        }
    }

    @Autowired AssignmentService assignmentService;
    @Autowired AdminMemberService adminMemberService;
    @Autowired WithdrawalService withdrawalService;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
    @Autowired PasswordEncoder passwordEncoder;
    @Autowired EntityManager em;

    private Long mon;
    private Long tue;
    private Long wed;
    private Long me;
    private Long other;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void setUp() {
        mon = group(DayOfWeek.MON);
        tue = group(DayOfWeek.TUE);
        wed = group(DayOfWeek.WED);
        me = admin("2026001");
        other = admin("2026002");
    }

    private Long group(DayOfWeek day) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).build()).getId();
    }

    private Long admin(String studentNo) {
        return userRepository.save(User.builder().studentNo(studentNo).name("임원" + studentNo)
                .password(passwordEncoder.encode("pw")).department("체육").phone("010-1111-1111").joinTerm("2026-1")
                .role(Role.ADMIN).status(Status.ACTIVE).build()).getId();
    }

    private void flushAndClear() {
        em.flush();
        em.clear();
    }

    private void belongsTo(Long userId, Long groupId) {
        userRepository.findById(userId).orElseThrow().assignGroup(groupId);
        flushAndClear();
    }

    private void slots(Long groupId, Long leader, Long vice) {
        Group group = groupRepository.findById(groupId).orElseThrow();
        group.assignLeader(leader);
        group.assignViceLeader(vice);
        flushAndClear();
    }

    private void assertSlots(Long groupId, Long leader, Long vice) {
        flushAndClear();
        Group group = groupRepository.findById(groupId).orElseThrow();
        assertThat(group.getLeaderUserId()).as("조장").isEqualTo(leader);
        assertThat(group.getViceLeaderUserId()).as("부조장").isEqualTo(vice);
    }

    private Long groupOf(Long userId) {
        flushAndClear();
        return userRepository.findById(userId).orElseThrow().getGroupId();
    }

    // ---------------------------------------------------------------- 조 옮기기

    @Test
    @DisplayName("조장이 다른 조로 옮기면 떠나는 조의 조장 자리만 비워지고 그 조의 부조장은 그대로이다")
    void move_clearsLeaderOfLeavingGroup() {
        belongsTo(me, mon);
        slots(mon, me, other);

        assignmentService.assignMember(me, tue);

        assertThat(groupOf(me)).isEqualTo(tue);
        assertSlots(mon, null, other);
    }

    @Test
    @DisplayName("부조장이 다른 조로 옮기면 떠나는 조의 부조장 자리만 비워지고 그 조의 조장은 그대로이다")
    void move_clearsViceLeaderOfLeavingGroup() {
        belongsTo(me, mon);
        slots(mon, other, me);

        assignmentService.assignMember(me, tue);

        assertThat(groupOf(me)).isEqualTo(tue);
        assertSlots(mon, other, null);
    }

    @Test
    @DisplayName("새 조의 조장으로 먼저 지정하고 옮기면 새 조의 자리는 남고 옛 조의 자리만 비워진다 (앱의 순서)")
    void move_keepsLeaderOfNewGroup() {
        belongsTo(me, mon);
        slots(mon, me, null);
        slots(tue, me, other);

        assignmentService.assignMember(me, tue);

        assertSlots(mon, null, null);
        assertSlots(tue, me, other);
    }

    @Test
    @DisplayName("새 조의 부조장으로 먼저 지정하고 옮겨도 새 조의 자리는 남는다")
    void move_keepsViceLeaderOfNewGroup() {
        belongsTo(me, mon);
        slots(mon, null, me);
        slots(tue, other, me);

        assignmentService.assignMember(me, tue);

        assertSlots(mon, null, null);
        assertSlots(tue, other, me);
    }

    @Test
    @DisplayName("떠나는 조도 옮겨 가는 조도 아닌 조에서 맡은 자리는 그대로이다")
    void move_keepsUnrelatedGroups() {
        Long thu = group(DayOfWeek.THU);
        belongsTo(me, mon);
        slots(mon, me, null);
        slots(wed, me, other);
        slots(thu, other, me);

        assignmentService.assignMember(me, tue);

        assertSlots(mon, null, null);
        assertSlots(wed, me, other);
        assertSlots(thu, other, me);
    }

    @Test
    @DisplayName("같은 조로 옮기는 요청은 아무것도 바꾸지 않는다")
    void sameGroup_changesNothing() {
        belongsTo(me, mon);
        belongsTo(other, mon);
        slots(mon, me, other);
        slots(tue, other, me);

        assignmentService.assignMember(me, mon);
        assignmentService.assignMember(other, mon);

        assertThat(groupOf(me)).isEqualTo(mon);
        assertThat(groupOf(other)).isEqualTo(mon);
        assertSlots(mon, me, other);
        assertSlots(tue, other, me);
    }

    @Test
    @DisplayName("조가 없던 사람을 배정하면 맡은 자리는 모두 그대로이다")
    void noGroupBefore_keepsSlots() {
        slots(mon, me, null);
        slots(tue, null, me);

        assignmentService.assignMember(me, tue);

        assertThat(groupOf(me)).isEqualTo(tue);
        assertSlots(mon, me, null);
        assertSlots(tue, null, me);
    }

    @Test
    @DisplayName("없는 조로 옮기는 요청은 지금처럼 404이고 자리도 소속도 그대로이다")
    void missingGroup_changesNothing() {
        belongsTo(me, mon);
        slots(mon, me, null);

        Throwable thrown = catchThrowable(() -> assignmentService.assignMember(me, 999_999L));

        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo("RESOURCE_NOT_FOUND");
        assertThat(groupOf(me)).isEqualTo(mon);
        assertSlots(mon, me, null);
    }

    @Test
    @DisplayName("자동 배정 확정은 조장과 부조장 자리를 건드리지 않는다")
    void confirm_keepsSlots() {
        slots(mon, me, other);
        slots(tue, other, me);
        for (Long userId : List.of(me, other)) {
            availabilityRepository.save(MemberAvailability.builder()
                    .user(userRepository.findById(userId).orElseThrow())
                    .group(groupRepository.findById(tue).orElseThrow()).build());
        }
        flushAndClear();

        AssignmentConfirmRequest request = new AssignmentConfirmRequest();
        ReflectionTestUtils.setField(request, "basedOnMemberIds", List.of(me, other));
        ReflectionTestUtils.setField(request, "assignments", List.of(item(me, tue), item(other, tue)));
        assignmentService.confirm(request);

        assertThat(groupOf(me)).isEqualTo(tue);
        assertThat(groupOf(other)).isEqualTo(tue);
        assertSlots(mon, me, other);
        assertSlots(tue, other, me);
    }

    private AssignmentConfirmRequest.AssignmentItem item(Long userId, Long groupId) {
        AssignmentConfirmRequest.AssignmentItem item = new AssignmentConfirmRequest.AssignmentItem();
        ReflectionTestUtils.setField(item, "userId", userId);
        ReflectionTestUtils.setField(item, "groupId", groupId);
        return item;
    }

    // ---------------------------------------------------------------- 강등, 탈퇴, 삭제

    // 소속은 월요일 조, 자리는 세 조 모두에서 맡고 있다
    private void holdSlotsEverywhere() {
        belongsTo(me, mon);
        slots(mon, me, other);
        slots(tue, other, me);
        slots(wed, me, null);
    }

    private void assertClearedEverywhere() {
        assertSlots(mon, null, other);
        assertSlots(tue, other, null);
        assertSlots(wed, null, null);
    }

    @Test
    @DisplayName("임원에서 부원으로 바뀌면 소속과 상관없이 모든 조의 자리가 비워지고 다른 사람의 자리는 그대로이다")
    void demotion_clearsAllGroups() {
        holdSlotsEverywhere();
        adminMemberService.changeRole(me, "MEMBER");
        assertClearedEverywhere();
    }

    @Test
    @DisplayName("탈퇴하면 모든 조의 자리가 비워지고 다른 사람의 자리는 그대로이다")
    void withdrawal_clearsAllGroups() {
        holdSlotsEverywhere();
        WithdrawRequest request = new WithdrawRequest();
        ReflectionTestUtils.setField(request, "password", "pw");
        withdrawalService.withdraw(me, request);
        assertClearedEverywhere();
    }

    @Test
    @DisplayName("임원이 부원을 삭제하면 모든 조의 자리가 비워지고 다른 사람의 자리는 그대로이다")
    void deletion_clearsAllGroups() {
        holdSlotsEverywhere();
        adminMemberService.deleteMember(me, other);
        assertClearedEverywhere();
    }
}
