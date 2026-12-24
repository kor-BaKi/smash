package com.smash.api.activity;

import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import com.smash.domain.group.DayOfWeek;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.EnumSet;
import java.util.List;
import java.util.Set;

/**
 * ActivityDayCalculator에 필요한 데이터(활성 일정, 자유활동 기간, 학기)를 읽어서 계산한다. 회비 횟수와 금액이 쓴다.
 * 요일만 본다: 한 시간대만 켜져 있어도 그 요일을 센다 (회비 금액이 요일마다 하나다). 조별 예측에는 ActiveSlots를 쓴다.
 */
@Service
@RequiredArgsConstructor
public class ActivityDayPlanner {

    private final ActivityScheduleRepository activityScheduleRepository;
    private final FreePeriodRepository freePeriodRepository;
    private final SemesterService semesterService;

    /** 계산 결과와, 계산에 쓴(기간과 겹치는) 자유활동 기간 */
    public record Plan(ActivityDayCalculator.Result result, List<FreePeriod> freePeriods) {
    }

    @Transactional(readOnly = true)
    public Plan plan(LocalDate start, LocalDate end) {
        Set<DayOfWeek> activeDays = EnumSet.noneOf(DayOfWeek.class);
        for (ActivitySchedule schedule : activityScheduleRepository.findAll()) {
            if (schedule.isActive()) {
                activeDays.add(schedule.getDayOfWeek());
            }
        }
        List<FreePeriod> freePeriods = freePeriodRepository.findOverlapping(start, end);
        ActivityDayCalculator.Result result = ActivityDayCalculator.calculate(
                start, end, activeDays, freePeriods, semesterService.activityDayRule());
        return new Plan(result, freePeriods);
    }
}
