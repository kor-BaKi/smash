package com.smash.api.assignment;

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
 * 조 배정 영역을 진짜 DB(H2)로 확인한다 (unique, 외래키 규칙을 거친다):
 * 미배정 대상은 활동 중(ACTIVE)인 사람만, 개별 조 변경과 조 비우기의 검사, 자동 배정 미리보기와 미배정 목록이 같은 기준을 쓰는지.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(AssignmentService.class)
class GroupAssignmentIntegrationTest {

    @Autowired AssignmentService service;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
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

    private User active(String name) {
        return user(name, Role.MEMBER, Status.ACTIVE);
    }

    private Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    private void flushAndClear() {
        em.flush();
        em.clear();
    }

    private User reload(User u) {
        flushAndClear();
        return userRepository.findById(u.getId()).orElseThrow();
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    // ---------------------------------------------------------------- 미배정 대상

    @Test
    @DisplayName("미배정 대상: 조가 없는 ACTIVE만 나온다 (가입 전, 불합격, 삭제된 계정, 이미 조가 있는 사람은 제외). 임원은 포함")
    void unassignedTargets_activeOnly() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User member = active("활동부원");
        User admin = user("임원", Role.ADMIN, Status.ACTIVE);
        user("가입전", Role.MEMBER, Status.PENDING);
        user("불합격", Role.MEMBER, Status.REJECTED);
        User deleted = active("삭제됨");
        deleted.withdraw();
        User assigned = active("배정됨");
        assigned.assignGroup(g.getId());
        flushAndClear();

        List<Long> ids = userRepository.findUnassignedMembers().stream().map(User::getId).toList();

        assertThat(ids).containsExactlyInAnyOrder(member.getId(), admin.getId());
    }

    @Test
    @DisplayName("미리보기와 미배정 목록(GET /admin/members/unassigned)이 같은 기준이다: 가입 전 계정은 어느 쪽에도 나오지 않는다")
    void previewAndUnassignedList_sameCriteria() {
        group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User member = active("활동부원");
        User pending = user("가입전", Role.MEMBER, Status.PENDING);
        flushAndClear();

        AssignmentPreviewResponse preview = service.preview();
        List<Long> previewTargets = preview.getBasedOnMemberIds();
        List<Long> listed = service.getUnassignedMembers().stream()
                .map(AssignmentPreviewResponse.UnassignedItem::getUserId).toList();

        assertThat(previewTargets).containsExactly(member.getId());
        assertThat(listed).containsExactly(member.getId());
        assertThat(preview.getUnassigned()).extracting(AssignmentPreviewResponse.UnassignedItem::getUserId)
                .doesNotContain(pending.getId());
    }

    // ---------------------------------------------------------------- 개별 조 변경

    @Test
    @DisplayName("개별 조 변경: ACTIVE 부원은 배정된다. 이미 조가 있는 부원의 조도 바꿀 수 있다 (부원 상세의 조 바꾸기)")
    void assignMember_activeAndAlreadyAssigned() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User member = active("활동부원");

        service.assignMember(member.getId(), g1.getId());
        assertThat(reload(member).getGroupId()).isEqualTo(g1.getId());

        service.assignMember(member.getId(), g2.getId());
        assertThat(reload(member).getGroupId()).isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("개별 조 변경: 없는 부원과 삭제된 계정은 404 RESOURCE_NOT_FOUND이고 조가 바뀌지 않는다")
    void assignMember_missingOrDeleted_404() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User deleted = active("삭제됨");
        deleted.withdraw();
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.assignMember(999999L, g.getId())), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> service.assignMember(deleted.getId(), g.getId())), "RESOURCE_NOT_FOUND");
        assertThat(reload(deleted).getGroupId()).isNull();
    }

    @Test
    @DisplayName("개별 조 변경: 가입 전, 불합격은 409 MEMBER_NOT_ACTIVE이고 조가 바뀌지 않는다")
    void assignMember_notActive_409() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User pending = user("가입전", Role.MEMBER, Status.PENDING);
        User rejected = user("불합격", Role.MEMBER, Status.REJECTED);

        assertBusiness(catchThrowable(() -> service.assignMember(pending.getId(), g.getId())), "MEMBER_NOT_ACTIVE");
        assertBusiness(catchThrowable(() -> service.assignMember(rejected.getId(), g.getId())), "MEMBER_NOT_ACTIVE");
        assertThat(reload(pending).getGroupId()).isNull();
        assertThat(reload(rejected).getGroupId()).isNull();
    }

    @Test
    @DisplayName("개별 조 변경: 없는 조는 404 RESOURCE_NOT_FOUND")
    void assignMember_missingGroup_404() {
        User member = active("활동부원");
        assertBusiness(catchThrowable(() -> service.assignMember(member.getId(), 999999L)), "RESOURCE_NOT_FOUND");
        assertThat(reload(member).getGroupId()).isNull();
    }

    // ---------------------------------------------------------------- 조 비우기

    @Test
    @DisplayName("조 비우기: 조가 비워진다. 조장이나 부조장이던 자리도 함께 비워지고, 다른 조의 자리는 그대로이다")
    void release_clearsGroupAndLeaderSlots() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User leader = user("조장", Role.ADMIN, Status.ACTIVE);
        User vice = user("부조장", Role.ADMIN, Status.ACTIVE);
        leader.assignGroup(g1.getId());
        vice.assignGroup(g1.getId());
        g1.assignLeader(leader.getId());
        g1.assignViceLeader(vice.getId());
        g2.assignLeader(vice.getId());
        flushAndClear();

        service.releaseMember(leader.getId());
        flushAndClear();
        assertThat(userRepository.findById(leader.getId()).orElseThrow().getGroupId()).isNull();
        Group after1 = groupRepository.findById(g1.getId()).orElseThrow();
        assertThat(after1.getLeaderUserId()).isNull();
        assertThat(after1.getViceLeaderUserId()).isEqualTo(vice.getId());

        service.releaseMember(vice.getId());
        flushAndClear();
        Group after1b = groupRepository.findById(g1.getId()).orElseThrow();
        assertThat(after1b.getViceLeaderUserId()).isNull();
        assertThat(groupRepository.findById(g2.getId()).orElseThrow().getLeaderUserId())
                .as("다른 조의 자리는 건드리지 않는다").isEqualTo(vice.getId());
    }

    @Test
    @DisplayName("조 비우기: 이미 조가 없으면 성공하고 아무것도 바뀌지 않는다 (멱등)")
    void release_alreadyUnassigned_idempotent() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User member = active("활동부원");
        g.assignLeader(member.getId());
        flushAndClear();

        service.releaseMember(member.getId());
        service.releaseMember(member.getId());

        assertThat(reload(member).getGroupId()).isNull();
        assertThat(groupRepository.findById(g.getId()).orElseThrow().getLeaderUserId())
                .as("조가 없는 사람은 아무것도 하지 않는다").isEqualTo(member.getId());
    }

    @Test
    @DisplayName("조 비우기: 없는 부원과 삭제된 계정은 404, 가입 전 계정도 정리할 수 있다")
    void release_missingDeletedAndNotActive() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User deleted = active("삭제됨");
        deleted.withdraw();
        User pending = user("가입전", Role.MEMBER, Status.PENDING);
        pending.assignGroup(g.getId());
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.releaseMember(999999L)), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> service.releaseMember(deleted.getId())), "RESOURCE_NOT_FOUND");
        service.releaseMember(pending.getId());
        assertThat(reload(pending).getGroupId()).isNull();
    }

    @Test
    @DisplayName("가능 요일은 조 비우기와 상관없이 그대로이다")
    void release_keepsAvailability() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User member = active("활동부원");
        member.assignGroup(g.getId());
        availabilityRepository.save(MemberAvailability.builder().user(member).group(g).build());
        flushAndClear();

        service.releaseMember(member.getId());

        assertThat(availabilityRepository.count()).isEqualTo(1);
    }
}
