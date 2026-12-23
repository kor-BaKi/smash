package com.smash.api.activity;

import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.Group;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.YearMonth;
import java.time.format.DateTimeParseException;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

/**
 * 내 참여 기록 조회 (읽기 전용). 로그인한 본인의 기록만 돌려준다.
 */
@Service
@RequiredArgsConstructor
public class MyParticipationService {

    /** 한 번에 조회할 수 있는 최대 기간(일, from과 to를 모두 센다). 두 달(31일+31일)에 걸친 달력 화면을 덮는 값 */
    static final int MAX_RANGE_DAYS = 62;

    private final UserRepository userRepository;
    private final ActivityRepository activityRepository;
    private final ParticipationRepository participationRepository;
    private final GroupRepository groupRepository;
    private final GuaranteePeriodService periodService;
    private final GuaranteeCounter guaranteeCounter;

    @Transactional(readOnly = true)
    public MyParticipationResponse getMyParticipations(Long userId, String fromText, String toText) {
        LocalDate from = parse(fromText);
        LocalDate to = parse(toText);
        if (from.isAfter(to)) {
            throw new BusinessException("INVALID_INPUT", "시작일은 종료일보다 늦을 수 없습니다.");
        }
        if (ChronoUnit.DAYS.between(from, to) + 1 > MAX_RANGE_DAYS) {
            throw new BusinessException("INVALID_INPUT", "조회 기간은 최대 " + MAX_RANGE_DAYS + "일까지 가능합니다.");
        }

        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."));

        // 활동과 조와 이월 대상 활동을 함께 가져오는 한 번의 조회 (N+1 없음)
        List<Participation> found = participationRepository.findMineInPeriod(userId, from, to);
        List<MyParticipationResponse.Item> items = found.stream()
                .sorted(Comparator
                        .comparing((Participation p) -> p.getActivity().getActivityDate())
                        .thenComparing(p -> p.getActivity().getId()))
                .map(MyParticipationService::toItem)
                .toList();

        // 기간이 걸친 달마다 요약 (달 전체를 센다)
        List<MyParticipationResponse.MonthSummary> months = new ArrayList<>();
        for (YearMonth ym = YearMonth.from(from); !ym.isAfter(YearMonth.from(to)); ym = ym.plusMonths(1)) {
            LocalDate start = ym.atDay(1);
            LocalDate end = ym.atEndOfMonth();
            int guaranteed = user.getGroupId() == null ? 0
                    : activityRepository.countRegularActivitiesByGroupAndMonth(user.getGroupId(), start, end);
            int participated = participationRepository.countFulfilledByUserAndMonth(userId, start, end);
            months.add(MyParticipationResponse.MonthSummary.builder()
                    .year(ym.getYear()).month(ym.getMonthValue())
                    .guaranteedCount(guaranteed).participatedCount(participated)
                    .build());
        }

        // 보장 기간별 요약 (고정 분모). months는 위 그대로 두고 새 필드로만 추가한다
        List<GuaranteePeriod> periods = periodService.periodsCovering(from, to);
        Group group = user.getGroupId() == null ? null : groupRepository.findById(user.getGroupId()).orElse(null);
        var guaranteed = guaranteeCounter.guaranteed(group == null ? List.of() : List.of(group), periods);
        var fulfilled = guaranteeCounter.fulfilled(List.of(userId), periods);
        List<MyParticipationResponse.PeriodSummary> periodSummaries = periods.stream()
                .map(p -> MyParticipationResponse.PeriodSummary.builder()
                        .startDate(p.startDate()).endDate(p.endDate()).kind(p.kind().name())
                        .roundId(p.roundId()).label(p.label())
                        .guaranteedCount(guaranteed.of(user.getGroupId(), p))
                        .participatedCount(fulfilled.of(userId, p))
                        .build())
                .toList();

        return MyParticipationResponse.builder().from(from).to(to).items(items).months(months)
                .today(periodService.today()).periods(periodSummaries).build();
    }

    private static LocalDate parse(String text) {
        if (text == null || text.isBlank()) {
            throw new BusinessException("INVALID_INPUT", "from과 to를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
        try {
            return LocalDate.parse(text);
        } catch (DateTimeParseException e) {
            throw new BusinessException("INVALID_INPUT", "from과 to를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
    }

    private static MyParticipationResponse.Item toItem(Participation p) {
        Activity a = p.getActivity();
        Group g = a.getGroup();
        Activity target = p.getType() == ParticipationType.CARRYOVER ? p.getCarryoverTarget() : null;
        return MyParticipationResponse.Item.builder()
                .activityId(a.getId())
                .activityDate(a.getActivityDate())
                .groupId(g.getId())
                .groupLabel(g.getLabel())
                .timeSlot(g.getTimeSlot().name())
                .timeSlotLabel(g.getTimeSlot().getLabel())
                .type(p.getType().name())
                .carryoverTargetActivityId(target == null ? null : target.getId())
                .carryoverTargetDate(target == null ? null : target.getActivityDate())
                .free(a.getActivityType() == ActivityType.FREE)
                .build();
    }
}
