package com.smash.api.guarantee;

import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;
import com.smash.scheduler.ActivityScheduler;
import org.hibernate.SessionFactory;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 보장 횟수의 예측이 요일과 시간대를 함께 보는지. 날짜를 하루씩 넘기며 진짜 ActivityScheduler로 활동을 만들고, 그날 낮의 분모를 본다.
 * 회차는 11/30~12/18 (월요일 11/30, 12/7, 12/14).
 */
class GuaranteeSlotTest extends GuaranteeTestBase {

    private static final LocalDate BEFORE = d(11, 27);
    private static final LocalDate AFTER = LocalDate.of(2026, 12, 21);

    private ActivityScheduler scheduler;
    private GuaranteePeriod period;

    @BeforeEach
    void setUp() {
        scheduler = new ActivityScheduler(scheduleRepository, activityRepository, groupRepository, freePeriodRepository,
                userRepository, null, participationRepository, new SemesterService(semesterRepository));
        period = decRound();
    }

    private static LocalDate dec(int day) {
        return LocalDate.of(2026, 12, day);
    }

    private void set(TimeSlot slot, boolean active) {
        ActivitySchedule s = scheduleRepository.findByDayOfWeekAndTimeSlot(DayOfWeek.MON, slot).orElseGet(() ->
                ActivitySchedule.builder().dayOfWeek(DayOfWeek.MON).timeSlot(slot).isActive(active).build());
        s.updateActive(active);
        scheduleRepository.saveAndFlush(s);
    }

    /** 회차 전부터 끝난 뒤까지 하루씩: 자정에 활동을 만들고, 그날 낮에 할 일(일정 바꾸기)을 한 뒤 분모를 잰다 */
    private List<Integer> daily(Group group, Map<LocalDate, Runnable> changes) {
        List<Integer> counts = new ArrayList<>();
        for (LocalDate day = BEFORE; !day.isAfter(AFTER); day = day.plusDays(1)) {
            today(day);
            scheduler.createActivitiesFor(day);
            changes.getOrDefault(day, () -> { }).run();
            flushClear();
            counts.add(guaranteedOf(group, period));
        }
        return counts;
    }

    /** 이어진 같은 값을 하나로: [3, 3, 2, 2] → [3, 2] */
    private static List<Integer> steps(List<Integer> counts) {
        List<Integer> steps = new ArrayList<>();
        for (Integer c : counts) {
            if (steps.isEmpty() || !steps.getLast().equals(c)) {
                steps.add(c);
            }
        }
        return steps;
    }

    @Test
    @DisplayName("두 시간대 모두 켬: 두 조 모두 회차 내내 3이다")
    void bothOn() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, true);

        assertThat(steps(daily(mon13, Map.of()))).containsExactly(3);
        assertThat(guaranteedOf(mon15, period)).isEqualTo(3); // 위에서 두 조의 활동이 함께 만들어졌다
    }

    @Test
    @DisplayName("3-5시만 끔: 3-5시 조는 처음부터 끝까지 0이다 (날마다 줄어들지 않는다)")
    void onlyOtherSlotOn_neverCounted() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, false);

        assertThat(steps(daily(mon15, Map.of()))).containsExactly(0);
        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);
    }

    @Test
    @DisplayName("3-5시만 켬: 3-5시 조는 3, 일정이 아예 없는 1-3시 조는 0이다")
    void onlyThisSlotOn() {
        set(TimeSlot.SLOT_15_17, true);

        assertThat(steps(daily(mon15, Map.of()))).containsExactly(3);
        assertThat(guaranteedOf(mon13, period)).isZero();
    }

    @Test
    @DisplayName("둘 다 끔: 0이다")
    void bothOff() {
        set(TimeSlot.SLOT_13_15, false);
        set(TimeSlot.SLOT_15_17, false);

        assertThat(steps(daily(mon13, Map.of()))).containsExactly(0);
        assertThat(guaranteedOf(mon15, period)).isZero();
    }

    @Test
    @DisplayName("중간에 끔: 그때 한 번만 줄고 이후 날짜가 지나도 그대로다 (다른 시간대가 켜져 있어도)")
    void turnedOffMidway_changesOnce() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, true);

        var counts = daily(mon15, Map.of(dec(2), () -> set(TimeSlot.SLOT_15_17, false)));

        assertThat(steps(counts)).containsExactly(3, 1); // 11/30에 이미 만든 활동만 남는다
        assertThat(guaranteedOf(mon13, period)).isEqualTo(3);
    }

    @Test
    @DisplayName("활동 날 낮에 끔: 이미 만든 그날 활동은 세고, 이후로 그대로다")
    void turnedOffOnActivityDay() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, true);

        var counts = daily(mon15, Map.of(dec(7), () -> set(TimeSlot.SLOT_15_17, false)));

        assertThat(steps(counts)).containsExactly(3, 2);
        assertThat(counts.get((int) ChronoUnit.DAYS.between(BEFORE, dec(7)))).isEqualTo(2); // 끈 그날 바로
    }

    @Test
    @DisplayName("껐다가 다시 켬: 켠 때 한 번 늘고 그대로다 (꺼져 있던 12/7은 활동이 없어 세지 않는다)")
    void turnedOnAgain() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, true);
        Map<LocalDate, Runnable> changes = new TreeMap<>();
        changes.put(dec(2), () -> set(TimeSlot.SLOT_15_17, false));
        changes.put(dec(9), () -> set(TimeSlot.SLOT_15_17, true));

        assertThat(steps(daily(mon15, changes))).containsExactly(3, 1, 2);
    }

    @Test
    @DisplayName("활동 요일 낮에 다시 켬: 자정이 지나 그날 활동은 만들어지지 않으므로 세지 않는다 (다음 날 다시 줄지 않는다)")
    void turnedOnAgainOnActivityDay() {
        set(TimeSlot.SLOT_13_15, true);
        set(TimeSlot.SLOT_15_17, true);
        Map<LocalDate, Runnable> changes = new TreeMap<>();
        changes.put(dec(2), () -> set(TimeSlot.SLOT_15_17, false));
        changes.put(dec(7), () -> set(TimeSlot.SLOT_15_17, true));

        assertThat(steps(daily(mon15, changes))).containsExactly(3, 1, 2);
    }

    @Test
    @DisplayName("쿼리 수: 조와 기간이 늘어도 같다")
    void queryCountConstant() {
        activateAllDays();
        var stats = emf.unwrap(SessionFactory.class).getStatistics();
        flushClear();
        stats.clear();
        counter.guaranteed(List.of(mon13), List.of(period));
        long small = stats.getPrepareStatementCount();

        round("1월", LocalDate.of(2027, 1, 4), LocalDate.of(2027, 1, 29));
        var periods = periodService.periodsCovering(d(11, 1), LocalDate.of(2027, 1, 31));
        flushClear();
        stats.clear();
        counter.guaranteed(List.of(mon13, mon15, wed13), periods);

        assertThat(periods.size()).isGreaterThan(3);
        assertThat(stats.getPrepareStatementCount()).isEqualTo(small);
    }
}
