package com.smash.api.guarantee;

import com.smash.api.activity.ActivityDayCalculator;
import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityRow;
import com.smash.domain.activity.ActivityScheduleRepository;
import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.activity.FreePeriod;
import com.smash.domain.activity.FreePeriodRepository;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.Group;
import com.smash.domain.participation.ParticipationRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.*;
import java.util.function.Predicate;

/**
 * 보장 기간별 보장 횟수(고정 분모)와 충족 횟수.
 * 조회는 조, 부원, 기간 수와 상관없이 정해진 횟수(보장 7번 안팎, 충족 1번)다: 기간 전체 범위를 한 번에 읽고 메모리에서 나눈다.
 *
 * 조의 보장 횟수 = 기간 안에서 그 조 요일의 날짜 중
 * - 학기가 등록돼 있는데 학기 밖인 날은 어떤 경우에도 세지 않는다.
 * - 이미 활동 행이 있는 날: 정규(REGULAR)이고 취소되지 않았을 때만 센다 (자유활동 행, 취소 행은 안 센다).
 * - 활동 행이 없고 오늘 이후(오늘 포함)인 날: 규칙으로 예측한다 (그 요일에 활성 일정이 있고, 자유활동 기간이 아님).
 * - 활동 행이 없고 오늘 이전인 날: 세지 않는다.
 * 날짜 계산은 회비 미리보기와 같은 ActivityDayCalculator를 쓴다.
 */
@Service
@RequiredArgsConstructor
public class GuaranteeCounter {

    private final ActivityRepository activityRepository;
    private final ActivityScheduleRepository scheduleRepository;
    private final FreePeriodRepository freePeriodRepository;
    private final ParticipationRepository participationRepository;
    private final SemesterService semesterService;
    private final GuaranteePeriodService periodService;

    /** 조 id와 기간으로 찾는 보장 횟수 */
    public record Guaranteed(Map<Long, Map<GuaranteePeriod, Integer>> byGroup) {
        public int of(Long groupId, GuaranteePeriod period) {
            if (groupId == null) {
                return 0;
            }
            return byGroup.getOrDefault(groupId, Map.of()).getOrDefault(period, 0);
        }
    }

    /** 부원 id와 기간으로 찾는 충족 횟수 */
    public record Fulfilled(Map<Long, Map<GuaranteePeriod, Integer>> byUser) {
        public int of(Long userId, GuaranteePeriod period) {
            return byUser.getOrDefault(userId, Map.of()).getOrDefault(period, 0);
        }
    }

    @Transactional(readOnly = true)
    public Guaranteed guaranteed(Collection<Group> groups, List<GuaranteePeriod> periods) {
        Map<Long, Map<GuaranteePeriod, Integer>> result = new HashMap<>();
        if (groups.isEmpty() || periods.isEmpty()) {
            return new Guaranteed(result);
        }
        LocalDate min = periods.stream().map(GuaranteePeriod::startDate).min(Comparator.naturalOrder()).orElseThrow();
        LocalDate max = periods.stream().map(GuaranteePeriod::endDate).max(Comparator.naturalOrder()).orElseThrow();
        LocalDate today = periodService.today();

        Set<DayOfWeek> activeDays = EnumSet.noneOf(DayOfWeek.class);
        for (ActivitySchedule schedule : scheduleRepository.findAll()) {
            if (schedule.isActive()) {
                activeDays.add(schedule.getDayOfWeek());
            }
        }
        List<FreePeriod> freePeriods = freePeriodRepository.findOverlapping(min, max);
        Predicate<LocalDate> semesterRule = semesterService.activityDayRule();

        List<Long> groupIds = groups.stream().map(Group::getId).toList();
        Map<Long, Map<LocalDate, ActivityRow>> rows = new HashMap<>();
        for (ActivityRow row : activityRepository.findRowsByGroupIdsBetween(groupIds, min, max)) {
            rows.computeIfAbsent(row.groupId(), k -> new HashMap<>()).put(row.activityDate(), row);
        }

        for (GuaranteePeriod period : periods) {
            // 다섯 요일 모두 활성으로 두고 날짜를 나눈다 (행이 이미 있는 비활성 요일 날짜도 봐야 해서). 예측만 활성 요일로 제한한다
            ActivityDayCalculator.Result plan = ActivityDayCalculator.calculate(
                    period.startDate(), period.endDate(), EnumSet.allOf(DayOfWeek.class), freePeriods, semesterRule);
            for (Group group : groups) {
                ActivityDayCalculator.DayPlan day = plan.of(group.getDayOfWeek());
                Map<LocalDate, ActivityRow> groupRows = rows.getOrDefault(group.getId(), Map.of());
                int count = 0;
                if (day != null) {
                    for (LocalDate date : day.dates()) { // 학기 안이고 자유활동 기간이 아닌 날
                        ActivityRow row = groupRows.get(date);
                        if (row != null) {
                            count += countable(row) ? 1 : 0;
                        } else if (!date.isBefore(today) && activeDays.contains(group.getDayOfWeek())) {
                            count++;
                        }
                    }
                    for (LocalDate date : day.freeDates()) { // 자유활동 기간: 행이 있고 정규인 날만
                        ActivityRow row = groupRows.get(date);
                        if (row != null && countable(row)) {
                            count++;
                        }
                    }
                }
                result.computeIfAbsent(group.getId(), k -> new HashMap<>()).put(period, count);
            }
        }
        return new Guaranteed(result);
    }

    private static boolean countable(ActivityRow row) {
        return row.activityType() == ActivityType.REGULAR && !row.cancelled();
    }

    @Transactional(readOnly = true)
    public Fulfilled fulfilled(Collection<Long> userIds, List<GuaranteePeriod> periods) {
        Map<Long, Map<GuaranteePeriod, Integer>> result = new HashMap<>();
        if (userIds.isEmpty() || periods.isEmpty()) {
            return new Fulfilled(result);
        }
        LocalDate min = periods.stream().map(GuaranteePeriod::startDate).min(Comparator.naturalOrder()).orElseThrow();
        LocalDate max = periods.stream().map(GuaranteePeriod::endDate).max(Comparator.naturalOrder()).orElseThrow();
        for (Object[] row : participationRepository.findFulfilledDates(userIds, min, max)) {
            Long userId = (Long) row[0];
            LocalDate date = (LocalDate) row[1];
            for (GuaranteePeriod period : periods) {
                if (period.contains(date)) {
                    result.computeIfAbsent(userId, k -> new HashMap<>()).merge(period, 1, Integer::sum);
                    break;
                }
            }
        }
        return new Fulfilled(result);
    }
}
