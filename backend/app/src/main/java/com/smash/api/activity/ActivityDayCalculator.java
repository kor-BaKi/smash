package com.smash.api.activity;

import com.smash.domain.activity.FreePeriod;
import com.smash.domain.group.DayOfWeek;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.function.Predicate;

/**
 * 기간 안의 요일별 활동일을 센다 (순수 계산, DB를 읽지 않는다).
 * 회비 미리보기와 이후 보장 횟수(고정 분모) 계산이 같은 계산기를 쓴다.
 *
 * - 활성 일정이 없는 요일은 결과에서 제외한다.
 * - 기간은 양 끝을 포함한다.
 * - 센 날짜 = 그 요일의 날짜에서 (학기 밖 날짜)와 (자유활동 날짜)를 뺀 것.
 *   학기 판정은 SemesterService.activityDayRule()과 같은 규칙이다 (등록된 학기가 0개면 항상 true).
 * - 한 날짜가 학기 밖이면서 자유활동이면 학기 밖으로만 기록한다 (활동 자체가 안 만들어지는 날).
 *
 * 요일 비교는 이 한 곳에 둔다. ActivityScheduler와 ActivityCalendarService에 복사된 비교는 이번에는 건드리지 않는다.
 */
public final class ActivityDayCalculator {

    private ActivityDayCalculator() {
    }

    /** 한 요일의 계산 결과 */
    public record DayPlan(DayOfWeek day,
                          List<LocalDate> dates,               // 센 날짜
                          List<LocalDate> freeDates,           // 뺀 자유활동 날짜
                          List<LocalDate> outOfSemesterDates   // 뺀 학기 밖 날짜
    ) {
        public int sessionCount() {
            return dates.size();
        }
    }

    /** 활성 요일만, 월~금 순서 */
    public record Result(List<DayPlan> days) {
        public DayPlan of(DayOfWeek day) {
            return days.stream().filter(d -> d.day() == day).findFirst().orElse(null);
        }
    }

    public static Result calculate(LocalDate start, LocalDate end, Set<DayOfWeek> activeDays,
                                   List<FreePeriod> freePeriods, Predicate<LocalDate> activityDayRule) {
        List<DayPlan> plans = new ArrayList<>();
        for (DayOfWeek day : DayOfWeek.values()) { // MON ~ FRI 순서
            if (!activeDays.contains(day)) {
                continue;
            }
            List<LocalDate> dates = new ArrayList<>();
            List<LocalDate> free = new ArrayList<>();
            List<LocalDate> outOfSemester = new ArrayList<>();
            for (LocalDate cursor = start; !cursor.isAfter(end); cursor = cursor.plusDays(1)) {
                final LocalDate date = cursor;
                if (toGroupDay(date) != day) {
                    continue;
                }
                if (!activityDayRule.test(date)) {
                    outOfSemester.add(date);
                } else if (freePeriods.stream().anyMatch(p -> p.contains(date))) {
                    free.add(date);
                } else {
                    dates.add(date);
                }
            }
            plans.add(new DayPlan(day, List.copyOf(dates), List.copyOf(free), List.copyOf(outOfSemester)));
        }
        return new Result(List.copyOf(plans));
    }

    /** 토, 일이면 null (동아리 활동 요일은 월~금) */
    public static DayOfWeek toGroupDay(LocalDate date) {
        java.time.DayOfWeek dow = date.getDayOfWeek();
        if (dow == java.time.DayOfWeek.SATURDAY || dow == java.time.DayOfWeek.SUNDAY) {
            return null;
        }
        return DayOfWeek.valueOf(dow.name().substring(0, 3));
    }
}
