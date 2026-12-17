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
import org.springframework.test.util.ReflectionTestUtils;

import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 자동 배정 확정의 검증과 미리보기의 조별 인원 균형 (진짜 DB(H2)).
 * 거절되는 경우에는 어떤 부원의 조도 바뀌지 않아야 한다 (전체 거절).
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(AssignmentService.class)
class AssignmentConfirmIntegrationTest {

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

    private User user(String name, Status status) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%03d", seq)).name(name).password("pw")
                .department("체육").phone("010-1111-1111").joinTerm("2026-1")
                .role(Role.MEMBER).status(status).build());
    }

    private User active(String name) {
        return user(name, Status.ACTIVE);
    }

    private Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    private void available(User u, Group... groups) {
        for (Group g : groups) {
            availabilityRepository.save(MemberAvailability.builder().user(u).group(g).build());
        }
    }

    private void flushAndClear() {
        em.flush();
        em.clear();
    }

    private Long groupOf(User u) {
        flushAndClear();
        return userRepository.findById(u.getId()).orElseThrow().getGroupId();
    }

    private AssignmentConfirmRequest request(List<Long> basedOn, Object[]... pairs) {
        AssignmentConfirmRequest r = new AssignmentConfirmRequest();
        ReflectionTestUtils.setField(r, "previewToken", "ignored");
        ReflectionTestUtils.setField(r, "basedOnMemberIds", basedOn);
        List<AssignmentConfirmRequest.AssignmentItem> items = new ArrayList<>();
        for (Object[] p : pairs) {
            AssignmentConfirmRequest.AssignmentItem item = new AssignmentConfirmRequest.AssignmentItem();
            ReflectionTestUtils.setField(item, "userId", p[0]);
            ReflectionTestUtils.setField(item, "groupId", p[1]);
            items.add(item);
        }
        ReflectionTestUtils.setField(r, "assignments", items);
        return r;
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    // ---------------------------------------------------------------- 확정

    @Test
    @DisplayName("확정: 미리보기 결과를 그대로 보내면 배정이 저장된다")
    void confirm_previewResult_saved() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User a = active("가");
        User b = active("나");
        available(a, g1);
        available(b, g1, g2);
        flushAndClear();

        AssignmentPreviewResponse preview = service.preview();
        List<Object[]> pairs = new ArrayList<>();
        for (AssignmentPreviewResponse.AssignmentItem item : preview.getAssignments()) {
            pairs.add(new Object[]{item.getUserId(), item.getAssignedGroupId()});
        }
        service.confirm(request(preview.getBasedOnMemberIds(), pairs.toArray(new Object[0][])));

        assertThat(groupOf(a)).isEqualTo(g1.getId());
        assertThat(groupOf(b)).isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("확정: 가능 요일을 내지 않은 부원은 assignments에 없어도 되고 미배정으로 남는다")
    void confirm_memberWithoutAssignmentStaysUnassigned() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        User noAvailability = active("나");
        available(a, g1);
        flushAndClear();

        service.confirm(request(List.of(a.getId(), noAvailability.getId()), new Object[]{a.getId(), g1.getId()}));

        assertThat(groupOf(a)).isEqualTo(g1.getId());
        assertThat(groupOf(noAvailability)).isNull();
    }

    @Test
    @DisplayName("확정: 대상 집합이 다르면 409 ASSIGNMENT_CONFLICT이고 아무것도 저장되지 않는다 (빠졌을 때, 늘었을 때)")
    void confirm_setMismatch_409() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        User b = active("나");
        available(a, g1);
        available(b, g1);
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId()), new Object[]{a.getId(), g1.getId()}))), "ASSIGNMENT_CONFLICT");
        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId(), b.getId(), 999999L), new Object[]{a.getId(), g1.getId()}))), "ASSIGNMENT_CONFLICT");
        assertThat(groupOf(a)).isNull();
        assertThat(groupOf(b)).isNull();
    }

    @Test
    @DisplayName("확정: 가입 전 계정이 대상 집합에 있다고 보내도 현재 대상(ACTIVE)과 달라서 409")
    void confirm_pendingInBasedOn_409() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        User pending = user("가입전", Status.PENDING);
        available(a, g1);
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId(), pending.getId()), new Object[]{a.getId(), g1.getId()}))), "ASSIGNMENT_CONFLICT");
        assertThat(groupOf(a)).isNull();
    }

    @Test
    @DisplayName("확정: 대상(basedOnMemberIds)에 없는 부원이 assignments에 있으면 400 INVALID_REQUEST이고 아무도 바뀌지 않는다")
    void confirm_userOutsideBasedOn_400() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User target = active("가");
        User alreadyAssigned = active("나");
        alreadyAssigned.assignGroup(g2.getId());
        available(target, g1);
        available(alreadyAssigned, g1);
        flushAndClear();

        Throwable thrown = catchThrowable(() -> service.confirm(request(List.of(target.getId()),
                new Object[]{target.getId(), g1.getId()},
                new Object[]{alreadyAssigned.getId(), g1.getId()})));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(groupOf(target)).as("앞의 정상 항목도 저장되지 않는다").isNull();
        assertThat(groupOf(alreadyAssigned)).isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("확정: 같은 부원이 두 번 들어 있으면 400 INVALID_REQUEST이고 아무도 바뀌지 않는다")
    void confirm_duplicateUser_400() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User a = active("가");
        available(a, g1, g2);
        flushAndClear();

        Throwable thrown = catchThrowable(() -> service.confirm(request(List.of(a.getId()),
                new Object[]{a.getId(), g1.getId()}, new Object[]{a.getId(), g2.getId()})));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(groupOf(a)).isNull();
    }

    @Test
    @DisplayName("확정: 부원이 가능하다고 내지 않은 조로 배정하면 400 INVALID_REQUEST이고 아무도 바뀌지 않는다")
    void confirm_outsideAvailability_400() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User a = active("가");
        User b = active("나");
        available(a, g1);
        available(b, g2);
        flushAndClear();

        Throwable thrown = catchThrowable(() -> service.confirm(request(List.of(a.getId(), b.getId()),
                new Object[]{a.getId(), g1.getId()}, new Object[]{b.getId(), g1.getId()})));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(groupOf(a)).isNull();
        assertThat(groupOf(b)).isNull();
    }

    @Test
    @DisplayName("확정: 가능 요일을 아예 내지 않은 부원을 배정하면 400 INVALID_REQUEST")
    void confirm_noAvailabilityAtAll_400() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId()), new Object[]{a.getId(), g1.getId()}))), "INVALID_REQUEST");
        assertThat(groupOf(a)).isNull();
    }

    @Test
    @DisplayName("확정: 없는 유저나 없는 조가 섞이면 404 RESOURCE_NOT_FOUND이고 앞의 정상 항목도 저장되지 않는다")
    void confirm_missingUserOrGroup_404_nothingSaved() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        User b = active("나");
        available(a, g1);
        available(b, g1);
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.confirm(request(List.of(a.getId(), b.getId()),
                new Object[]{a.getId(), g1.getId()}, new Object[]{999999L, g1.getId()}))), "RESOURCE_NOT_FOUND");
        assertBusiness(catchThrowable(() -> service.confirm(request(List.of(a.getId(), b.getId()),
                new Object[]{a.getId(), g1.getId()}, new Object[]{b.getId(), 999999L}))), "RESOURCE_NOT_FOUND");
        assertThat(groupOf(a)).isNull();
        assertThat(groupOf(b)).isNull();
    }

    @Test
    @DisplayName("확정: 항목에 부원이나 조 번호가 비어 있으면 400 INVALID_REQUEST")
    void confirm_nullFields_400() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User a = active("가");
        available(a, g1);
        flushAndClear();

        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId()), new Object[]{a.getId(), null}))), "INVALID_REQUEST");
        assertBusiness(catchThrowable(() -> service.confirm(
                request(List.of(a.getId()), new Object[]{null, g1.getId()}))), "INVALID_REQUEST");
    }

    // ---------------------------------------------------------------- 조별 인원 균형

    @Test
    @DisplayName("미리보기: 이미 인원이 많은 조는 피해서 새 부원을 넣는다 (기존 소속 인원이 카운터의 초기값)")
    void preview_avoidsGroupAlreadyFull() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        for (int i = 0; i < 3; i++) {
            active("기존" + i).assignGroup(g1.getId());
        }
        User newcomer = active("신입");
        available(newcomer, g1, g2);
        flushAndClear();

        AssignmentPreviewResponse preview = service.preview();

        assertThat(preview.getAssignments()).hasSize(1);
        assertThat(preview.getAssignments().get(0).getAssignedGroupId()).isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("미리보기: groupDistribution의 count는 기존 인원 + 새 배정이고, 가입 전과 삭제된 계정은 세지 않는다")
    void preview_distributionCountsExistingPlusNew() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        active("기존1").assignGroup(g1.getId());
        active("기존2").assignGroup(g1.getId());
        user("가입전", Status.PENDING).assignGroup(g2.getId());
        User deleted = active("삭제됨");
        deleted.assignGroup(g2.getId());
        deleted.withdraw();
        User newcomer = active("신입");
        available(newcomer, g1, g2);
        flushAndClear();

        AssignmentPreviewResponse preview = service.preview();

        Map<Long, Integer> counts = new java.util.LinkedHashMap<>();
        preview.getGroupDistribution().forEach(d -> counts.put(d.getGroupId(), d.getCount()));
        assertThat(counts).containsExactly(Map.entry(g1.getId(), 2), Map.entry(g2.getId(), 1));
        assertThat(preview.getAssignments().get(0).getAssignedGroupId()).isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("미리보기: 인원이 같으면 조 id가 낮은 쪽, 가능 조가 적은 부원이 먼저이다 (규칙 그대로)")
    void preview_tieBreakAndOrderUnchanged() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        active("기존").assignGroup(g1.getId());
        User flexible = active("유연");
        User picky = active("까다로움");
        available(flexible, g1, g2);
        available(picky, g1);
        flushAndClear();

        AssignmentPreviewResponse preview = service.preview();

        Map<Long, Long> assigned = new java.util.HashMap<>();
        preview.getAssignments().forEach(a -> assigned.put(a.getUserId(), a.getAssignedGroupId()));
        assertThat(assigned.get(picky.getId())).as("선택지 1개인 부원이 먼저, 그 조만 가능").isEqualTo(g1.getId());
        assertThat(assigned.get(flexible.getId())).as("g1 2명, g2 0명이라 g2").isEqualTo(g2.getId());
    }

    @Test
    @DisplayName("미리보기: 같은 입력이면 같은 결과이다 (결정적)")
    void preview_deterministic() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        Group g3 = group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        active("기존").assignGroup(g2.getId());
        for (int i = 0; i < 6; i++) {
            User u = active("신입" + i);
            available(u, g1, g2, g3);
        }
        flushAndClear();

        AssignmentPreviewResponse first = service.preview();
        AssignmentPreviewResponse second = service.preview();

        assertThat(second.getAssignments()).usingRecursiveComparison().isEqualTo(first.getAssignments());
        assertThat(second.getGroupDistribution()).usingRecursiveComparison().isEqualTo(first.getGroupDistribution());
        assertThat(first.getGroupDistribution()).extracting(AssignmentPreviewResponse.GroupDistribution::getGroupId)
                .containsExactly(g1.getId(), g2.getId(), g3.getId());
        assertThat(first.getGroupDistribution()).extracting(AssignmentPreviewResponse.GroupDistribution::getCount)
                .containsExactly(3, 2, 2);
    }
}
