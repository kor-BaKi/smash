package com.smash.api.attendent;

import com.smash.domain.user.DistinctNames;
import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityRow;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.Group;
import com.smash.domain.group.GroupRepository;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.YearMonth;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class AttendanceService {

    private final GroupRepository groupRepository;
    private final UserRepository userRepository;
    private final ActivityRepository activityRepository;
    private final ParticipationRepository participationRepository;
    private final GuaranteePeriodService periodService;
    private final GuaranteeCounter guaranteeCounter;

    // E-1. 조별 충족 현황
    @Transactional(readOnly = true)
    public AttendanceResponse getAttendance(Long groupId, int year, int month) {
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."
                ));
        YearMonth yearMonth = YearMonth.of(year, month);
        LocalDate start = yearMonth.atDay(1);
        LocalDate end = yearMonth.atEndOfMonth();

        // 그 달 본인 조 정규 활동일 수 (guaranteed)
        int guaranteedCount = activityRepository
                .findRegularActivitiesByGroupAndMonth(groupId, start, end).size();

        // 해당 조의 활동 중인 부원과 각자의 충족 횟수
        List<User> members = userRepository.findActiveMembersByGroupId(groupId);

        Map<Long, Integer> fulfilledByUser = fulfilledBetween(members, start, end);
        DistinctNames names = DistinctNames.load(userRepository);
        List<AttendanceResponse.MemberAttendance> memberAttendances = new ArrayList<>();

        for (User member : members) {
            int fulfilled = fulfilledByUser.getOrDefault(member.getId(), 0);
            int shortfall = Math.max(0, guaranteedCount - fulfilled);

            memberAttendances.add(AttendanceResponse.MemberAttendance.builder()
                    .userId(member.getId())
                    .name(member.getName()).distinctName(names.of(member))
                    .fulfilled(fulfilled)
                    .guaranteed(guaranteedCount)
                    .shortfall(shortfall)
                    .isShortfall(shortfall > 0)
                    .build());
        }

        return AttendanceResponse.builder()
                .groupId(groupId)
                .groupLabel(group.getLabel())
                .year(year).month(month)
                .guaranteedCount(guaranteedCount)
                .members(memberAttendances)
                .build();

    }

    // E-2. 미달 부원 필터
    @Transactional(readOnly = true)
    public List<ShortfallResponse> getShortfall(int year, int month) {
        YearMonth yearMonth = YearMonth.of(year, month);
        LocalDate start = yearMonth.atDay(1);
        LocalDate end = yearMonth.atEndOfMonth();

        List<Group> allGroups = groupRepository.findAll();
        List<User> allMembers = activeMembersWithGroup();
        Map<Long, List<User>> membersByGroup = allMembers.stream().collect(Collectors.groupingBy(User::getGroupId));
        Map<Long, Integer> guaranteedByGroup = regularActivitiesBetween(allGroups, start, end);
        Map<Long, Integer> fulfilledByUser = fulfilledBetween(allMembers, start, end);
        DistinctNames names = DistinctNames.load(userRepository);
        List<ShortfallResponse> result = new ArrayList<>();

        for (Group group : allGroups) {
            int guaranteedCount = guaranteedByGroup.getOrDefault(group.getId(), 0);

            for (User member : membersByGroup.getOrDefault(group.getId(), List.of())) {
                int fulfilled = fulfilledByUser.getOrDefault(member.getId(), 0);
                int shortfall = Math.max(0, guaranteedCount - fulfilled);

                if (shortfall > 0) {
                    result.add(ShortfallResponse.builder()
                            .userId(member.getId())
                            .name(member.getName()).distinctName(names.of(member))
                            .groupLabel(group.getLabel())
                            .fulfilled(fulfilled)
                            .guaranteed(guaranteedCount)
                            .shortfall(shortfall)
                            .build());
                }
            }
        }

        return result;
    }

    // E-3. 타조참 인원
    @Transactional(readOnly = true)
    public List<OtherGroupResponse> getOtherGroup(int year, int month) {
        YearMonth yearMonth = YearMonth.of(year, month);
        LocalDate start = yearMonth.atDay(1);
        LocalDate end = yearMonth.atEndOfMonth();

        List<User> allMembers = userRepository.findAllActiveMembers();
        DistinctNames names = DistinctNames.load(userRepository);
        List<OtherGroupResponse> result = new ArrayList<>();

        for (User member : allMembers) {
            List<Participation> otherGroupList = participationRepository
                    .findOtherGroupByUserAndMonth(member.getId(), start, end);

            if (!otherGroupList.isEmpty()) {
                List<OtherGroupResponse.ActivityInfo> activities = otherGroupList.stream()
                        .map(p -> OtherGroupResponse.ActivityInfo.builder()
                                .activityId(p.getActivity().getId())
                                .date(p.getActivity().getActivityDate())
                                .groupLabel(p.getActivity().getGroup().getLabel())
                                .build())
                        .toList();
                result.add(OtherGroupResponse.builder()
                        .userId(member.getId())
                        .name(member.getName()).distinctName(names.of(member))
                        .count(otherGroupList.size())
                        .activities(activities)
                        .build());
            }
        }

        return result;
    }

    // ------------------------------------------------------------------------------------------
    // date 경로: 그 날짜의 보장 기간과 고정 분모
    // ------------------------------------------------------------------------------------------

    // E-1 (date). 조별 충족 현황
    @Transactional(readOnly = true)
    public AttendanceResponse getAttendanceByDate(Long groupId, String dateText) {
        LocalDate date = parseDate(dateText);
        Group group = groupRepository.findById(groupId)
                .orElseThrow(() -> new BusinessException("RESOURCE_NOT_FOUND", "존재하지 않는 조입니다."));
        GuaranteePeriod period = periodService.periodFor(date);
        LocalDate today = periodService.today();
        boolean ended = period.endedBefore(today);

        List<User> members = userRepository.findActiveMembersByGroupId(groupId);
        int guaranteed = guaranteeCounter.guaranteed(List.of(group), List.of(period)).of(groupId, period);
        var fulfilled = guaranteeCounter.fulfilled(members.stream().map(User::getId).toList(), List.of(period));

        DistinctNames names = DistinctNames.load(userRepository);
        List<AttendanceResponse.MemberAttendance> result = new ArrayList<>();
        for (User member : members) {
            int done = fulfilled.of(member.getId(), period);
            int remaining = Math.max(0, guaranteed - done);
            result.add(AttendanceResponse.MemberAttendance.builder()
                    .userId(member.getId()).name(member.getName()).distinctName(names.of(member))
                    .fulfilled(done).guaranteed(guaranteed)
                    .shortfall(remaining).isShortfall(remaining > 0)
                    .remaining(remaining).isFinalShortfall(ended && remaining > 0)
                    .build());
        }
        return AttendanceResponse.builder()
                .groupId(groupId).groupLabel(group.getLabel())
                .year(date.getYear()).month(date.getMonthValue())
                .guaranteedCount(guaranteed).members(result)
                .period(PeriodView.of(period, today))
                .build();
    }

    // E-2 (date). 미달 부원: 보장 기간 안에서 아직 더 채워야 하는 부원 (기간 중에는 isFinalShortfall=false)
    @Transactional(readOnly = true)
    public List<ShortfallResponse> getShortfallByDate(String dateText) {
        LocalDate date = parseDate(dateText);
        GuaranteePeriod period = periodService.periodFor(date);
        LocalDate today = periodService.today();
        boolean ended = period.endedBefore(today);
        PeriodView view = PeriodView.of(period, today);

        List<Group> groups = groupRepository.findAll();
        List<User> members = activeMembersWithGroup();
        Map<Long, List<User>> membersByGroup = members.stream().collect(Collectors.groupingBy(User::getGroupId));
        var guaranteed = guaranteeCounter.guaranteed(groups, List.of(period));
        var fulfilled = guaranteeCounter.fulfilled(members.stream().map(User::getId).toList(), List.of(period));

        DistinctNames names = DistinctNames.load(userRepository);
        List<ShortfallResponse> result = new ArrayList<>();
        for (Group group : groups) {
            int total = guaranteed.of(group.getId(), period);
            for (User member : membersByGroup.getOrDefault(group.getId(), List.of())) {
                int done = fulfilled.of(member.getId(), period);
                int remaining = Math.max(0, total - done);
                if (remaining > 0) {
                    result.add(ShortfallResponse.builder()
                            .userId(member.getId()).name(member.getName()).distinctName(names.of(member)).groupLabel(group.getLabel())
                            .fulfilled(done).guaranteed(total).shortfall(remaining)
                            .period(view).remaining(remaining).isFinalShortfall(ended)
                            .build());
                }
            }
        }
        return result;
    }

    // E-3 (date). 타조참 인원: 보장 기간 안의 타조참
    @Transactional(readOnly = true)
    public List<OtherGroupResponse> getOtherGroupByDate(String dateText) {
        LocalDate date = parseDate(dateText);
        GuaranteePeriod period = periodService.periodFor(date);
        PeriodView view = PeriodView.of(period, periodService.today());

        Map<Long, List<Participation>> byUser = new HashMap<>();
        for (Participation p : participationRepository.findAllOtherGroupBetween(period.startDate(), period.endDate())) {
            byUser.computeIfAbsent(p.getUser().getId(), k -> new ArrayList<>()).add(p);
        }

        DistinctNames names = DistinctNames.load(userRepository);
        List<OtherGroupResponse> result = new ArrayList<>();
        for (User member : userRepository.findAllActiveMembers()) {
            List<Participation> list = byUser.getOrDefault(member.getId(), List.of());
            if (!list.isEmpty()) {
                result.add(OtherGroupResponse.builder()
                        .userId(member.getId()).name(member.getName()).distinctName(names.of(member)).count(list.size())
                        .activities(list.stream().map(p -> OtherGroupResponse.ActivityInfo.builder()
                                .activityId(p.getActivity().getId())
                                .date(p.getActivity().getActivityDate())
                                .groupLabel(p.getActivity().getGroup().getLabel())
                                .build()).toList())
                        .period(view)
                        .build());
            }
        }
        return result;
    }

    // 조가 있는 활동 중(ACTIVE)이고 삭제되지 않은 부원. 타조참과 같은 기준이다
    private List<User> activeMembersWithGroup() {
        return userRepository.findAllActiveMembers().stream().filter(u -> u.getGroupId() != null).toList();
    }

    // 조별 정규이고 취소되지 않은 활동 수 (조 수와 상관없이 조회 한 번)
    private Map<Long, Integer> regularActivitiesBetween(List<Group> groups, LocalDate start, LocalDate end) {
        Map<Long, Integer> result = new HashMap<>();
        if (groups.isEmpty()) {
            return result;
        }
        for (ActivityRow row : activityRepository.findRowsByGroupIdsBetween(
                groups.stream().map(Group::getId).toList(), start, end)) {
            if (row.activityType() == ActivityType.REGULAR && !row.cancelled()) {
                result.merge(row.groupId(), 1, Integer::sum);
            }
        }
        return result;
    }

    // 부원별 충족(REGULAR + CARRYOVER) 횟수 (부원 수와 상관없이 조회 한 번)
    private Map<Long, Integer> fulfilledBetween(List<User> members, LocalDate start, LocalDate end) {
        Map<Long, Integer> result = new HashMap<>();
        if (members.isEmpty()) {
            return result;
        }
        for (Object[] row : participationRepository.findFulfilledDates(
                members.stream().map(User::getId).toList(), start, end)) {
            result.merge((Long) row[0], 1, Integer::sum);
        }
        return result;
    }

    private static LocalDate parseDate(String text) {
        if (text == null || text.isBlank()) {
            throw new BusinessException("INVALID_INPUT", "date를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
        try {
            return LocalDate.parse(text);
        } catch (DateTimeParseException e) {
            throw new BusinessException("INVALID_INPUT", "date를 yyyy-MM-dd 형식으로 입력해 주세요.");
        }
    }
}
