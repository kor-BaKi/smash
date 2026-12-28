package com.smash.api.guarantee;

import com.smash.api.activity.ActiveSlots;
import com.smash.api.activity.ActivityDayCalculator;
import com.smash.api.semester.SemesterService;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityRow;
import com.smash.domain.activity.ActivityScheduleRepository;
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
 * - 활동 행이 없고 내일 이후인 날: 규칙으로 예측한다 (그 조의 요일과 시간대에 켜진 일정이 있고, 자유활동 기간이 아님).
 *   일정 판정은 활동을 실제로 만드는 ActivityScheduler와 같은 ActiveSlots를 쓴다.
 * - 활동 행이 없고 오늘이거나 오늘 이전인 날: 세지 않는다. 오늘 활동은 자정에 이미 만들어졌으므로, 행이 없으면 활동이 없는 날이다
 *   (활동 요일 낮에 일정을 켜면 그날은 활동이 생기지 않는다. 세면 다음 날 분모가 다시 줄어든다).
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
        Rules rules = loadRules(groups, min, max);

        for (GuaranteePeriod period : periods) {
            ActivityDayCalculator.Result plan = rules.plan(period);
            for (Group group : groups) {
                ActivityDayCalculator.DayPlan day = plan.of(group.getDayOfWeek());
                Map<LocalDate, ActivityRow> groupRows = rules.rowsOf(group);
                int count = 0;
                if (day != null) {
                    for (LocalDate date : day.dates()) { // 학기 안이고 자유활동 기간이 아닌 날
                        ActivityRow row = groupRows.get(date);
                        if (row != null) {
                            count += countable(row) ? 1 : 0;
                        } else if (rules.projected(group, date)) {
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

    /**
     * 기간 안에서 그 조의 활동이 앞으로 열릴 날 (아직 활동 행이 없는 날만, 날짜 순).
     * 보장 횟수가 예측으로 세는 날과 정확히 같다. 이월에 미래 날짜를 쓸 때의 후보다.
     */
    @Transactional(readOnly = true)
    public List<LocalDate> projectedDates(Group group, GuaranteePeriod period) {
        Rules rules = loadRules(List.of(group), period.startDate(), period.endDate());
        ActivityDayCalculator.DayPlan day = rules.plan(period).of(group.getDayOfWeek());
        return day == null ? List.of() : day.dates().stream()
                .filter(date -> !rules.rowsOf(group).containsKey(date) && rules.projected(group, date))
                .sorted().toList();
    }

    private Rules loadRules(Collection<Group> groups, LocalDate min, LocalDate max) {
        ActiveSlots activeSlots = ActiveSlots.of(scheduleRepository.findAll());
        List<FreePeriod> freePeriods = freePeriodRepository.findOverlapping(min, max);
        Predicate<LocalDate> semesterRule = semesterService.activityDayRule();
        Map<Long, Map<LocalDate, ActivityRow>> rows = new HashMap<>();
        for (ActivityRow row : activityRepository.findRowsByGroupIdsBetween(
                groups.stream().map(Group::getId).toList(), min, max)) {
            rows.computeIfAbsent(row.groupId(), k -> new HashMap<>()).put(row.activityDate(), row);
        }
        return new Rules(periodService.today(), activeSlots, freePeriods, semesterRule, rows);
    }

    /** 활동 날을 정하는 데 필요한 것을 한 번에 읽어 둔 것 */
    private record Rules(LocalDate today, ActiveSlots activeSlots, List<FreePeriod> freePeriods,
                         Predicate<LocalDate> semesterRule, Map<Long, Map<LocalDate, ActivityRow>> rows) {

        // 다섯 요일 모두 활성으로 두고 날짜를 나눈다 (행이 이미 있는 비활성 요일 날짜도 봐야 해서). 예측만 켜진 요일과 시간대로 제한한다
        ActivityDayCalculator.Result plan(GuaranteePeriod period) {
            return ActivityDayCalculator.calculate(
                    period.startDate(), period.endDate(), EnumSet.allOf(DayOfWeek.class), freePeriods, semesterRule);
        }

        Map<LocalDate, ActivityRow> rowsOf(Group group) {
            return rows.getOrDefault(group.getId(), Map.of());
        }

        /** 활동 행이 없는 날이 앞으로 활동이 열릴 날인가 (학기와 자유활동 기간은 plan이 이미 나눴다) */
        boolean projected(Group group, LocalDate date) {
            return date.isAfter(today) && activeSlots.hasActivity(group, date);
        }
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
