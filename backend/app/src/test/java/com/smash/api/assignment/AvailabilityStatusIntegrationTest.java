package com.smash.api.assignment;

import com.smash.common.crypto.FieldCrypto;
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
import jakarta.persistence.EntityManagerFactory;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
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

/**
 * 가능 요일 제출 현황 (진짜 DB(H2)): 대상 정의가 자동 배정 미리보기와 같은지, 제출/미제출 분리, 정렬, 쿼리 수.
 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(AssignmentService.class)
class AvailabilityStatusIntegrationTest {

    @Autowired AssignmentService service;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
    @Autowired EntityManager em;
    @Autowired EntityManagerFactory emf;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    private int seq = 0;

    private User user(String name, Status status) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%04d", seq)).name(name).password("pw")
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

    private AvailabilityStatusResponse status() {
        em.flush();
        em.clear();
        return service.getAvailabilityStatus();
    }

    private List<String> names(AvailabilityStatusResponse r) {
        return r.getNotSubmitted().stream().map(AvailabilityStatusResponse.NotSubmittedItem::getName).toList();
    }

    @Test
    @DisplayName("대상이 없으면 0과 빈 목록")
    void empty() {
        AvailabilityStatusResponse r = status();
        assertThat(r.getTargetCount()).isZero();
        assertThat(r.getSubmittedCount()).isZero();
        assertThat(r.getNotSubmittedCount()).isZero();
        assertThat(r.getNotSubmitted()).isEmpty();
    }

    @Test
    @DisplayName("제출한 부원과 안 한 부원이 나뉘고 합이 대상 수와 같다")
    void splitsSubmittedAndNot() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        User a = active("가나다");
        User b = active("나다라");
        User c = active("다라마");
        available(a, g1, g2); // 여러 개를 내도 한 명으로 센다
        available(c, g1);

        AvailabilityStatusResponse r = status();

        assertThat(r.getTargetCount()).isEqualTo(3);
        assertThat(r.getSubmittedCount()).isEqualTo(2);
        assertThat(r.getNotSubmittedCount()).isEqualTo(1);
        assertThat(r.getSubmittedCount() + r.getNotSubmittedCount()).isEqualTo(r.getTargetCount());
        assertThat(r.getNotSubmitted()).extracting(AvailabilityStatusResponse.NotSubmittedItem::getUserId)
                .containsExactly(b.getId());
    }

    @Test
    @DisplayName("대상 정의: 가입 전, 불합격, 삭제(탈퇴), 조가 있는 계정은 대상이 아니다")
    void targetDefinition() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        active("대상");
        user("가입전", Status.PENDING);
        user("불합격", Status.REJECTED);
        User withdrawn = active("탈퇴");
        withdrawn.withdraw();
        User assigned = active("조있음");
        assigned.assignGroup(g.getId());

        AvailabilityStatusResponse r = status();

        assertThat(r.getTargetCount()).isEqualTo(1);
        assertThat(names(r)).containsExactly("대상");
    }

    @Test
    @DisplayName("대상이 아닌 계정이 가능 요일을 갖고 있어도 제출 수에 들어가지 않는다")
    void nonTargetAvailabilityIsIgnored() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        User pending = user("가입전", Status.PENDING);
        available(pending, g);
        User assigned = active("조있음");
        available(assigned, g);
        assigned.assignGroup(g.getId());
        active("대상");

        AvailabilityStatusResponse r = status();

        assertThat(r.getTargetCount()).isEqualTo(1);
        assertThat(r.getSubmittedCount()).isZero();
        assertThat(r.getNotSubmittedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("안 낸 부원은 이름 가나다순이고 같은 이름이면 id 오름차순이다")
    void sortedByNameThenId() {
        User later = active("최하린");
        User first = active("강하준");
        User twinA = active("김서연");
        User twinB = active("김서연");
        User mid = active("박지후");

        AvailabilityStatusResponse r = status();

        assertThat(r.getNotSubmitted()).extracting(AvailabilityStatusResponse.NotSubmittedItem::getUserId)
                .containsExactly(first.getId(), twinA.getId(), twinB.getId(), mid.getId(), later.getId());
    }

    @Test
    @DisplayName("응답에는 id와 이름, 구분 이름만 있고 임원도 대상에 들어간다")
    void adminsAreTargetsAndOnlyIdAndName() {
        User admin = userRepository.save(User.builder()
                .studentNo("20250001").name("임원").password("pw").department("체육")
                .phone("010-2222-2222").joinTerm("2025-1").role(Role.ADMIN).status(Status.ACTIVE).build());

        AvailabilityStatusResponse r = status();

        assertThat(r.getTargetCount()).isEqualTo(1);
        assertThat(r.getNotSubmitted().get(0).getUserId()).isEqualTo(admin.getId());
        assertThat(AvailabilityStatusResponse.NotSubmittedItem.class.getDeclaredFields())
                .extracting(f -> f.getName()).containsExactlyInAnyOrder("userId", "name", "distinctName");
    }

    @Test
    @DisplayName("미리보기와 숫자가 같다: 미리보기의 unassigned 수 = notSubmittedCount, 대상 수 = 배정 + 못 한 수")
    void matchesPreview() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        for (int i = 0; i < 6; i++) {
            User u = active("부원" + i);
            if (i % 2 == 0) available(u, g1, g2);
        }
        user("가입전", Status.PENDING);
        User assigned = active("조있음");
        assigned.assignGroup(g1.getId());
        em.flush();
        em.clear();

        AssignmentPreviewResponse preview = service.preview();
        AvailabilityStatusResponse status = service.getAvailabilityStatus();

        assertThat(status.getNotSubmittedCount()).isEqualTo(preview.getUnassigned().size());
        assertThat(status.getTargetCount())
                .isEqualTo(preview.getAssignments().size() + preview.getUnassigned().size());
        assertThat(status.getTargetCount()).isEqualTo(preview.getBasedOnMemberIds().size());
        assertThat(status.getNotSubmitted()).extracting(AvailabilityStatusResponse.NotSubmittedItem::getUserId)
                .containsExactlyInAnyOrderElementsOf(
                        preview.getUnassigned().stream().map(AssignmentPreviewResponse.UnassignedItem::getUserId).toList());
    }

    @Test
    @DisplayName("쿼리 수는 부원 수와 상관없이 같다 (부원별 조회가 없다)")
    void queryCountDoesNotGrowWithMembers() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        for (int i = 0; i < 3; i++) {
            User u = active("소규모" + i);
            if (i == 0) available(u, g);
        }
        em.flush();
        em.clear();
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        stats.clear();
        service.getAvailabilityStatus();
        long small = stats.getPrepareStatementCount();

        for (int i = 0; i < 40; i++) {
            User u = active("대규모" + i);
            if (i % 3 == 0) available(u, g);
        }
        em.flush();
        em.clear();
        stats.clear();
        AvailabilityStatusResponse r = service.getAvailabilityStatus();
        long large = stats.getPrepareStatementCount();

        assertThat(r.getTargetCount()).isEqualTo(43);
        assertThat(small).isEqualTo(3); // 대상, 제출한 사람, 활동 중인 이름(구분 이름용)
        assertThat(large).isEqualTo(small);
    }
}
