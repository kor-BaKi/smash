package com.smash.api.schedule;

import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.CreatedBy;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.group.TimeSlot;
import jakarta.persistence.EntityManager;
import jakarta.persistence.EntityManagerFactory;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.jdbc.AutoConfigureTestDatabase;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowable;

/**
 * 자유활동 기간 삭제가 기존 활동을 건드리지 않는 것과, 정규활동 일정의 groupExists와 PUT 검증 (진짜 DB(H2)).
 */
@DataJpaTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.ANY)
@Import({FreePeriodService.class, ScheduleService.class})
class AdminSettingsIntegrationTest {

    @Autowired FreePeriodService freePeriodService;
    @Autowired ScheduleService scheduleService;
    @Autowired FreePeriodRepository freePeriodRepository;
    @Autowired ActivityRepository activityRepository;
    @Autowired ActivityScheduleRepository scheduleRepository;
    @Autowired GroupRepository groupRepository;
    @Autowired EntityManager em;
    @Autowired EntityManagerFactory emf;

    private Group group(DayOfWeek day, TimeSlot slot) {
        return groupRepository.save(Group.builder().dayOfWeek(day).timeSlot(slot).build());
    }

    private ActivitySchedule schedule(DayOfWeek day, TimeSlot slot, boolean active) {
        return scheduleRepository.save(ActivitySchedule.builder().dayOfWeek(day).timeSlot(slot).isActive(active).build());
    }

    private ScheduleRequest request(Object[]... rows) {
        ScheduleRequest r = new ScheduleRequest();
        List<ScheduleRequest.ScheduleItem> items = new ArrayList<>();
        for (Object[] row : rows) {
            if (row == null) {
                items.add(null);
                continue;
            }
            ScheduleRequest.ScheduleItem item = new ScheduleRequest.ScheduleItem();
            ReflectionTestUtils.setField(item, "dayOfWeek", row[0]);
            ReflectionTestUtils.setField(item, "timeSlot", row[1]);
            ReflectionTestUtils.setField(item, "isActive", row[2]);
            items.add(item);
        }
        ReflectionTestUtils.setField(r, "schedules", items);
        return r;
    }

    private String code(Throwable t) {
        assertThat(t).isInstanceOf(BusinessException.class);
        return ((BusinessException) t).getCode();
    }

    // ---------------------------------------------------------------- 자유활동

    @Test
    @DisplayName("자유활동 기간을 지워도 이미 만들어진 활동은 그대로다 (종류도 바뀌지 않는다)")
    void deletePeriodKeepsActivities() {
        Group g = group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        FreePeriod period = freePeriodRepository.save(FreePeriod.builder()
                .startDate(LocalDate.of(2099, 1, 1)).endDate(LocalDate.of(2099, 1, 31)).build());
        Activity free = activityRepository.save(Activity.builder().group(g)
                .activityDate(LocalDate.of(2099, 1, 5)).activityType(ActivityType.FREE).createdBy(CreatedBy.AUTO).build());
        em.flush();
        em.clear();

        freePeriodService.delete(period.getId());
        em.flush();
        em.clear();

        assertThat(freePeriodRepository.count()).isZero();
        Activity after = activityRepository.findById(free.getId()).orElseThrow();
        assertThat(after.getActivityType()).isEqualTo(ActivityType.FREE);
    }

    @Test
    @DisplayName("진짜 DB에서도 겹침 검사와 수정(자기 자신 제외)이 같다")
    void overlapAndUpdateWithRealDb() {
        FreePeriodRequest a = new FreePeriodRequest();
        a.setStartDate(LocalDate.of(2099, 6, 10));
        a.setEndDate(LocalDate.of(2099, 6, 20));
        FreePeriodResponse first = freePeriodService.add(a);

        FreePeriodRequest startsInside = new FreePeriodRequest();
        startsInside.setStartDate(LocalDate.of(2099, 6, 15));
        startsInside.setEndDate(LocalDate.of(2099, 7, 5));
        assertThat(code(catchThrowable(() -> freePeriodService.add(startsInside)))).isEqualTo("OVERLAPPING_PERIOD");

        FreePeriodRequest b = new FreePeriodRequest();
        b.setStartDate(LocalDate.of(2099, 7, 1));
        b.setEndDate(LocalDate.of(2099, 7, 10));
        FreePeriodResponse second = freePeriodService.add(b);

        FreePeriodRequest grow = new FreePeriodRequest();
        grow.setStartDate(LocalDate.of(2099, 6, 10));
        grow.setEndDate(LocalDate.of(2099, 6, 30));
        freePeriodService.update(first.getId(), grow); // 자기 자신과는 겹치지 않는다

        FreePeriodRequest hitSecond = new FreePeriodRequest();
        hitSecond.setStartDate(LocalDate.of(2099, 6, 10));
        hitSecond.setEndDate(LocalDate.of(2099, 7, 1));
        assertThat(code(catchThrowable(() -> freePeriodService.update(first.getId(), hitSecond))))
                .isEqualTo("OVERLAPPING_PERIOD");
        assertThat(second.getId()).isNotEqualTo(first.getId());

        em.flush();
        em.clear();
        assertThat(freePeriodService.getAll()).extracting(FreePeriodResponse::getEndDate)
                .containsExactly(LocalDate.of(2099, 6, 30), LocalDate.of(2099, 7, 10));
    }

    // ---------------------------------------------------------------- 정규활동

    @Test
    @DisplayName("groupExists: 조가 만들어진 칸은 true, 없는 칸은 false이고 기존 필드는 그대로다")
    void groupExistsTrueAndFalse() {
        group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
        schedule(DayOfWeek.MON, TimeSlot.SLOT_13_15, true);
        schedule(DayOfWeek.MON, TimeSlot.SLOT_15_17, true);
        schedule(DayOfWeek.WED, TimeSlot.SLOT_15_17, false);
        em.flush();
        em.clear();

        List<ScheduleResponse> list = scheduleService.getSchedules();

        assertThat(list).extracting(s -> s.getDayOfWeek() + "/" + s.getTimeSlot() + "/" + s.isActive() + "/" + s.isGroupExists())
                .containsExactly(
                        "MON/SLOT_13_15/true/true",
                        "MON/SLOT_15_17/true/false",
                        "WED/SLOT_15_17/false/true");
        assertThat(list.get(0).getId()).isNotNull();
    }

    @Test
    @DisplayName("groupExists를 위해 읽는 쿼리 수는 행 수와 상관없이 같다 (조 목록은 한 번만 읽는다)")
    void queryCountIndependentOfRows() {
        group(DayOfWeek.MON, TimeSlot.SLOT_13_15);
        schedule(DayOfWeek.MON, TimeSlot.SLOT_13_15, true);
        em.flush();
        em.clear();
        Statistics stats = emf.unwrap(SessionFactory.class).getStatistics();
        stats.clear();
        scheduleService.getSchedules();
        long small = stats.getPrepareStatementCount();

        for (DayOfWeek d : DayOfWeek.values()) {
            for (TimeSlot t : TimeSlot.values()) {
                if (scheduleRepository.findByDayOfWeekAndTimeSlot(d, t).isEmpty()) {
                    schedule(d, t, true);
                    if (d != DayOfWeek.FRI) group(d, t);
                }
            }
        }
        em.flush();
        em.clear();
        stats.clear();
        List<ScheduleResponse> all = scheduleService.getSchedules();
        long large = stats.getPrepareStatementCount();

        assertThat(all).hasSize(10);
        assertThat(small).isEqualTo(2);
        assertThat(large).isEqualTo(small);
    }

    @Test
    @DisplayName("PUT: 정상 요청은 항목마다 갱신하고 없으면 만든다 (기존 동작)")
    void upsertKept() {
        schedule(DayOfWeek.MON, TimeSlot.SLOT_13_15, true);
        em.flush();
        em.clear();

        scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, false},
                new Object[]{DayOfWeek.TUE, TimeSlot.SLOT_15_17, true}));
        em.flush();
        em.clear();

        assertThat(scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.MON, TimeSlot.SLOT_13_15).orElseThrow().isActive()).isFalse();
        assertThat(scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.TUE, TimeSlot.SLOT_15_17).orElseThrow().isActive()).isTrue();
        assertThat(scheduleRepository.count()).isEqualTo(2);
    }

    @Test
    @DisplayName("PUT: 같은 요일과 시간대가 요청 안에 두 번이면 INVALID_REQUEST이고 아무것도 바뀌지 않는다")
    void duplicateRejected() {
        schedule(DayOfWeek.MON, TimeSlot.SLOT_13_15, true);
        em.flush();
        em.clear();

        Throwable t = catchThrowable(() -> scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, false},
                new Object[]{DayOfWeek.WED, TimeSlot.SLOT_13_15, true},
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, true})));

        assertThat(code(t)).isEqualTo("INVALID_REQUEST");
        em.flush();
        em.clear();
        assertThat(scheduleRepository.count()).isEqualTo(1);
        assertThat(scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.MON, TimeSlot.SLOT_13_15).orElseThrow().isActive()).isTrue();
    }

    @Test
    @DisplayName("PUT: 비어 있는 항목(null 항목, 값이 빠진 항목)은 INVALID_REQUEST이고 아무것도 저장하지 않는다")
    void blankItemsRejected() {
        assertThat(code(catchThrowable(() -> scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, true}, (Object[]) null))))).isEqualTo("INVALID_REQUEST");
        assertThat(code(catchThrowable(() -> scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, true},
                new Object[]{null, TimeSlot.SLOT_13_15, true}))))).isEqualTo("INVALID_REQUEST");
        assertThat(code(catchThrowable(() -> scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, null, true}))))).isEqualTo("INVALID_REQUEST");
        assertThat(code(catchThrowable(() -> scheduleService.updateSchedule(request(
                new Object[]{DayOfWeek.MON, TimeSlot.SLOT_13_15, null}))))).isEqualTo("INVALID_REQUEST");
        assertThat(scheduleRepository.count()).isZero();
    }

    @Test
    @DisplayName("현재 동작 기록: 빈 요청([])은 성공하고 아무것도 바꾸지 않는다")
    void emptyRequestCurrentBehavior() {
        schedule(DayOfWeek.MON, TimeSlot.SLOT_13_15, true);
        em.flush();
        em.clear();

        scheduleService.updateSchedule(request());

        assertThat(scheduleRepository.count()).isEqualTo(1);
        assertThat(scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.MON, TimeSlot.SLOT_13_15).orElseThrow().isActive()).isTrue();
    }
}
