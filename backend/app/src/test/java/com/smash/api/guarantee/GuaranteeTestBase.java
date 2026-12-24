package com.smash.api.guarantee;

import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.*;
import com.smash.domain.duesround.DuesRound;
import com.smash.domain.duesround.DuesRoundRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.semester.Semester;
import com.smash.domain.semester.SemesterRepository;
import com.smash.domain.user.Role;
import com.smash.domain.user.Status;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;

import java.time.LocalDate;

/** 보장 기간 통합 테스트 공통 준비 (진짜 DB, 제어할 수 있는 시계). 기본 오늘은 2026-11-01 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
public abstract class GuaranteeTestBase {

    @Autowired protected GroupRepository groupRepository;
    @Autowired protected UserRepository userRepository;
    @Autowired protected ActivityRepository activityRepository;
    @Autowired protected ParticipationRepository participationRepository;
    @Autowired protected ActivityScheduleRepository scheduleRepository;
    @Autowired protected FreePeriodRepository freePeriodRepository;
    @Autowired protected SemesterRepository semesterRepository;
    @Autowired protected DuesRoundRepository roundRepository;
    @Autowired protected EntityManager em;
    @Autowired protected EntityManagerFactory emf;

    protected TestClock clock = new TestClock(LocalDate.of(2026, 11, 1));
    protected GuaranteePeriodService periodService;
    protected GuaranteeCounter counter;
    protected Group mon13;
    protected Group mon15;
    protected Group wed13;
    private int seq = 0;

    @BeforeEach
    void wireBase() {
        clock.set(LocalDate.of(2026, 11, 1));
        periodService = new GuaranteePeriodService(roundRepository, clock);
        SemesterService semesterService = new SemesterService(semesterRepository);
        counter = new GuaranteeCounter(activityRepository, scheduleRepository, freePeriodRepository,
                participationRepository, semesterService, periodService);
        mon13 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_13_15).build());
        mon15 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.MON).timeSlot(TimeSlot.SLOT_15_17).build());
        wed13 = groupRepository.save(Group.builder().dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).build());
    }

    protected static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    protected void today(LocalDate date) {
        clock.set(date);
    }

    /** 월~금 두 시간대 모두 활성 */
    protected void activateAllDays() {
        for (DayOfWeek day : DayOfWeek.values()) {
            for (TimeSlot slot : TimeSlot.values()) {
                scheduleRepository.save(ActivitySchedule.builder().dayOfWeek(day).timeSlot(slot).isActive(true).build());
            }
        }
    }

    protected void schedule(DayOfWeek day, boolean active) {
        scheduleRepository.save(ActivitySchedule.builder().dayOfWeek(day).timeSlot(TimeSlot.SLOT_13_15).isActive(active).build());
    }

    protected DuesRound round(String name, LocalDate start, LocalDate end) {
        return roundRepository.save(DuesRound.builder().name(name).startDate(start).endDate(end)
                .dueDate(end).baseFee(5000).perSessionFee(2000).build());
    }

    protected void freePeriod(LocalDate start, LocalDate end) {
        freePeriodRepository.save(FreePeriod.builder().startDate(start).endDate(end).build());
    }

    protected void semester(LocalDate start, LocalDate end) {
        semesterRepository.save(Semester.builder().startDate(start).endDate(end).build());
    }

    protected Activity act(Group g, LocalDate date, ActivityType type, boolean cancelled) {
        Activity a = Activity.builder().group(g).activityDate(date).activityType(type).createdBy(CreatedBy.AUTO).build();
        a.cancel(cancelled);
        return activityRepository.save(a);
    }

    protected Activity regular(Group g, LocalDate date) {
        return act(g, date, ActivityType.REGULAR, false);
    }

    protected User user(String name, Group g) {
        seq++;
        User u = User.builder().studentNo("2026" + String.format("%04d", seq)).name(name).password("x")
                .department("학과").phone("010").role(Role.MEMBER).status(Status.ACTIVE).build();
        if (g != null) {
            u.assignGroup(g.getId());
        }
        return userRepository.save(u);
    }

    protected void respond(User u, Activity a, ParticipationType t) {
        participationRepository.save(Participation.builder().activity(a).user(u).type(t).build());
    }

    protected void flushClear() {
        em.flush();
        em.clear();
    }

    protected int guaranteedOf(Group g, GuaranteePeriod period) {
        return counter.guaranteed(java.util.List.of(g), java.util.List.of(period)).of(g.getId(), period);
    }

    /** 11/30~12/18 회차 (월요일 3회: 11/30, 12/7, 12/14) */
    protected GuaranteePeriod decRound() {
        round("11월 2차", d(11, 30), LocalDate.of(2026, 12, 18));
        return periodService.periodFor(d(12, 7));
    }
}
