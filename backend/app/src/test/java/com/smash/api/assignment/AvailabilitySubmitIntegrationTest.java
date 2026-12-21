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

import java.util.Arrays;
import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 가능 요일 제출의 검증 (진짜 DB(H2)): 중복 제거, 활동 중이 아닌 계정 거절(ALREADY_ASSIGNED보다 먼저),
 * 없는 조는 404이고 아무것도 바뀌지 않음, 빈 배열의 현재 동작, 정상 제출.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(AssignmentService.class)
class AvailabilitySubmitIntegrationTest {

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

    private User user(Status status) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%04d", seq)).name("부원" + seq).password("pw")
                .department("체육").phone("010-1111-1111").joinTerm("2026-1")
                .role(Role.MEMBER).status(status).build());
    }

    private Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    private AvailabilityRequest request(Long... ids) {
        AvailabilityRequest r = new AvailabilityRequest();
        ReflectionTestUtils.setField(r, "groupIds", Arrays.asList(ids));
        return r;
    }

    private List<Long> savedGroupIds(User u) {
        em.flush();
        em.clear();
        return availabilityRepository.findByUser(userRepository.findById(u.getId()).orElseThrow())
                .stream().map(a -> a.getGroup().getId()).sorted().toList();
    }

    private void assertBusiness(Throwable thrown, String code) {
        assertThat(thrown).isInstanceOf(BusinessException.class);
        assertThat(((BusinessException) thrown).getCode()).isEqualTo(code);
    }

    @Test
    @DisplayName("정상 제출: 고른 조가 저장되고 응답은 같은 순서의 목록이다")
    void normalSubmit() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.WED, TimeSlot.SLOT_15_17);

        List<AvailabilityResponse> result = service.submitAvailability(u.getId(), request(g2.getId(), g1.getId()));

        assertThat(result).extracting(AvailabilityResponse::getGroupId).containsExactly(g2.getId(), g1.getId());
        assertThat(savedGroupIds(u)).containsExactlyInAnyOrder(g1.getId(), g2.getId());
    }

    @Test
    @DisplayName("다시 제출하면 전체가 바뀐다 (덮어쓰기)")
    void resubmitReplaces() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        service.submitAvailability(u.getId(), request(g1.getId()));

        service.submitAvailability(u.getId(), request(g2.getId()));

        assertThat(savedGroupIds(u)).containsExactly(g2.getId());
    }

    @Test
    @DisplayName("같은 조를 여러 번 보내도 한 번만 저장되고 응답에도 한 번만 나온다 (처음 순서 유지)")
    void duplicatesRemoved() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);

        List<AvailabilityResponse> result = service.submitAvailability(
                u.getId(), request(g2.getId(), g1.getId(), g2.getId(), g1.getId(), g2.getId()));

        assertThat(result).extracting(AvailabilityResponse::getGroupId).containsExactly(g2.getId(), g1.getId());
        assertThat(savedGroupIds(u)).containsExactly(g1.getId(), g2.getId());
        assertThat(availabilityRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("가입 전(PENDING) 계정은 NOT_ACTIVE로 거절되고 아무것도 저장되지 않는다")
    void pendingRejected() {
        User u = user(Status.PENDING);
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);

        Throwable thrown = catchThrowable(() -> service.submitAvailability(u.getId(), request(g.getId())));

        assertBusiness(thrown, "NOT_ACTIVE");
        assertThat(savedGroupIds(u)).isEmpty();
    }

    @Test
    @DisplayName("불합격(REJECTED) 계정도 NOT_ACTIVE이고 아무것도 저장되지 않는다")
    void rejectedRejected() {
        User u = user(Status.REJECTED);
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);

        assertBusiness(catchThrowable(() -> service.submitAvailability(u.getId(), request(g.getId()))), "NOT_ACTIVE");
        assertThat(savedGroupIds(u)).isEmpty();
    }

    @Test
    @DisplayName("탈퇴(삭제)한 계정은 상태가 ACTIVE로 남아 있어도 NOT_ACTIVE이고 아무것도 저장되지 않는다")
    void withdrawnRejected() {
        User u = user(Status.ACTIVE);
        u.withdraw();
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);

        assertBusiness(catchThrowable(() -> service.submitAvailability(u.getId(), request(g.getId()))), "NOT_ACTIVE");
        assertThat(savedGroupIds(u)).isEmpty();
    }

    @Test
    @DisplayName("활동 중이 아닌 계정 검사가 ALREADY_ASSIGNED보다 먼저다 (조가 있는 가입 전 계정은 NOT_ACTIVE)")
    void statusCheckBeforeAlreadyAssigned() {
        User u = user(Status.PENDING);
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        u.assignGroup(g.getId());

        assertBusiness(catchThrowable(() -> service.submitAvailability(u.getId(), request(g.getId()))), "NOT_ACTIVE");
    }

    @Test
    @DisplayName("조가 이미 있으면 ALREADY_ASSIGNED이고 기존 가능 요일은 그대로다")
    void alreadyAssigned() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        availabilityRepository.save(MemberAvailability.builder().user(u).group(g1).build());
        u.assignGroup(g1.getId());

        assertBusiness(catchThrowable(() -> service.submitAvailability(u.getId(), request(g2.getId()))), "ALREADY_ASSIGNED");
        assertThat(savedGroupIds(u)).containsExactly(g1.getId());
    }

    @Test
    @DisplayName("없는 조가 하나라도 있으면 RESOURCE_NOT_FOUND이고 일부도 저장되지 않으며 기존 가능 요일이 그대로 남는다")
    void missingGroupSavesNothing() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        availabilityRepository.save(MemberAvailability.builder().user(u).group(g1).build());

        Throwable thrown = catchThrowable(() -> service.submitAvailability(u.getId(), request(g2.getId(), 9999L)));

        assertBusiness(thrown, "RESOURCE_NOT_FOUND");
        assertThat(savedGroupIds(u)).containsExactly(g1.getId());
    }

    @Test
    @DisplayName("조 번호 목록에 null이 섞이면 INVALID_REQUEST(400)이고 아무것도 바뀌지 않는다")
    void nullGroupIdRejected() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        availabilityRepository.save(MemberAvailability.builder().user(u).group(g1).build());

        Throwable thrown = catchThrowable(() -> service.submitAvailability(u.getId(), request(g1.getId(), null)));

        assertBusiness(thrown, "INVALID_REQUEST");
        assertThat(savedGroupIds(u)).containsExactly(g1.getId());
    }

    @Test
    @DisplayName("현재 동작 기록: 빈 배열을 보내면 허용되고 기존 가능 요일이 모두 지워진다 (앱이 막고 있다)")
    void emptyArrayCurrentBehavior() {
        User u = user(Status.ACTIVE);
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        availabilityRepository.save(MemberAvailability.builder().user(u).group(g1).build());

        List<AvailabilityResponse> result = service.submitAvailability(u.getId(), request());

        assertThat(result).isEmpty();
        assertThat(savedGroupIds(u)).isEmpty();
    }

    @Test
    @DisplayName("없는 계정은 RESOURCE_NOT_FOUND")
    void unknownUser() {
        assertBusiness(catchThrowable(() -> service.submitAvailability(99999L, request())), "RESOURCE_NOT_FOUND");
    }
}
