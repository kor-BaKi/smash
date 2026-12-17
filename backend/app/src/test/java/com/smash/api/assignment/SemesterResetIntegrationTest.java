package com.smash.api.assignment;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import com.smash.common.crypto.FieldCrypto;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.availability.MemberAvailability;
import com.smash.domain.availability.MemberAvailabilityRepository;
import com.smash.domain.dues.DuesPayment;
import com.smash.domain.dues.DuesPaymentRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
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
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.transaction.annotation.Transactional;

import java.lang.reflect.Method;
import java.time.LocalDate;
import java.util.Base64;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 새 학기 초기화와 영향 요약 (진짜 DB(H2)):
 * 조, 가능 요일, 조장/부조장이 비워지는지, 다른 데이터(활동, 참여 기록, 회비, 역할, 상태)는 그대로인지,
 * 요약 값이 실제 결과와 항상 같은지, 요약이 DB를 바꾸지 않는지, 실행 로그에 개인정보가 없는지.
 */
@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import(AssignmentService.class)
class SemesterResetIntegrationTest {

    @Autowired AssignmentService service;
    @Autowired UserRepository userRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired MemberAvailabilityRepository availabilityRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ParticipationRepository participationRepository;
    @Autowired DuesPaymentRepository duesPaymentRepository;
    @Autowired EntityManager em;

    private ListAppender<ILoggingEvent> logs;
    private Logger logger;

    @BeforeAll
    static void crypto() {
        FieldCrypto.init(Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes()));
    }

    @BeforeEach
    void captureLogs() {
        logger = (Logger) LoggerFactory.getLogger(AssignmentService.class);
        logs = new ListAppender<>();
        logs.start();
        logger.addAppender(logs);
        logger.setLevel(Level.INFO);
    }

    @AfterEach
    void releaseLogs() {
        logger.detachAppender(logs);
    }

    private int seq = 0;

    private User user(String name, Role role, Status status) {
        seq++;
        return userRepository.save(User.builder()
                .studentNo("2026" + String.format("%03d", seq)).name(name).password("pw")
                .department("체육교육과").phone("010-9999-8888").joinTerm("2026-1")
                .role(role).status(status).build());
    }

    private Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    private void flushAndClear() {
        em.flush();
        em.clear();
    }

    /** 조 3개, 임원 2명(조장 2개, 부조장 1개), 조원 여러 명(가입 전 포함), 가능 요일 4건, 삭제된 계정 1개 */
    private record World(Group g1, Group g2, Group g3, User admin1, User admin2, User m1, User m2, User pending,
                         User noGroup, User deleted) {}

    private World world() {
        Group g1 = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        Group g2 = group(DayOfWeek.TUE, TimeSlot.SLOT_13_15);
        Group g3 = group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        User admin1 = user("임원1", Role.ADMIN, Status.ACTIVE);
        User admin2 = user("임원2", Role.ADMIN, Status.ACTIVE);
        User m1 = user("부원1", Role.MEMBER, Status.ACTIVE);
        User m2 = user("부원2", Role.MEMBER, Status.ACTIVE);
        User pending = user("가입전", Role.MEMBER, Status.PENDING);
        User noGroup = user("조없음", Role.MEMBER, Status.ACTIVE);
        User deleted = user("삭제됨", Role.MEMBER, Status.ACTIVE);
        admin1.assignGroup(g1.getId());
        admin2.assignGroup(g2.getId());
        m1.assignGroup(g1.getId());
        m2.assignGroup(g2.getId());
        pending.assignGroup(g3.getId());
        deleted.assignGroup(g3.getId());
        deleted.withdraw();
        g1.assignLeader(admin1.getId());
        g2.assignLeader(admin2.getId());
        g2.assignViceLeader(admin1.getId());
        availabilityRepository.save(MemberAvailability.builder().user(noGroup).group(g1).build());
        availabilityRepository.save(MemberAvailability.builder().user(noGroup).group(g2).build());
        availabilityRepository.save(MemberAvailability.builder().user(m1).group(g1).build());
        availabilityRepository.save(MemberAvailability.builder().user(m2).group(g3).build());
        flushAndClear();
        return new World(g1, g2, g3, admin1, admin2, m1, m2, pending, noGroup, deleted);
    }

    // ---------------------------------------------------------------- 실행

    @Test
    @DisplayName("초기화: 조 배정, 가능 요일, 조장, 부조장이 비워지고 조 자체는 남는다. 응답 건수가 실제와 같다")
    void reset_clearsAndCounts() {
        World w = world();

        SemesterResetResponse result = service.resetSemester(77L);
        flushAndClear();

        assertThat(userRepository.findAll()).allSatisfy(u -> assertThat(u.getGroupId()).isNull());
        assertThat(availabilityRepository.count()).isZero();
        assertThat(groupRepository.findAll()).hasSize(3).allSatisfy(g -> {
            assertThat(g.getLeaderUserId()).isNull();
            assertThat(g.getViceLeaderUserId()).isNull();
        });
        // 조가 있던 사람: 임원 2 + 부원 2 + 가입 전 1 = 5 (삭제된 계정은 탈퇴할 때 이미 조가 비워져 있다)
        assertThat(result.getReleasedCount()).isEqualTo(5);
        assertThat(result.getAvailabilityDeletedCount()).isEqualTo(4);
        assertThat(result.getLeaderClearedCount()).isEqualTo(2);
        assertThat(result.getViceLeaderClearedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("초기화는 활동, 참여 기록, 회비, 역할, 상태를 건드리지 않는다")
    void reset_leavesOtherDataUntouched() {
        World w = world();
        Group g1 = groupRepository.findById(w.g1().getId()).orElseThrow();
        User m1 = userRepository.findById(w.m1().getId()).orElseThrow();
        Activity activity = activityRepository.save(Activity.builder().group(g1)
                .activityDate(LocalDate.of(2026, 12, 7)).activityType(ActivityType.REGULAR)
                .createdBy(CreatedBy.MANUAL).build());
        participationRepository.save(Participation.builder().activity(activity).user(m1)
                .type(ParticipationType.REGULAR).build());
        duesPaymentRepository.save(DuesPayment.builder().user(m1).build());
        flushAndClear();

        service.resetSemester(77L);
        flushAndClear();

        assertThat(activityRepository.count()).isEqualTo(1);
        assertThat(participationRepository.count()).isEqualTo(1);
        assertThat(duesPaymentRepository.count()).isEqualTo(1);
        User admin1 = userRepository.findById(w.admin1().getId()).orElseThrow();
        assertThat(admin1.getRole()).isEqualTo(Role.ADMIN);
        assertThat(admin1.getStatus()).isEqualTo(Status.ACTIVE);
        assertThat(userRepository.findById(w.pending().getId()).orElseThrow().getStatus()).isEqualTo(Status.PENDING);
        assertThat(userRepository.findById(w.deleted().getId()).orElseThrow().getDeletedAt()).isNotNull();
    }

    @Test
    @DisplayName("아무것도 없을 때도 성공하고 모든 건수가 0이다")
    void reset_empty() {
        SemesterResetResponse result = service.resetSemester(77L);

        assertThat(result.getReleasedCount()).isZero();
        assertThat(result.getAvailabilityDeletedCount()).isZero();
        assertThat(result.getLeaderClearedCount()).isZero();
        assertThat(result.getViceLeaderClearedCount()).isZero();
    }

    @Test
    @DisplayName("초기화는 한 번의 트랜잭션이다 (쓰기 트랜잭션이고 읽기 전용이 아니다)")
    void reset_isOneWriteTransaction() throws Exception {
        Method reset = AssignmentService.class.getMethod("resetSemester", Long.class);
        Transactional tx = reset.getAnnotation(Transactional.class);
        assertThat(tx).isNotNull();
        assertThat(tx.readOnly()).isFalse();
        Method summary = AssignmentService.class.getMethod("getSemesterResetSummary");
        assertThat(summary.getAnnotation(Transactional.class).readOnly()).isTrue();
    }

    // ---------------------------------------------------------------- 영향 요약

    @Test
    @DisplayName("요약: 실행 결과와 같은 값이고, 요약을 몇 번 불러도 DB는 바뀌지 않는다")
    void summary_matchesActualResult_andIsReadOnly() {
        world();

        SemesterResetSummaryResponse first = service.getSemesterResetSummary();
        SemesterResetSummaryResponse second = service.getSemesterResetSummary();
        flushAndClear();

        assertThat(second).usingRecursiveComparison().isEqualTo(first);
        assertThat(userRepository.findByGroupIdIsNotNull()).hasSize(5);
        assertThat(availabilityRepository.count()).isEqualTo(4);

        SemesterResetResponse result = service.resetSemester(77L);

        assertThat(first.getReleasedMemberCount()).isEqualTo(result.getReleasedCount()).isEqualTo(5);
        assertThat(first.getAvailabilityCount()).isEqualTo(result.getAvailabilityDeletedCount()).isEqualTo(4);
        assertThat(first.getLeaderCount()).isEqualTo(result.getLeaderClearedCount()).isEqualTo(2);
        assertThat(first.getViceLeaderCount()).isEqualTo(result.getViceLeaderClearedCount()).isEqualTo(1);
    }

    @Test
    @DisplayName("요약: 초기화 뒤에는 모두 0이다")
    void summary_afterReset_isZero() {
        world();
        service.resetSemester(77L);
        flushAndClear();

        SemesterResetSummaryResponse summary = service.getSemesterResetSummary();

        assertThat(summary.getReleasedMemberCount()).isZero();
        assertThat(summary.getAvailabilityCount()).isZero();
        assertThat(summary.getLeaderCount()).isZero();
        assertThat(summary.getViceLeaderCount()).isZero();
    }

    @Test
    @DisplayName("요약: 가입 전 계정에 조가 있어도 초기화가 비우는 사람 수에 포함된다 (실제와 같은 기준)")
    void summary_countsEveryAccountWithGroup() {
        World w = world();
        assertThat(service.getSemesterResetSummary().getReleasedMemberCount()).isEqualTo(5);
        assertThat(userRepository.findById(w.pending().getId()).orElseThrow().getGroupId()).isNotNull();
    }

    // ---------------------------------------------------------------- 실행 로그

    @Test
    @DisplayName("실행 로그: INFO 한 줄에 관리자 id와 건수 4개가 있고 이름, 학번, 전화번호는 없다")
    void reset_logsOneInfoLineWithoutPersonalData() {
        world();

        service.resetSemester(77L);

        List<ILoggingEvent> resetLogs = logs.list.stream()
                .filter(e -> e.getFormattedMessage().contains("새 학기 초기화")).toList();
        assertThat(resetLogs).hasSize(1);
        ILoggingEvent event = resetLogs.get(0);
        assertThat(event.getLevel()).isEqualTo(Level.INFO);
        String line = event.getFormattedMessage();
        assertThat(line).contains("adminId=77", "releasedCount=5", "availabilityDeletedCount=4",
                "leaderClearedCount=2", "viceLeaderClearedCount=1");
        assertThat(line).doesNotContain("임원1", "부원1", "2026001", "010-9999-8888", "체육교육과");
    }

    @Test
    @DisplayName("요약은 로그를 남기지 않는다")
    void summary_doesNotLog() {
        world();
        service.getSemesterResetSummary();
        assertThat(logs.list).isEmpty();
    }
}
