package com.smash.api.activity;

import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.group.TimeSlot;

import java.time.LocalDate;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * 켜져 있는 활동 일정(요일과 시간대). "그날 그 조의 활동이 만들어지는가"의 일정 판정은 이 한 곳에 둔다:
 * 활동 생성(ActivityScheduler), 달력 예측(ActivityCalendarService), 보장 횟수 예측(GuaranteeCounter)이 함께 쓴다.
 * 학기와 자유활동 기간은 여기서 보지 않는다.
 * 회비 횟수(ActivityDayPlanner)는 일부러 쓰지 않는다: 회비 금액은 요일마다 하나라서 요일만 본다.
 */
public final class ActiveSlots {

    private record Slot(DayOfWeek day, TimeSlot timeSlot) {
    }

    private final Set<Slot> active;

    private ActiveSlots(Set<Slot> active) {
        this.active = active;
    }

    public static ActiveSlots of(Collection<ActivitySchedule> schedules) {
        return new ActiveSlots(schedules.stream()
                .filter(ActivitySchedule::isActive)
                .map(s -> new Slot(s.getDayOfWeek(), s.getTimeSlot()))
                .collect(Collectors.toUnmodifiableSet()));
    }

    /** 그 날짜에 활동이 있는 시간대 (주말이면 없음) */
    public List<TimeSlot> on(LocalDate date) {
        DayOfWeek day = ActivityDayCalculator.toGroupDay(date);
        return Arrays.stream(TimeSlot.values()).filter(slot -> active.contains(new Slot(day, slot))).toList();
    }

    /** 그 날짜가 그 조의 활동 날인가: 조의 요일이고, 조의 요일과 시간대에 켜진 일정이 있다 */
    public boolean hasActivity(Group group, LocalDate date) {
        return group.getDayOfWeek() == ActivityDayCalculator.toGroupDay(date)
                && active.contains(new Slot(group.getDayOfWeek(), group.getTimeSlot()));
    }
}
