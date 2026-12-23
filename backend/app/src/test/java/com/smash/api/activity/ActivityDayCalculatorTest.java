package com.smash.api.activity;

import com.smash.domain.activity.FreePeriod;
import com.smash.domain.group.DayOfWeek;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.EnumSet;
import java.util.List;
import java.util.Set;
import java.util.function.Predicate;

import static org.assertj.core.api.Assertions.assertThat;

/** 날짜 계산기(순수): 요일별 센 날짜, 뺀 자유활동 날짜, 뺀 학기 밖 날짜 */
class ActivityDayCalculatorTest {

    static final Set<DayOfWeek> ALL = EnumSet.allOf(DayOfWeek.class);
    static final Predicate<LocalDate> ALWAYS = d -> true; // 학기 0개

    static LocalDate d(int m, int day) {
        return LocalDate.of(2026, m, day);
    }

    static FreePeriod free(LocalDate s, LocalDate e) {
        return FreePeriod.builder().startDate(s).endDate(e).build();
    }

    static ActivityDayCalculator.Result calc(LocalDate s, LocalDate e, Set<DayOfWeek> active,
                                             List<FreePeriod> free, Predicate<LocalDate> rule) {
        return ActivityDayCalculator.calculate(s, e, active, free, rule);
    }

    @Test
    @DisplayName("11/2(월)~11/27(금): 월~금 모두 4회")
    void november_fourEach() {
        var r = calc(d(11, 2), d(11, 27), ALL, List.of(), ALWAYS);

        assertThat(r.days()).extracting(ActivityDayCalculator.DayPlan::day)
                .containsExactly(DayOfWeek.MON, DayOfWeek.TUE, DayOfWeek.WED, DayOfWeek.THU, DayOfWeek.FRI);
        assertThat(r.days()).allSatisfy(p -> assertThat(p.sessionCount()).isEqualTo(4));
        assertThat(r.of(DayOfWeek.MON).dates()).containsExactly(d(11, 2), d(11, 9), d(11, 16), d(11, 23));
        assertThat(r.of(DayOfWeek.FRI).dates()).containsExactly(d(11, 6), d(11, 13), d(11, 20), d(11, 27));
    }

    @Test
    @DisplayName("11/30(월)~12/18(금): 월~금 모두 3회")
    void december_threeEach() {
        var r = calc(d(11, 30), d(12, 18), ALL, List.of(), ALWAYS);

        assertThat(r.days()).allSatisfy(p -> assertThat(p.sessionCount()).isEqualTo(3));
        assertThat(r.of(DayOfWeek.WED).dates()).containsExactly(d(12, 2), d(12, 9), d(12, 16));
    }

    @Test
    @DisplayName("5주 달: 3/2(월)~4/3(금)은 모든 요일 5회")
    void fiveWeeks() {
        var r = calc(d(3, 2), LocalDate.of(2026, 4, 3), ALL, List.of(), ALWAYS);

        assertThat(r.days()).allSatisfy(p -> assertThat(p.sessionCount()).isEqualTo(5));
    }

    @Test
    @DisplayName("시작일과 종료일 당일을 포함한다 (시작=종료인 하루짜리 기간)")
    void bothEndsInclusive() {
        var mon = calc(d(11, 2), d(11, 2), ALL, List.of(), ALWAYS);
        var fri = calc(d(11, 27), d(11, 27), ALL, List.of(), ALWAYS);

        assertThat(mon.of(DayOfWeek.MON).dates()).containsExactly(d(11, 2));
        assertThat(mon.of(DayOfWeek.TUE).sessionCount()).isZero();
        assertThat(fri.of(DayOfWeek.FRI).dates()).containsExactly(d(11, 27));
    }

    @Test
    @DisplayName("자유활동이 일부만 겹치면 그 날짜만 빠진다 (11/10~11/13: 화수목금 3회, 월은 4회)")
    void freePartial() {
        var r = calc(d(11, 2), d(11, 27), ALL, List.of(free(d(11, 10), d(11, 13))), ALWAYS);

        assertThat(r.of(DayOfWeek.MON).sessionCount()).isEqualTo(4);
        assertThat(r.of(DayOfWeek.TUE).sessionCount()).isEqualTo(3);
        assertThat(r.of(DayOfWeek.FRI).sessionCount()).isEqualTo(3);
        assertThat(r.of(DayOfWeek.TUE).freeDates()).containsExactly(d(11, 10));
        assertThat(r.of(DayOfWeek.MON).freeDates()).isEmpty();
    }

    @Test
    @DisplayName("자유활동 시작일과 종료일 당일도 뺀다 (양 끝 포함)")
    void freeBothEndsInclusive() {
        var r = calc(d(11, 2), d(11, 27), ALL, List.of(free(d(11, 9), d(11, 16))), ALWAYS);

        assertThat(r.of(DayOfWeek.MON).freeDates()).containsExactly(d(11, 9), d(11, 16));
        assertThat(r.of(DayOfWeek.MON).dates()).containsExactly(d(11, 2), d(11, 23));
    }

    @Test
    @DisplayName("자유활동이 전체를 덮으면 모든 요일 0회")
    void freeCoversAll() {
        var r = calc(d(11, 2), d(11, 27), ALL, List.of(free(d(10, 1), d(12, 31))), ALWAYS);

        assertThat(r.days()).allSatisfy(p -> {
            assertThat(p.sessionCount()).isZero();
            assertThat(p.freeDates()).hasSize(4);
        });
    }

    @Test
    @DisplayName("학기 밖 날짜를 뺀다 (학기가 11/12까지면 월 2, 금 1)")
    void outOfSemester() {
        Predicate<LocalDate> rule = date -> !date.isAfter(d(11, 12));

        var r = calc(d(11, 2), d(11, 27), ALL, List.of(), rule);

        assertThat(r.of(DayOfWeek.MON).dates()).containsExactly(d(11, 2), d(11, 9));
        assertThat(r.of(DayOfWeek.FRI).dates()).containsExactly(d(11, 6));
        assertThat(r.of(DayOfWeek.FRI).outOfSemesterDates()).containsExactly(d(11, 13), d(11, 20), d(11, 27));
    }

    @Test
    @DisplayName("학기 밖이면서 자유활동인 날짜는 학기 밖에만 기록한다 (활동 자체가 안 만들어지는 날)")
    void outOfSemesterWinsOverFree() {
        Predicate<LocalDate> rule = date -> !date.isAfter(d(11, 12));

        var r = calc(d(11, 2), d(11, 27), ALL, List.of(free(d(11, 16), d(11, 20))), rule);

        assertThat(r.of(DayOfWeek.MON).outOfSemesterDates()).contains(d(11, 16));
        assertThat(r.of(DayOfWeek.MON).freeDates()).isEmpty();
    }

    @Test
    @DisplayName("학기 0개(규칙이 항상 true)면 학기 조건 없이 센다")
    void noSemester() {
        var r = calc(d(7, 1), d(7, 31), ALL, List.of(), ALWAYS);

        assertThat(r.days()).allSatisfy(p -> assertThat(p.outOfSemesterDates()).isEmpty());
        assertThat(r.of(DayOfWeek.WED).sessionCount()).isEqualTo(5); // 7/1, 8, 15, 22, 29
    }

    @Test
    @DisplayName("활성 일정이 없는 요일은 결과에서 빠진다")
    void inactiveDaysExcluded() {
        var r = calc(d(11, 2), d(11, 27), EnumSet.of(DayOfWeek.MON, DayOfWeek.WED), List.of(), ALWAYS);

        assertThat(r.days()).extracting(ActivityDayCalculator.DayPlan::day)
                .containsExactly(DayOfWeek.MON, DayOfWeek.WED);
        assertThat(r.of(DayOfWeek.TUE)).isNull();
    }

    @Test
    @DisplayName("활성 요일이 하나도 없으면 결과가 비어 있다")
    void noActiveDays() {
        assertThat(calc(d(11, 2), d(11, 27), EnumSet.noneOf(DayOfWeek.class), List.of(), ALWAYS).days()).isEmpty();
    }

    @Test
    @DisplayName("토요일과 일요일은 세지 않는다 (주말만 있는 기간은 모두 0회)")
    void weekendsIgnored() {
        var r = calc(d(11, 28), d(11, 29), ALL, List.of(), ALWAYS);

        assertThat(r.days()).allSatisfy(p -> assertThat(p.sessionCount()).isZero());
        assertThat(ActivityDayCalculator.toGroupDay(d(11, 28))).isNull();
        assertThat(ActivityDayCalculator.toGroupDay(d(11, 29))).isNull();
        assertThat(ActivityDayCalculator.toGroupDay(d(11, 30))).isEqualTo(DayOfWeek.MON);
    }
}
